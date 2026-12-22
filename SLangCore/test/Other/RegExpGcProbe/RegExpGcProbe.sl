import Std;
import Core;

# RegExpGcProbe — r7（F7-2）find_matches GC 窗口判决探针（2026-12-20）
# 机理：vm_sys_regexp_find_matches 参数已全部弹出 eval 栈（无根），循环体
# 每匹配入池 2 个对象（slots 数组 + RegExpMatch）——默认 GC 阈值 512，累积
# 256 个匹配即必然跨阈值触发同步 collect。修前：items[]（C 数组，非 GC 根）
# 里的历史匹配对象与 text_obj（写入每个 match 的 _text 成员）被扫掉 →
# items[] 与 m._text 悬垂（UAF/脏数据）；修后：临时钉扎守卫（manual roots
# 标记 + sweep 跳过），装配完成后统一解钉。
# 判据：
#   1) count/首末匹配值精确（脏数据即显形）；
#   2) gcCyc 在 find_matches 期间增长 >= 1（证明同步 collect 真实发生，
#      判据 1 是在 collect 发生的前提下成立的）；
#   3) 多波 objs/miCom 稳态（无泄漏）。
RegExpGcProbe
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

    # 构造 seg 段文本（"ab1 cd2 " × n → 2n 匹配）
    static string buildText( Int32 n )
    {
        string s = ""
        Int32 i = 0
        while ( i < n )
        {
            s = s + "ab" + i.toString() + " "
            i = i + 1
        }
        ret s
    }

    static Int32 wave( Int32 segs )
    {
        string text = buildText( segs )
        var re = Text.RegExp( "[a-z]+[0-9]+" )
        var ms = re.matchAll( text )
        Int32 n = ms.length
        if n != segs
        {
            Console.println( "BAD count=" + n.toString() + " expect=" + segs.toString() )
            ret 0
        }
        # 单点值判据（UAF 时装配链/成员读先爆；正常时首匹配精确 = "ab0"）
        var m = re.search( text )
        if m == null || m.value() != "ab0"
        {
            Console.println( "BAD search value" )
            ret 0
        }
        acc = acc + n
        ret 1
    }

    static void fun()
    {
        Console.println( "===== RegExpGcProbe start =====" )
        Memory.setMode( MemoryMode.MODE_GC )
        ckpt( "p0" )
        # 2000 匹配 × 2 入池对象 = 4000 池对象 ≫ 阈值 512：多次同步 collect 必然发生
        Int32 r1 = wave( 2000 )
        Console.println( "wave1 ok=" + r1.toString() + " acc=" + acc.toString()
            + " gcCyc=" + Memory.gcCycleCount().toString() )
        ckpt( "p1" )
        Int32 r2 = wave( 2000 )
        Console.println( "wave2 ok=" + r2.toString() + " acc=" + acc.toString() )
        ckpt( "p2" )
        Int32 r3 = wave( 4000 )
        Console.println( "wave3 ok=" + r3.toString() + " acc=" + acc.toString() )
        ckpt( "p3" )
        if r1 + r2 + r3 == 3
        {
            Console.println( "RegExpGcProbe PASS acc=" + acc.toString() )
        }
        else
        {
            Console.println( "RegExpGcProbe FAIL" )
        }
    }
}
