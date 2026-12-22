import Std;
import Core;

# EventJitGcProbe（container-write-fail 排障，2026-12-15）：
# 判别 LeakScenarios S12 症状（Release × JIT ON × GC 模式下 EventEmitter
# 万次注册全部丢失、count=0、~5 分配/注册全成垃圾）的最小复现。
# 阶段设计见各 phase 打印；N=3000 跨过 JIT 热身阈值（1500）。

EventJitGcProbe
{
    static Int32 acc = 0
    static Int32 n = 3000

    static void registerLoop( EventEmitter em, string key )
    {
        Int32 i = 0
        while ( i < n )
        {
            em.on( key, function()
            {
                acc = acc + 1
            } )
            i = i + 1
        }
    }

    static fun()
    {
        Console.println( "===== EventJitGcProbe start n=" + n.toString() + " =====" )

        # Phase 1: MANUAL 模式，同一 key 注册 n 次（热身 JIT：on/Map 链在
        # 本段中段被 JIT 接管，S4 同款形态——预期全过）
        EventEmitter em1 = EventEmitter()
        registerLoop( em1, "probe" )
        bool f1 = em1.emit( "probe" )
        Console.println( "p1 manual count=" + em1.listenerCount( "probe" ).toString()
            + " fired=" + f1.toString() + " (expect " + n.toString() + "/True)" )

        # Phase 2: 切 GC 模式，同一 emitter 同一 key 再注册 n 次
        # （S12 同款形态。count 仍 2n = set/get 正常；count = n = 新写入全丢；
        #   count = 0 = 连 phase1 的存量也丢/查询失效）
        Memory.setMode( MemoryMode.MODE_GC )
        registerLoop( em1, "probe" )
        Int32 expect2 = n * 2
        Console.println( "p2 gc same-key count=" + em1.listenerCount( "probe" ).toString()
            + " (expect " + expect2.toString() + ")" )

        # Phase 3: GC 模式全新 emitter（判别 setMode 前的存量状态是否参与）
        EventEmitter em2 = EventEmitter()
        registerLoop( em2, "probe" )
        bool f3 = em2.emit( "probe" )
        Console.println( "p3 gc fresh count=" + em2.listenerCount( "probe" ).toString()
            + " fired=" + f3.toString() + " (expect " + n.toString() + "/True)" )

        # Phase 4: GC 模式纯 Map<string,int>（判别 Function 值类型/闭包是否参与）
        Map<string, int> mm = Map<string, int>()
        Int32 i = 0
        while ( i < n )
        {
            string mk = "k" + i.toString()
            mm[mk] = i
            i = i + 1
        }
        Console.println( "p4 gc map size=" + mm.length.toString()
            + " get[k10]=" + mm._getItem_( "k10" ).toString()
            + " (expect " + n.toString() + "/10)" )

        # Phase 5: indexOfKey/containsKey 直接探针（f26 判决：JIT 编译的
        # callee 的 not-found 早退路径是否返回垃圾正值）
        Map<string, int> m5 = Map<string, int>()
        m5["warm"] = 1
        Int32 w = 0
        while ( w < 2200 )
        {
            Int32 dummy = m5._getItem_( "warm" )
            w = w + 1
        }
        Int32 t0 = m5.indexOfKey( "missing" )
        bool c0 = m5.containsKey( "missing" )
        Console.println( "p5 jit idx=" + t0.toString() + " contains=" + c0.toString()
            + " (expect -1/false)" )

        Console.println( "===== EventJitGcProbe end acc=" + acc.toString() + " =====" )
    }
}
