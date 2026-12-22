import Std;
import Core;

# ParserGcProbe — r9（F9-A1）四 parser 建树 GC 窗口判决探针（2026-12-21）
# 机理：Json/Yaml/Toml/Xml 的 SystemXxxParse 在 C 层批量建输出树——节点
# vm_object_new_by_runtime_class + vm_pool_add_object 后仅由 C 局部指针持有
# （root 压栈接根前求值栈实参已弹出），f11 的 pending_protect 只护「当次
# 入池对象」那一瞬。建树期任意新节点/字符串成员入池跨 GC 阈值即同步
# collect，半成品整树（含已挂接的祖先/兄弟链）WHITE 被 sweep——C 代码
# 继续写已释放内存（UAF），root 悬垂压栈。
# 修后：vm_gc_defer_begin/end 建树窗口，collect 顺延到 root 接根后。
# 判据：
#   1) 每轮 parse 的 nodeCount 与首末 key 精确（树被 sweep 即显形）；
#   2) gcCyc 期间增长（同步 collect 真实发生，判据 1 的前提）；
#   3) 多波 objs/miCom 稳态（无泄漏，无残留 defer）。
ParserGcProbe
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

    static string buildJsonText( Int32 n )
    {
        string s = "{"
        Int32 i = 0
        while ( i < n )
        {
            if i > 0
            {
                s = s + ","
            }
            s = s + "\"k" + i.toString() + "\":\"v" + i.toString() + "\""
            i = i + 1
        }
        ret s + "}"
    }

    static string buildYamlText( Int32 n )
    {
        string s = ""
        Int32 i = 0
        while ( i < n )
        {
            s = s + "k" + i.toString() + ": v" + i.toString() + "\n"
            i = i + 1
        }
        ret s
    }

    static string buildTomlText( Int32 n )
    {
        string s = ""
        Int32 i = 0
        while ( i < n )
        {
            s = s + "k" + i.toString() + " = \"v" + i.toString() + "\"\n"
            i = i + 1
        }
        ret s
    }

    static string buildXmlText( Int32 n )
    {
        string s = "<r>"
        Int32 i = 0
        while ( i < n )
        {
            s = s + "<k" + i.toString() + ">v" + i.toString() + "</k" + i.toString() + ">"
            i = i + 1
        }
        ret s + "</r>"
    }

    static Int32 oneJson( Int32 n )
    {
        BaseJson j = BaseJson( buildJsonText( n ) )
        if j.nodeCount != n + 1
        {
            Console.println( "BAD json nodeCount=" + j.nodeCount.toString() )
            ret 0
        }
        if j.getStr( "k0", "" ) != "v0" || j.getStr( "k" + ( n - 1 ).toString(), "" ) != "v" + ( n - 1 ).toString()
        {
            Console.println( "BAD json ends" )
            ret 0
        }
        ret 1
    }

    static Int32 oneYaml( Int32 n )
    {
        BaseYaml y = BaseYaml( buildYamlText( n ) )
        if y.nodeCount != n + 1
        {
            Console.println( "BAD yaml nodeCount=" + y.nodeCount.toString() )
            ret 0
        }
        if y.getStr( "k0", "" ) != "v0" || y.getStr( "k" + ( n - 1 ).toString(), "" ) != "v" + ( n - 1 ).toString()
        {
            Console.println( "BAD yaml ends" )
            ret 0
        }
        ret 1
    }

    static Int32 oneToml( Int32 n )
    {
        BaseToml t = BaseToml( buildTomlText( n ) )
        if t.nodeCount != n + 1
        {
            Console.println( "BAD toml nodeCount=" + t.nodeCount.toString() )
            ret 0
        }
        if t.getStr( "k0", "" ) != "v0" || t.getStr( "k" + ( n - 1 ).toString(), "" ) != "v" + ( n - 1 ).toString()
        {
            Console.println( "BAD toml ends" )
            ret 0
        }
        ret 1
    }

    static Int32 oneXml( Int32 n )
    {
        BaseXml x = BaseXml( buildXmlText( n ) )
        # XML 根 + n 个子元素；属性节点会计入 nodeCount（无属性时 = n + 1）
        if x.nodeCount != n + 1
        {
            Console.println( "BAD xml nodeCount=" + x.nodeCount.toString() )
            ret 0
        }
        if x.select( "k0" ) == null || x.select( "k" + ( n - 1 ).toString() ) == null
        {
            Console.println( "BAD xml ends" )
            ret 0
        }
        ret 1
    }

    static Int32 waveJson( Int32 rounds, Int32 n )
    {
        Int32 i = 0
        while ( i < rounds )
        {
            if oneJson( n ) == 0
            {
                ret 0
            }
            i = i + 1
        }
        acc = acc + rounds
        ret 1
    }

    static Int32 waveYaml( Int32 rounds, Int32 n )
    {
        Int32 i = 0
        while ( i < rounds )
        {
            if oneYaml( n ) == 0
            {
                ret 0
            }
            i = i + 1
        }
        acc = acc + rounds
        ret 1
    }

    static Int32 waveToml( Int32 rounds, Int32 n )
    {
        Int32 i = 0
        while ( i < rounds )
        {
            if oneToml( n ) == 0
            {
                ret 0
            }
            i = i + 1
        }
        acc = acc + rounds
        ret 1
    }

    static Int32 waveXml( Int32 rounds, Int32 n )
    {
        Int32 i = 0
        while ( i < rounds )
        {
            if oneXml( n ) == 0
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
        Console.println( "===== ParserGcProbe start =====" )
        Memory.setMode( MemoryMode.MODE_GC )
        ckpt( "p0" )
        # 每轮 400 key 文档 ≈ 800+ 池对象（节点 + 字符串成员），远超
        # GC 阈值 512：建树期同步 collect 必然多次发生
        Int32 r1 = waveJson( 200, 400 )
        Console.println( "waveJson ok=" + r1.toString() + " acc=" + acc.toString()
            + " gcCyc=" + Memory.gcCycleCount().toString() )
        ckpt( "p1" )
        Int32 r2 = waveYaml( 200, 400 )
        Console.println( "waveYaml ok=" + r2.toString() + " acc=" + acc.toString() )
        ckpt( "p2" )
        Int32 r3 = waveToml( 200, 400 )
        Console.println( "waveToml ok=" + r3.toString() + " acc=" + acc.toString() )
        ckpt( "p3" )
        Int32 r4 = waveXml( 200, 400 )
        Console.println( "waveXml ok=" + r4.toString() + " acc=" + acc.toString() )
        ckpt( "p4" )
        if r1 + r2 + r3 + r4 == 4
        {
            Console.println( "ParserGcProbe PASS acc=" + acc.toString() )
        }
        else
        {
            Console.println( "ParserGcProbe FAIL" )
        }
    }
}
