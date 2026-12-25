import Std;
import Math;

# 形态 C 收尾取证探针：
#   1) 宿主方法**异常退出**时，exit 钩子当前是否仍抓栈顶当返回值 / 仍判定 ensures
#   2) void 宿主方法的 result 抓拍行为
#   3) 同一规则串跨使用点重复编译（编译缓存前基线）
enum ProbeError extends Error
{
    Boom = 1
}

class PathHost
{
    @Ensure("result > 0")
    public Int32 boom( Int32 a ) throws
    {
        Int32 lvX = a
        throw ProbeError.Boom
    }

    @Ensure("result > 0")
    public void voidHost( Int32 a )
    {
        Int32 lvX = a
    }

    @Require("a > 0")
    public Int32 okHost( Int32 a )
    {
        ret a
    }
}

# 与 PathHost.okHost 同规则串（验证跨使用点重复编译）
class PathHost2
{
    @Require("a > 0")
    public Int32 okHost2( Int32 a )
    {
        ret a
    }
}

# 复现 MathTest 第 11 段形态：clearCache 后构造两个同规则新类
class PathCacheA
{
    @Require("z > 0")
    public Int32 check( Int32 z )
    {
        ret z
    }
}

class PathCacheB
{
    @Require("z > 0")
    public Int32 check( Int32 z )
    {
        ret z
    }
}

class ContractPathProbe
{
    static fun()
    {
        Contract.hardAbort = false
        Console.println( "===== path probe =====" )

        # ── 1) 异常退出：ensures 应**不判定**（设计口径）──
        Contract.clear()
        PathHost lvH = PathHost()
        bool lvCaught = false
        label throwBlock
        {
            Int32 lvOne = 1
            try lvH.boom( lvOne )
        }
        catch ProbeError e
        {
            lvCaught = true
        }
        if lvCaught
        {
            Console.println( "throw caught = yes" )
        }
        else
        {
            Console.println( "throw caught = no" )
        }
        Console.println( "violations after throw = " + Contract.violationCount().toString() )
        Console.println( Contract.summary() )

        # ── 2) void 宿主：result 不应绑定（应记 Unbound 1 条）──
        Contract.clear()
        Int32 lvTwo = 2
        lvH.voidHost( lvTwo )
        Console.println( "violations after void = " + Contract.violationCount().toString() )
        Console.println( Contract.summary() )

        # ── 3) 正常路径 0 违规 ──
        Contract.clear()
        Int32 lvThree = 3
        Int32 lvR = lvH.okHost( lvThree )
        PathHost2 lvH2 = PathHost2()
        Int32 lvR2 = lvH2.okHost2( lvThree )
        Console.println( "ok r=" + lvR.toString() + " r2=" + lvR2.toString() )
        Console.println( "violations after ok = " + Contract.violationCount().toString() )

        # ── 4) 规则编译缓存诊断 ──
        Console.println( "cacheSize=" + Contract.cacheSize().toString() )
        Console.println( "compileCount=" + Contract.compileCount().toString() )
        Console.println( "cacheHits=" + Contract.cacheHits().toString() )
        Contract.clearCache()
        Console.println( "after clearCache size=" + Contract.cacheSize().toString() )
        Int32 lvFour = 4
        Int32 lvR3 = lvH2.okHost2( lvFour )
        Console.println( "after clearCache r3=" + lvR3.toString() )
        Console.println( "compileCount2=" + Contract.compileCount().toString() )

        # ── 5) clearCache 后构造两个同规则新类并调用 ──
        Contract.clear()
        Contract.clearCache()
        PathCacheA lvA = PathCacheA()
        PathCacheB lvB = PathCacheB()
        Int32 lvFive = 5
        Int32 lvRa = lvA.check( lvFive )
        Int32 lvNegOne = 0 - 1
        Int32 lvRb = lvB.check( lvNegOne )
        Console.println( "cache hosts r=" + lvRa.toString() + "," + lvRb.toString() )
        Console.println( "violations=" + Contract.violationCount().toString() )
        Console.println( "compileCount3=" + Contract.compileCount().toString() )
        Console.println( "cacheHits3=" + Contract.cacheHits().toString() )
        Console.println( "cacheSize3=" + Contract.cacheSize().toString() )
    }
}
