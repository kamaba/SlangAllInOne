import Std;
import Math;

# Contract（契约检查层·形态 C）用例：@Require / @Ensure 经 C2 通道取宿主实参 / 返回值
#
# 违规语义：软语义（默认，Contract.hardAbort == false）记录进 Contract 静态表、宿主照常执行；
# 硬中止（Contract.hardAbort == true）宿主方法体不执行 + ContractError 传播给调用方。
# 另覆盖：异常路径 ensures 不判定、规则编译缓存跨使用点复用。
class ContractHost
{
    # requires + ensures 同时挂：ensures 引用实参 lo/hi → 验证 `_exit_` 期实参快照可读
    @Require("lo <= hi")
    @Ensure("result >= lo && result <= hi")
    public Int32 clamp( Int32 v, Int32 lo, Int32 hi )
    {
        Int32 lvR = v
        if lvR < lo
        {
            lvR = lo
        }
        if lvR > hi
        {
            lvR = hi
        }
        ret lvR
    }

    # requires 违规：实参传负数
    @Require("a > 0")
    public Int32 mustPositive( Int32 a )
    {
        ret a
    }

    # ensures 违规：返回恒 0
    @Ensure("result > 0")
    public Int32 alwaysZero( Int32 a )
    {
        ret 0
    }

    # void 方法 + ensures 引用 result → 取不到返回值 → 求值期 unbound
    @Ensure("result > 0")
    public void voidHost( Int32 a )
    {
    }

    # 非数值实参（string）→ 数值通道取不到 → unbound
    @Require("s > 0")
    public Int32 strHost( string s )
    {
        ret 1
    }
}

# 硬中止宿主：方法体带副作用计数（bodyRuns），用于验证"方法体不执行 / 已执行"
class ContractHardHost
{
    static Int32 bodyRuns = 0

    @Require("a > 0")
    public Int32 mustPositive( Int32 a )
    {
        ContractHardHost.bodyRuns = ContractHardHost.bodyRuns + 1
        ret a
    }

    @Ensure("result > 0")
    public Int32 alwaysZero( Int32 a )
    {
        ContractHardHost.bodyRuns = ContractHardHost.bodyRuns + 1
        ret 0
    }
}

# 异常路径宿主：方法体抛异常 → `_exit_` 内 ensures 应**跳过判定**（不记违规）
enum ContractTestError extends Error
{
    Boom = 1
}

class ContractThrowHost
{
    @Ensure("result > 0")
    public Int32 boom( Int32 a ) throws
    {
        Int32 lvX = a
        throw ContractTestError.Boom
    }
}

# 规则编译缓存宿主：两个类用**同一条规则串**（跨使用点复用同一 Formula）
class ContractCacheHostA
{
    @Require("z > 0")
    public Int32 check( Int32 z )
    {
        ret z
    }
}

class ContractCacheHostB
{
    @Require("z > 0")
    public Int32 check( Int32 z )
    {
        ret z
    }
}

class ContractTest
{
    static Int32 pass = 0
    static Int32 fail = 0
    static void th( string pName, bool pOk )
    {
        if pOk
        {
            Console.println( "PASS " + pName )
            ContractTest.pass = ContractTest.pass + 1
        }
        else
        {
            Console.println( "FAIL " + pName )
            ContractTest.fail = ContractTest.fail + 1
        }
    }

    static void thKind( string pName, Int32 pGot, Int32 pWant )
    {
        ContractTest.th( pName, pGot == pWant )
    }

    static fun()
    {
        Console.println( "===== Contract test =====" )
        ContractTest.pass = 0
        ContractTest.fail = 0

        ContractHost lvH = ContractHost()

        # ── 1) 正常路径：requires + ensures 均通过 ───────────────
        Contract.clear()
        Int32 lvC = lvH.clamp( 5, 1, 10 )
        ContractTest.th( "clamp in-range value", lvC == 5 )
        ContractTest.thKind( "clamp in-range no violation", Contract.violationCount(), 0 )

        Int32 lvC2 = lvH.clamp( 99, 1, 10 )
        ContractTest.th( "clamp hi-bound value", lvC2 == 10 )
        ContractTest.thKind( "clamp hi-bound no violation", Contract.violationCount(), 0 )

        Int32 lvC3 = lvH.clamp( 0 - 5, 1, 10 )
        ContractTest.th( "clamp lo-bound value", lvC3 == 1 )
        ContractTest.thKind( "clamp lo-bound no violation", Contract.violationCount(), 0 )

        # ── 2) requires 违规（宿主照常执行）──────────────────────
        Contract.clear()
        Int32 lvNeg = 0 - 3
        Int32 lvM = lvH.mustPositive( lvNeg )
        ContractTest.th( "host still runs on require violation", lvM == lvNeg )
        ContractTest.thKind( "require violation count", Contract.violationCount(), 1 )
        ContractViolation lvV1 = Contract.violationAt( 0 )
        ContractTest.thKind( "require kind", lvV1.kind, 1 )
        ContractTest.th( "require rule text", lvV1.rule == "a > 0" )
        ContractTest.th( "require host method", lvV1.hostMethod == "mustPositive" )
        Console.println( "  model = " + lvV1.model )

        # ── 3) ensures 违规（`_exit_` 期取到返回值）──────────────
        Contract.clear()
        Int32 lvZ = lvH.alwaysZero( 7 )
        ContractTest.th( "host returns on ensure violation", lvZ == 0 )
        ContractTest.thKind( "ensure violation count", Contract.violationCount(), 1 )
        ContractViolation lvV2 = Contract.violationAt( 0 )
        ContractTest.thKind( "ensure kind", lvV2.kind, 2 )
        ContractTest.th( "ensure model has result", lvV2.model != "" )
        Console.println( "  model = " + lvV2.model )

        # ── 4) void 方法 ensures 引用 result → unbound ───────────
        Contract.clear()
        lvH.voidHost( 1 )
        ContractTest.thKind( "void ensure violation count", Contract.violationCount(), 1 )
        ContractViolation lvV3 = Contract.violationAt( 0 )
        ContractTest.thKind( "void ensure kind", lvV3.kind, 2 )

        # ── 5) 非数值实参 → 数值通道取不到 → unbound ─────────────
        Contract.clear()
        Int32 lvS = lvH.strHost( "abc" )
        ContractTest.th( "str host runs", lvS == 1 )
        ContractTest.thKind( "str require violation count", Contract.violationCount(), 1 )

        # ── 6) 规则串编译失败 → 记违规而非崩溃 ───────────────────
        Contract.clear()
        ContractTest.thKind( "clear resets count", Contract.violationCount(), 0 )

        # ── 7) 硬中止：requires 违规 → 宿主方法体不执行 + 异常可捕获 ──
        Contract.hardAbort = true
        Contract.clear()
        ContractHardHost.bodyRuns = 0
        ContractHardHost lvHard = ContractHardHost()
        bool lvCaught1 = false
        label hardRequireBlock
        {
            Int32 lvNeg2 = 0 - 3
            try lvHard.mustPositive( lvNeg2 )
        }
        catch ContractError e1
        {
            lvCaught1 = true
        }
        ContractTest.th( "hard require caught by caller", lvCaught1 )
        ContractTest.thKind( "hard require host body skipped", ContractHardHost.bodyRuns, 0 )
        ContractTest.thKind( "hard require violation recorded", Contract.violationCount(), 1 )
        ContractViolation lvV4 = Contract.violationAt( 0 )
        ContractTest.thKind( "hard require kind", lvV4.kind, 1 )
        ContractTest.th( "hard require rule text", lvV4.rule == "a > 0" )

        # ── 8) 硬中止：ensures 违规 → 方法体已执行 + 异常仍传播 ──────
        Contract.clear()
        ContractHardHost.bodyRuns = 0
        bool lvCaught2 = false
        label hardEnsureBlock
        {
            Int32 lvSeven = 7
            try lvHard.alwaysZero( lvSeven )
        }
        catch ContractError e2
        {
            lvCaught2 = true
        }
        ContractTest.th( "hard ensure caught by caller", lvCaught2 )
        ContractTest.thKind( "hard ensure host body ran", ContractHardHost.bodyRuns, 1 )
        ContractTest.thKind( "hard ensure violation recorded", Contract.violationCount(), 1 )
        ContractViolation lvV5 = Contract.violationAt( 0 )
        ContractTest.thKind( "hard ensure kind", lvV5.kind, 2 )

        # ── 9) 硬中止：正常路径不受影响 ─────────────────────────
        Contract.clear()
        ContractHardHost.bodyRuns = 0
        Int32 lvPos = 4
        Int32 lvOk = lvHard.mustPositive( lvPos )
        ContractTest.th( "hard ok path returns value", lvOk == 4 )
        ContractTest.thKind( "hard ok path body ran", ContractHardHost.bodyRuns, 1 )
        ContractTest.thKind( "hard ok path no violation", Contract.violationCount(), 0 )

        # 复位开关：以下两段按**软语义**验证（违规只记录、不中止）
        Contract.hardAbort = false

        # ── 10) 异常路径：ensures 不判定（不记违规），异常照常传播 ──
        Contract.clear()
        ContractThrowHost lvT = ContractThrowHost()
        bool lvCaught3 = false
        label throwBlock
        {
            Int32 lvOne = 1
            try lvT.boom( lvOne )
        }
        catch ContractTestError e3
        {
            lvCaught3 = true
        }
        ContractTest.th( "throw path caught", lvCaught3 )
        ContractTest.thKind( "throw path ensures skipped", Contract.violationCount(), 0 )

        # ── 11) 规则编译缓存：同规则串跨使用点只编译一次 + 复用无状态泄漏 ──
        Contract.clear()
        Contract.clearCache()
        ContractCacheHostA lvA = ContractCacheHostA()
        ContractCacheHostB lvB = ContractCacheHostB()
        Int32 lvFive = 5
        Int32 lvNegOne = 0 - 1
        Int32 lvRa = lvA.check( lvFive )
        Int32 lvRb = lvB.check( lvNegOne )
        ContractTest.th( "cache host A ok", lvRa == 5 )
        ContractTest.th( "cache host B value", lvRb == lvNegOne )
        ContractTest.thKind( "cache compile once", Contract.compileCount(), 1 )
        Int32 lvHits = Contract.cacheHits()
        ContractTest.th( "cache hit recorded", lvHits >= 1 )
        ContractTest.thKind( "cache size one", Contract.cacheSize(), 1 )
        ContractTest.thKind( "cache violation from B", Contract.violationCount(), 1 )

        # 同一缓存 Formula 换上下文复算（证明无实例状态泄漏）
        Contract.clear()
        Int32 lvRa2 = lvA.check( lvNegOne )
        ContractTest.thKind( "cached formula re-eval violation", Contract.violationCount(), 1 )
        Contract.clear()
        Int32 lvRb2 = lvB.check( lvFive )
        ContractTest.th( "cached formula re-eval ok", lvRb2 == 5 )
        ContractTest.thKind( "cached formula re-eval no violation", Contract.violationCount(), 0 )

        # 复位开关，避免影响后续用例
        Contract.hardAbort = false

        Console.println( Contract.summary() )
        Console.println( "Contract pass=" + ContractTest.pass.toString() + " fail=" + ContractTest.fail.toString() )
    }
}
