import Std;

# ── 宿主：requires/ensures 真语法子句（P6c 终态）──────────────────────────
# 方法签名直接书写子句，前端 ContractExpandManager 展开为：
#   原函数 → private {name}__impl（函数体不动）
#   包装器 → requires 检查 + {RetType} result = __impl(...) + ensures 检查 + ret result
# 违规抛 Core.ClauseError.Require / ClauseError.Ensure，调用方 label{}catch{} 捕获。
class SyntaxContractHost
{
    static Int32 bodyRuns = 0

    # requires + ensures 双子句：实现体带副作用计数
    requires (pLo <= pHi)
    ensures (result >= pLo && result <= pHi)
    public Int32 clamp( Int32 pV, Int32 pLo, Int32 pHi ) throws
    {
        SyntaxContractHost.bodyRuns = SyntaxContractHost.bodyRuns + 1
        Int32 lvR = pV
        if lvR < pLo
        {
            lvR = pLo
        }
        if lvR > pHi
        {
            lvR = pHi
        }
        ret lvR
    }

    # 仅 requires 的 void 方法
    requires (pA > 0)
    public void touch( Int32 pA ) throws
    {
        SyntaxContractHost.bodyRuns = SyntaxContractHost.bodyRuns + 1
    }

    # 多 ret 单出口：两个 ret 路径都必须经过 ensures 检查
    ensures (result < 2)
    public Int32 parityValue( Int32 pN ) throws
    {
        if pN % 2 == 0
        {
            ret 2
        }
        ret 1
    }

    # ensures 违规宿主：恒返 0
    ensures (result > 0)
    public Int32 alwaysZero( Int32 pA ) throws
    {
        SyntaxContractHost.bodyRuns = SyntaxContractHost.bodyRuns + 1
        ret 0
    }

    # 静态方法 + requires 引用另一参数
    requires (pFactor != 0)
    public static Int32 scale( Int32 pV, Int32 pFactor ) throws
    {
        SyntaxContractHost.bodyRuns = SyntaxContractHost.bodyRuns + 1
        ret pV * pFactor
    }
}

class SyntaxContractTest
{
    static Int32 pass = 0
    static Int32 fail = 0

    static void th( string pName, bool pOk )
    {
        if pOk
        {
            Console.println( "PASS " + pName )
            SyntaxContractTest.pass = SyntaxContractTest.pass + 1
        }
        else
        {
            Console.println( "FAIL " + pName )
            SyntaxContractTest.fail = SyntaxContractTest.fail + 1
        }
    }

    static void thKind( string pName, Int32 pGot, Int32 pWant )
    {
        SyntaxContractTest.th( pName, pGot == pWant )
    }

    static Int32 total()
    {
        ret SyntaxContractTest.pass + SyntaxContractTest.fail
    }

    static void fun()
    {
        SyntaxContractHost lvH = SyntaxContractHost()

        # ── 1) 正常路径：requires + ensures 均通过，实现体执行一次 ──
        SyntaxContractHost.bodyRuns = 0
        Int32 lvC = lvH.clamp( 5, 1, 10 )
        SyntaxContractTest.th( "clamp in-range value", lvC == 5 )
        SyntaxContractTest.thKind( "clamp in-range body ran once", SyntaxContractHost.bodyRuns, 1 )

        Int32 lvC2 = lvH.clamp( 99, 1, 10 )
        SyntaxContractTest.th( "clamp hi-bound value", lvC2 == 10 )

        # ── 2) requires 违规：入口即抛 + 实现体不执行 ──
        SyntaxContractHost.bodyRuns = 0
        bool lvCaughtR = false
        label requireBlock
        {
            Int32 lvLo = 10
            Int32 lvHi = 1
            Int32 lvV = 5
            try lvH.clamp( lvV, lvLo, lvHi )
        }
        catch ClauseError eR
        {
            lvCaughtR = true
        }
        SyntaxContractTest.th( "require violation caught", lvCaughtR )
        SyntaxContractTest.thKind( "require violation body skipped", SyntaxContractHost.bodyRuns, 0 )

        # ── 3) ensures 违规：实现体已执行 + 异常可捕获 ──
        SyntaxContractHost.bodyRuns = 0
        bool lvCaughtE = false
        label ensureBlock
        {
            Int32 lvA = 7
            try lvH.alwaysZero( lvA )
        }
        catch ClauseError eE
        {
            lvCaughtE = true
        }
        SyntaxContractTest.th( "ensure violation caught", lvCaughtE )
        SyntaxContractTest.thKind( "ensure violation body ran once", SyntaxContractHost.bodyRuns, 1 )

        # ── 4) 多 ret 单出口：偶数路径 ret 2 触发 ensures 违规 ──
        bool lvCaughtM1 = false
        label evenBlock
        {
            Int32 lvEven = 4
            try lvH.parityValue( lvEven )
        }
        catch ClauseError eM1
        {
            lvCaughtM1 = true
        }
        SyntaxContractTest.th( "multi-ret even path ensure violation caught", lvCaughtM1 )

        # ── 5) 多 ret 单出口：奇数路径 ret 1 通过 ensures ──
        Int32 lvOdd = 3
        Int32 lvP = lvH.parityValue( lvOdd )
        SyntaxContractTest.th( "multi-ret odd path passes ensure", lvP == 1 )

        # ── 6) void + requires：违规捕获 + 实现体不执行；正常路径执行 ──
        SyntaxContractHost.bodyRuns = 0
        bool lvCaughtV = false
        label voidBlock
        {
            Int32 lvNeg = 0 - 1
            try lvH.touch( lvNeg )
        }
        catch ClauseError eV
        {
            lvCaughtV = true
        }
        SyntaxContractTest.th( "void require violation caught", lvCaughtV )
        SyntaxContractTest.thKind( "void require violation body skipped", SyntaxContractHost.bodyRuns, 0 )

        SyntaxContractHost.bodyRuns = 0
        lvH.touch( 1 )
        SyntaxContractTest.thKind( "void ok path body ran once", SyntaxContractHost.bodyRuns, 1 )

        # ── 7) 静态方法 requires：违规捕获 / 正常返回 ──
        bool lvCaughtS = false
        label staticBlock
        {
            Int32 lvZf = 0
            Int32 lvTn = 10
            try SyntaxContractHost.scale( lvTn, lvZf )
        }
        catch ClauseError eS
        {
            lvCaughtS = true
        }
        SyntaxContractTest.th( "static require violation caught", lvCaughtS )

        Int32 lvTen = 10
        Int32 lvThree = 3
        Int32 lvSc = SyntaxContractHost.scale( lvTen, lvThree )
        SyntaxContractTest.th( "static ok path returns product", lvSc == 30 )

        Console.println( "SyntaxContract pass=" + SyntaxContractTest.pass.toString() + " fail=" + SyntaxContractTest.fail.toString() )
    }
}
