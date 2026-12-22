import Std;
import Core;

# WindowGcProbe — r8（F8-4）String.split GC 窗口判决探针（2026-12-20）
# 机理：vm_sys_string_split 的 arr 入池后、压栈接根前，仅由 C 局部变量持有
# （f11 的 pending_protect 只保护 arr 自己入池那一瞬）——填充循环内每个
# 分段字符串 sobj 的入池都可能触发同步 collect（默认阈值 512），arr 被
# sweep 后 vm_array_try_store_value 写已释放数组 + STACK_PUSH 压悬垂指针。
# 修前：段值脏/length 读已释放内存/UAF；修后：先压栈接根再填充（f8 次序）。
# 判据：
#   1) 每轮 split 的 count/首末段值精确（arr 被 sweep 即显形）；
#   2) gcCyc 在 split 期间增长（同步 collect 真实发生，判据 1 的前提）；
#   3) 多波 objs/miCom 稳态（无泄漏）。
WindowGcProbe
{
    static Int32 acc = 0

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

    static string buildText( Int32 n )
    {
        string s = "a"
        Int32 i = 0
        while ( i < n )
        {
            s = s + ",seg" + i.toString()
            i = i + 1
        }
        ret s
    }

    static Int32 one( Int32 segs )
    {
        string text = buildText( segs )
        Array<string> parts = text.split( "," )
        Int32 n = parts.length
        Int32 expect = segs + 1
        if n != expect
        {
            Console.println( "BAD count=" + n.toString() + " expect=" + expect.toString() )
            ret 0
        }
        string last = "seg" + ( segs - 1 ).toString()
        if parts[0] != "a" || parts[segs] != last
        {
            Console.println( "BAD ends" )
            ret 0
        }
        ret 1
    }

    static Int32 wave( Int32 rounds, Int32 segs )
    {
        Int32 i = 0
        while ( i < rounds )
        {
            if one( segs ) == 0
            {
                ret 0
            }
            i = i + 1
        }
        acc = acc + rounds
        ret 1
    }

    static void fun()
    {
        Console.println( "===== WindowGcProbe start =====" )
        Memory.setMode( MemoryMode.MODE_GC )
        ckpt( "p0" )
        # 每轮 50 段 split = 51 个 sobj + 1 arr 入池；300 轮 ≈ 15600 池对象
        # ≫ 阈值 512：填充循环内多次同步 collect 必然发生
        Int32 r1 = wave( 300, 50 )
        Console.println( "wave1 ok=" + r1.toString() + " acc=" + acc.toString()
            + " gcCyc=" + Memory.gcCycleCount().toString() )
        ckpt( "p1" )
        Int32 r2 = wave( 300, 50 )
        Console.println( "wave2 ok=" + r2.toString() + " acc=" + acc.toString() )
        ckpt( "p2" )
        Int32 r3 = wave( 300, 100 )
        Console.println( "wave3 ok=" + r3.toString() + " acc=" + acc.toString() )
        ckpt( "p3" )
        if r1 + r2 + r3 == 3
        {
            Console.println( "WindowGcProbe PASS acc=" + acc.toString() )
        }
        else
        {
            Console.println( "WindowGcProbe FAIL" )
        }
    }
}
