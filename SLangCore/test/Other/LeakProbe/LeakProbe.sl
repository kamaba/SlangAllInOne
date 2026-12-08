import Std;
import Core;

# LeakProbe — runtime 内存泄漏基线探针（Phase 1，不改 VM 代码）
# 场景（每场景前后打 ckpt，取差值归因）：
#   S1 字符串动态拼接（A1：char* 字节无释放方）
#   S2 List<object> 装箱（A2：装箱 wrapper 不入池）
#   S3 闭包字面量每迭代新建（B7：NewClosure 进池）
#   S4 事件监听注册不删（B6：监听表累积）
#   S5 协程 spawn-死（A6：VMCoroutine 结构滞留）
#   GC 模式开启 + collect 后重跑全部场景对照（GC 能收/收不掉什么）
# 计量：objectCount/totalAllocated/totalFreed（池内对象）+
#       mimalloc 字节探针（分配器活字节 = 池外泄漏真相表）。
# ckpt 前先 mimallocCollect(false) 归还缓存页，保证 miCur 是真实活字节。

LeakProbe
{
    static Int32 acc = 0
    static Int32 coroDead = 0

    static Int32 stringN = 50000
    static Int32 boxN = 2000
    static Int32 closureN = 20000
    static Int32 eventN = 10000
    static Int32 coroN = 500

    static void ckpt( string name )
    {
        Memory.mimallocCollect( false )
        Console.println( "[CKPT " + name + "] objs=" + Memory.objectCount().toString()
            + " totA=" + Memory.totalAllocated().toString()
            + " totF=" + Memory.totalFreed().toString()
            + " gcCyc=" + Memory.gcCycleCount().toString()
            + " miCur=" + Memory.mimallocCurrentBytes().toString()
            + " miReq=" + Memory.mimallocRequestedBytes().toString()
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
        emitter.emit( "probe" )
    }

    static void s5Coroutines( Int32 n )
    {
        coroDead = 0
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
    }

    static void run()
    {
        Console.println( "===== LeakProbe start =====" )
        Console.println( "mimalloc=" + Memory.mimallocEnabled().toString()
            + " tlsf=" + Memory.tlsfEnabled().toString()
            + " gcThreshold=" + Memory.gcThreshold().toString() )
        Console.println( "coroDead(s5)=" + coroDead.toString() )

        ckpt( "S0-baseline" )

        s1Strings( stringN )
        ckpt( "S1-strings-manual" )

        s2Boxed( boxN )
        ckpt( "S2-boxed-manual" )

        s3Closures( closureN )
        ckpt( "S3-closures-manual" )

        s4Events( eventN )
        ckpt( "S4-events-manual" )

        s5Coroutines( coroN )
        Console.println( "coroDead(s5)=" + coroDead.toString() )
        ckpt( "S5-coroutines-manual" )

        # 切 GC 模式：collect 一次性回收 MANUAL 期垃圾，观察回收量
        # 注：MODE_GC 是 const 常量，直接传参触发 const→非const 形参规则，用字面量 1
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

        s4Events( eventN )
        Memory.collect()
        ckpt( "S10-gc-events" )

        s5Coroutines( coroN )
        Memory.collect()
        Console.println( "coroDead(s5b)=" + coroDead.toString() )
        ckpt( "S11-gc-coroutines" )

        s2Boxed( boxN )
        Memory.collect()
        ckpt( "S12-gc-boxed" )

        Console.println( "===== LeakProbe end acc=" + acc.toString() + " =====" )
    }
}
