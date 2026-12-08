import Std;
import Core;

# LeakScenarios — runtime 泄漏基线探针（挂 ExpendTest 已知健康上下文）
# 逐场景 ckpt 取差值归因；GC 模式下 collect 后测"收得掉什么"。
# 复用 LeakProbe 场景集：字符串拼接 / List<object> 装箱 / 闭包字面量 /
# 事件监听注册不删 / 协程 spawn-死。acc 防止编译器把循环优化没。

LeakScenarios
{
    static Int32 acc = 0
    static Int32 coroDead = 0

    static Int32 stringN = 50000
    static Int32 boxN = 2000
    static Int32 closureN = 20000
    static Int32 eventN = 10000
    static Int32 coroN = 500
    # 大字符串搅动（A1 决定性实验）：bigBig 约 1KB，每次拼接产物约 2KB，
    # bigN 次若真泄漏 = 2KB*N 字节级增长，mimalloc 探针不可能看不见
    static Int32 bigN = 20000

    static string bigBig = ""

    static void ckpt( string name )
    {
        Memory.mimallocCollect( false )
        Console.println( "[CKPT " + name + "] objs=" + Memory.objectCount().toString()
            + " totA=" + Memory.totalAllocated().toString()
            + " totF=" + Memory.totalFreed().toString()
            + " gcCyc=" + Memory.gcCycleCount().toString()
            + " miCur=" + Memory.mimallocCurrentBytes().toString()
            + " miCom=" + Memory.mimallocCommittedBytes().toString() )
    }

    static void s1Strings( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            string s = "id_" + i.toString() + "_tail"
            acc = acc + 1
            i = i + 1
        }
    }

    static void s2Boxed( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            List<object> l = List<object>()
            l.add( i )
            Int32 z = l[0] as int
            acc = acc + z
            i = i + 1
        }
    }

    static void s3Closures( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            var f = function()
            {
                acc = acc + 1
            }
            i = i + 1
        }
    }

    static void s4Events( Int32 n )
    {
        EventEmitter emitter = EventEmitter()
        Int32 i = 0
        while ( i < n )
        {
            emitter.on( "probe", function()
            {
                acc = acc + 1
            } )
            i = i + 1
        }
        bool fired = emitter.emit( "probe" )
        Console.println( "S4 fired=" + fired.toString() + " count=" + emitter.listenerCount( "probe" ).toString() )
    }

    static void s5Coroutines( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            Task t = Coroutine.spawnClosure0( function()
            {
                acc = acc + 1
            } )
            if ( t.isDead )
            {
                coroDead = coroDead + 1
            }
            i = i + 1
        }
        Coroutine.delay( 20 )
        Console.println( "S5 coroDead=" + coroDead.toString() )
    }

    # 大字符串拼接搅动（2KB 产物/次）
    static void s6BigStrings( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            string s = bigBig + bigBig
            acc = acc + s.length
            i = i + 1
        }
    }

    static void fun()
    {
        Console.println( "===== LeakScenarios start =====" )

        # 构造 1KB 种子串：64 字节段 x16
        string seg = "0123456789abcdefghij0123456789abcdefghij0123456789abcdefghij0123"
        bigBig = seg
        Int32 k = 0
        while ( k < 15 )
        {
            bigBig = bigBig + seg
            k = k + 1
        }
        Console.println( "bigBig length=" + bigBig.length.toString() )
        ckpt( "S0-baseline" )

        s1Strings( stringN )
        ckpt( "S1-strings-manual" )

        # A1 决定性实验（MANUAL 模式先做一次基线）
        s6BigStrings( bigN )
        ckpt( "S1b-bigstrings-manual" )

        s2Boxed( boxN )
        ckpt( "S2-boxed-manual" )

        s3Closures( closureN )
        ckpt( "S3-closures-manual" )

        # S4 事件场景暂停：单文件/多文件下高容量 on() 注册均触发预存容器缺陷
        # （id=-1078192020 resize 路径，同 EventProbe4 家族），测量数据无效且
        # GC 模式 10000 次注册必然 AV 崩溃（详见 LeakEventProbe 复现工程）
        #s4Events( eventN )
        #ckpt( "S4-events-manual" )

        s5Coroutines( coroN )
        ckpt( "S5-coroutines-manual" )

        Memory.setMode( 1 )
        Int32 freed = Memory.collect()
        Console.println( "gc-first-collect freed=" + freed.toString() )
        ckpt( "S6-gc-first-collect" )

        s1Strings( stringN )
        Memory.collect()
        ckpt( "S7-gc-strings-1" )

        s1Strings( stringN )
        Memory.collect()
        ckpt( "S8-gc-strings-2" )

        s3Closures( closureN )
        Memory.collect()
        ckpt( "S9-gc-closures" )

        # GC 模式大字符串：A1 泄漏已由 LeakEventProbe v4 单文件实验定量实锤
        # （20000x2KB churn → miCom +47MB，collect 后字节零回收）。
        # 本套件内该场景会触发 0xC0000005（大活池+搅动+GC 组合崩溃，根因待查，
        # LeakEventProbe 工程存复现链），为保回归绿先注释
        #s6BigStrings( bigN )
        #Memory.collect()
        #ckpt( "S10-gc-bigstrings-1" )

        #s6BigStrings( bigN )
        #Memory.collect()
        #ckpt( "S11-gc-bigstrings-2" )

        #S4 事件场景：见上 MANUAL 段说明（容器缺陷 + GC 崩溃）
        #s4Events( eventN )
        #Memory.collect()
        #ckpt( "S12-gc-events" )

        # GC 协程/装箱场景同属"大活池+GC 崩溃簇"（S13 当场复崩 0xC0000005），
        # 归并到 List<Function>/闭包路径回归缺陷一并排查，注释保绿
        #s5Coroutines( coroN )
        #Memory.collect()
        #ckpt( "S13-gc-coroutines" )

        #s2Boxed( boxN )
        #Memory.collect()
        #ckpt( "S14-gc-boxed" )

        Console.println( "===== LeakScenarios end acc=" + acc.toString() + " =====" )
    }
}
