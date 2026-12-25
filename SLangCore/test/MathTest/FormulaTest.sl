import Std;
import Math;

# Formula 引擎用例（v0.2 M1）：解析 / 绑定 / 求值 / 错误协议 / 内建函数
class FormulaTest
{
    static Int32 pass = 0
    static Int32 fail = 0

    static void th( string pName, bool pOk )
    {
        if pOk
        {
            Console.println( "PASS " + pName )
            FormulaTest.pass = FormulaTest.pass + 1
        }
        else
        {
            Console.println( "FAIL " + pName )
            FormulaTest.fail = FormulaTest.fail + 1
        }
    }

    static void thNum( string pName, Float64 pGot, Float64 pWant )
    {
        Float64 lvD = pGot - pWant
        if lvD < 0.0d
        {
            lvD = 0.0d - lvD
        }
        FormulaTest.th( pName, lvD < 0.000001d )
    }

    static void thKind( string pName, Int32 pGot, Int32 pWant )
    {
        FormulaTest.th( pName, pGot == pWant )
    }

    static void fun()
    {
        Console.println( "===== Formula test =====" )
        FormulaTest.pass = 0
        FormulaTest.fail = 0

        # ── 基础算术与优先级 ─────────────────────────────
        Formula lvF = Formula.compile( "(base + bonus) * taxRate - deduct" )
        FormulaTest.th( "compile valid", lvF.isValid() )
        lvF.bindVar( "base", 10000.0d )
        lvF.bindVar( "bonus", 2000.0d )
        lvF.bindVar( "taxRate", 0.1d )
        lvF.bindVar( "deduct", 1000.0d )
        FormulaValue lvV = lvF.eval()
        FormulaTest.thKind( "eval ok", lvV.errKind, 0 )
        FormulaTest.thNum( "(base+bonus)*taxRate-deduct", lvV.num, 200.0d )

        # setVar 覆盖已绑定变量
        FormulaTest.th( "setVar existing", lvF.setVar( "bonus", 0.0d ) )
        FormulaValue lvV2 = lvF.eval()
        FormulaTest.thNum( "setVar re-eval", lvV2.num, 0.0d )
        # setVar 不新增变量
        FormulaTest.th( "setVar missing false", !lvF.setVar( "nope", 1.0d ) )

        Formula lvP = Formula.compile( "2 + 3 * 4" )
        FormulaValue lvP1 = lvP.eval()
        FormulaTest.thNum( "precedence", lvP1.num, 14.0d )

        Formula lvP2 = Formula.compile( "(2 + 3) * 4" )
        FormulaValue lvP3 = lvP2.eval()
        FormulaTest.thNum( "parentheses", lvP3.num, 20.0d )

        Formula lvPow = Formula.compile( "2 ^ 3 ^ 2" )
        FormulaValue lvPowV = lvPow.eval()
        FormulaTest.thNum( "pow right assoc", lvPowV.num, 512.0d )

        Formula lvNeg = Formula.compile( "-3 + 5" )
        FormulaValue lvNegV = lvNeg.eval()
        FormulaTest.thNum( "unary neg", lvNegV.num, 2.0d )

        Formula lvMod = Formula.compile( "7 % 3" )
        FormulaValue lvModV = lvMod.eval()
        FormulaTest.thNum( "mod", lvModV.num, 1.0d )

        Formula lvDec = Formula.compile( "0.1 + 0.2" )
        FormulaValue lvDecV = lvDec.eval()
        FormulaTest.thNum( "decimal literal", lvDecV.num, 0.3d )

        # 常量折叠：2 * 3 编译期折叠为常量（foldCount 计数）
        Formula lvFold = Formula.compile( "2 * 3" )
        FormulaTest.th( "const fold happened", lvFold.foldCount == 1 )
        FormulaValue lvFoldV = lvFold.eval()
        FormulaTest.thNum( "const fold value", lvFoldV.num, 6.0d )

        # 除零不折叠（保留运行期错误协议）
        Formula lvNoFold = Formula.compile( "1 / 0" )
        FormulaTest.th( "div by zero not folded", lvNoFold.foldCount == 0 )
        FormulaValue lvNoFoldV = lvNoFold.eval()
        FormulaTest.thKind( "div by zero still errors", lvNoFoldV.errKind, 2 )

        # 含变量不折叠
        Formula lvVarFold = Formula.compile( "x * 2 + 1" )
        FormulaTest.th( "variable expr not folded", lvVarFold.foldCount == 0 )

        # ── 比较 / 逻辑 / 短路 / 三元 ─────────────────────
        Formula lvCmp = Formula.compile( "3 > 2" )
        FormulaValue lvCmpV = lvCmp.eval()
        FormulaTest.thNum( "compare true", lvCmpV.num, 1.0d )

        Formula lvCmp2 = Formula.compile( "2 != 2" )
        FormulaValue lvCmp2V = lvCmp2.eval()
        FormulaTest.thNum( "compare ne false", lvCmp2V.num, 0.0d )

        Formula lvAnd = Formula.compile( "0 && (1 / 0)" )
        FormulaValue lvAndV = lvAnd.eval()
        FormulaTest.thKind( "and short circuit no error", lvAndV.errKind, 0 )
        FormulaTest.thNum( "and short circuit value", lvAndV.num, 0.0d )

        Formula lvOr = Formula.compile( "1 || (1 / 0)" )
        FormulaValue lvOrV = lvOr.eval()
        FormulaTest.thKind( "or short circuit no error", lvOrV.errKind, 0 )
        FormulaTest.thNum( "or short circuit value", lvOrV.num, 1.0d )

        Formula lvNot = Formula.compile( "!0" )
        FormulaValue lvNotV = lvNot.eval()
        FormulaTest.thNum( "not", lvNotV.num, 1.0d )

        Formula lvTer = Formula.compile( "1 > 0 ? 10 : 20" )
        FormulaValue lvTerV = lvTer.eval()
        FormulaTest.thNum( "ternary true", lvTerV.num, 10.0d )

        Formula lvTer2 = Formula.compile( "1 < 0 ? 10 : 20" )
        FormulaValue lvTer2V = lvTer2.eval()
        FormulaTest.thNum( "ternary false", lvTer2V.num, 20.0d )

        # ── 内建函数 ─────────────────────────────────────
        Formula lvAbs = Formula.compile( "abs(-3)" )
        FormulaValue lvAbsV = lvAbs.eval()
        FormulaTest.thNum( "abs", lvAbsV.num, 3.0d )

        Formula lvMin = Formula.compile( "min(2, 3)" )
        FormulaValue lvMinV = lvMin.eval()
        FormulaTest.thNum( "min", lvMinV.num, 2.0d )

        Formula lvMax = Formula.compile( "max(2, 3)" )
        FormulaValue lvMaxV = lvMax.eval()
        FormulaTest.thNum( "max", lvMaxV.num, 3.0d )

        Formula lvClamp = Formula.compile( "clamp(5, 0, 3)" )
        FormulaValue lvClampV = lvClamp.eval()
        FormulaTest.thNum( "clamp", lvClampV.num, 3.0d )

        Formula lvSqrt = Formula.compile( "sqrt(16)" )
        FormulaValue lvSqrtV = lvSqrt.eval()
        FormulaTest.thNum( "sqrt", lvSqrtV.num, 4.0d )

        Formula lvPow2 = Formula.compile( "pow(2, 10)" )
        FormulaValue lvPow2V = lvPow2.eval()
        FormulaTest.thNum( "pow fn", lvPow2V.num, 1024.0d )

        Formula lvIf = Formula.compile( "if(1, 7, 8)" )
        FormulaValue lvIfV = lvIf.eval()
        FormulaTest.thNum( "if fn", lvIfV.num, 7.0d )

        Formula lvNear = Formula.compile( "near(1.0, 1.0001, 0.001)" )
        FormulaValue lvNearV = lvNear.eval()
        FormulaTest.thNum( "near fn", lvNearV.num, 1.0d )

        # ── 错误协议 ─────────────────────────────────────
        Formula lvUnb = Formula.compile( "x + 1" )
        FormulaValue lvUnbV = lvUnb.eval()
        FormulaTest.thKind( "unbound variable", lvUnbV.errKind, 1 )

        Formula lvDiv = Formula.compile( "1 / 0" )
        FormulaValue lvDivV = lvDiv.eval()
        FormulaTest.thKind( "division by zero", lvDivV.errKind, 2 )

        Formula lvNan = Formula.compile( "sqrt(-1)" )
        FormulaValue lvNanV = lvNan.eval()
        FormulaTest.thKind( "nan result", lvNanV.errKind, 3 )

        Formula lvSyn = Formula.compile( "1 +" )
        FormulaTest.th( "syntax invalid", !lvSyn.isValid() )
        FormulaTest.thKind( "syntax kind", lvSyn.errorKind(), 5 )

        Formula lvSyn2 = Formula.compile( "1 = 2" )
        FormulaTest.th( "single equals invalid", !lvSyn2.isValid() )

        Formula lvUnk = Formula.compile( "foo(1)" )
        FormulaTest.th( "unknown func invalid", !lvUnk.isValid() )
        FormulaTest.thKind( "unknown func kind", lvUnk.errorKind(), 6 )

        Formula lvAri = Formula.compile( "abs(1, 2)" )
        FormulaTest.th( "arity compiles", lvAri.isValid() )
        FormulaValue lvAriV = lvAri.eval()
        FormulaTest.thKind( "arity error", lvAriV.errKind, 7 )

        # ── 命名上下文（不污染实例绑定）──────────────────
        Formula lvCtx = Formula.compile( "a + b" )
        FormulaContext lvC = FormulaContext()
        lvC.bindValue( "a", 1.0d )
        lvC.bindValue( "b", 2.0d )
        FormulaValue lvCtxV = lvCtx.evalWith( lvC )
        FormulaTest.thNum( "evalWith", lvCtxV.num, 3.0d )
        FormulaValue lvCtxV2 = lvCtx.eval()
        FormulaTest.thKind( "evalWith leaves unbound", lvCtxV2.errKind, 1 )

        # ── evalStrict 抛错 ──────────────────────────────
        label lvStrict
        {
            Formula lvS = Formula.compile( "1 / 0" )
            Float64 lvSV = lvS.evalStrict()
            Console.println( "unreachable " + lvSV.toString() )
            FormulaTest.th( "evalStrict throws", false )
        }
        catch lvE
        {
            FormulaTest.th( "evalStrict throws", true )
        }

        # ── 二期：数组 / 矩阵变量（§5.3/§5.4 二期列）─────────
        Array<Float64> lvXs = Array<Float64>( 3 )
        lvXs[0] = 1.0d
        lvXs[1] = 2.0d
        lvXs[2] = 3.0d
        Formula lvAgg = Formula.compile( "sum(xs) * 2" )
        FormulaTest.th( "agg compile valid", lvAgg.isValid() )
        FormulaTest.th( "bindArr", lvAgg.bindArr( "xs", lvXs ) )
        FormulaValue lvAggV = lvAgg.eval()
        FormulaTest.thKind( "sum eval ok", lvAggV.errKind, 0 )
        FormulaTest.thNum( "sum value", lvAggV.num, 12.0d )

        Formula lvAvg = Formula.compile( "avg(xs)" )
        lvAvg.bindArr( "xs", lvXs )
        FormulaValue lvAvgV = lvAvg.eval()
        FormulaTest.thNum( "avg value", lvAvgV.num, 2.0d )

        Formula lvCntF = Formula.compile( "count(xs)" )
        lvCntF.bindArr( "xs", lvXs )
        FormulaValue lvCntV = lvCntF.eval()
        FormulaTest.thNum( "count value", lvCntV.num, 3.0d )

        # setArr 覆盖（换数组重算）
        Array<Float64> lvYs = Array<Float64>( 2 )
        lvYs[0] = 10.0d
        lvYs[1] = 20.0d
        FormulaTest.th( "setArr", lvAgg.setArr( "xs", lvYs ) )
        FormulaValue lvAgg2 = lvAgg.eval()
        FormulaTest.thNum( "setArr re-eval", lvAgg2.num, 60.0d )
        FormulaTest.th( "setArr missing false", !lvAgg.setArr( "nope", lvXs ) )

        # 空数组：sum=0 / count=0 / avg 报除零
        Array<Float64> lvEmp = Array<Float64>( 0 )
        Formula lvAggE = Formula.compile( "sum(xs) + count(xs) * 10" )
        lvAggE.bindArr( "xs", lvEmp )
        FormulaValue lvAggEV = lvAggE.eval()
        FormulaTest.thKind( "empty eval ok", lvAggEV.errKind, 0 )
        FormulaTest.thNum( "empty sum+count", lvAggEV.num, 0.0d )
        Formula lvAvgE = Formula.compile( "avg(xs)" )
        lvAvgE.bindArr( "xs", lvEmp )
        FormulaValue lvAvgEV = lvAvgE.eval()
        FormulaTest.thKind( "avg empty div zero", lvAvgEV.errKind, 2 )

        # 未绑定数组变量 → UNBOUND；标量当聚合实参 → K_TYPE(8)
        Formula lvAggU = Formula.compile( "sum(zz)" )
        FormulaValue lvAggUV = lvAggU.eval()
        FormulaTest.thKind( "sum unbound", lvAggUV.errKind, 1 )
        Formula lvAggS = Formula.compile( "sum(1)" )
        FormulaValue lvAggSV = lvAggS.eval()
        FormulaTest.thKind( "sum of const type error", lvAggSV.errKind, 8 )
        Formula lvAggW = Formula.compile( "sum(ww)" )
        lvAggW.bindVar( "ww", 5.0d )
        FormulaValue lvAggWV = lvAggW.eval()
        FormulaTest.thKind( "sum of scalar var type error", lvAggWV.errKind, 8 )

        # 数组变量当标量用 → K_TYPE(8)；同名绑定互斥
        Formula lvArrScalar = Formula.compile( "xs + 1" )
        lvArrScalar.bindArr( "xs", lvXs )
        FormulaValue lvArrSV = lvArrScalar.eval()
        FormulaTest.thKind( "array var as scalar", lvArrSV.errKind, 8 )
        FormulaTest.th( "bindVar clashes array", !lvArrScalar.bindVar( "xs", 1.0d ) )
        Matrix lvMx = Matrix( 2, 2 )
        FormulaTest.th( "bindMat clashes array", !lvArrScalar.bindMat( "xs", lvMx ) )
        FormulaTest.th( "isArr true", lvArrScalar.isArr( "xs" ) )
        FormulaTest.th( "isMat false on array", !lvArrScalar.isMat( "xs" ) )

        # 两个数组变量同一公式
        Formula lvTwo = Formula.compile( "sum(xs) + avg(ys)" )
        lvTwo.bindArr( "xs", lvXs )
        lvTwo.bindArr( "ys", lvYs )
        FormulaValue lvTwoV = lvTwo.eval()
        FormulaTest.thNum( "two arrays", lvTwoV.num, 21.0d )

        # in(x, lo, hi)
        Formula lvIn1 = Formula.compile( "in(2, 1, 3)" )
        FormulaValue lvIn1V = lvIn1.eval()
        FormulaTest.thNum( "in range", lvIn1V.num, 1.0d )
        Formula lvIn2 = Formula.compile( "in(5, 1, 3)" )
        FormulaValue lvIn2V = lvIn2.eval()
        FormulaTest.thNum( "in out of range", lvIn2V.num, 0.0d )

        # 矩阵变量：det / trace / norm / mat
        Matrix lvM2 = Matrix( 2, 2 )
        lvM2.setValue( 0, 0, 1.0f )
        lvM2.setValue( 0, 1, 2.0f )
        lvM2.setValue( 1, 0, 3.0f )
        lvM2.setValue( 1, 1, 4.0f )
        Formula lvDet = Formula.compile( "det(m)" )
        FormulaTest.th( "mat compile valid", lvDet.isValid() )
        lvDet.bindMat( "m", lvM2 )
        FormulaValue lvDetV = lvDet.eval()
        FormulaTest.thKind( "det eval ok", lvDetV.errKind, 0 )
        FormulaTest.thNum( "det value", lvDetV.num, 0 - 2.0d )

        Formula lvTr = Formula.compile( "trace(m)" )
        lvTr.bindMat( "m", lvM2 )
        FormulaValue lvTrV = lvTr.eval()
        FormulaTest.thNum( "trace value", lvTrV.num, 5.0d )

        Formula lvNo = Formula.compile( "norm(m)" )
        lvNo.bindMat( "m", lvM2 )
        FormulaValue lvNoV = lvNo.eval()
        FormulaTest.thNum( "norm value", lvNoV.num, 5.477226d )

        Formula lvMat = Formula.compile( "mat(m, 0, 1) + mat(m, 1, 0)" )
        lvMat.bindMat( "m", lvM2 )
        FormulaValue lvMatV = lvMat.eval()
        FormulaTest.thNum( "mat elements", lvMatV.num, 5.0d )

        Formula lvMatI = Formula.compile( "mat(m, i, j)" )
        lvMatI.bindMat( "m", lvM2 )
        lvMatI.bindVar( "i", 1.0d )
        lvMatI.bindVar( "j", 1.0d )
        FormulaValue lvMatIV = lvMatI.eval()
        FormulaTest.thNum( "mat var index", lvMatIV.num, 4.0d )

        # mat 下标越界 → K_TYPE(8)；矩阵变量当标量 → K_TYPE(8)；非方阵 det → 0
        Formula lvMatO = Formula.compile( "mat(m, 0, 5)" )
        lvMatO.bindMat( "m", lvM2 )
        FormulaValue lvMatOV = lvMatO.eval()
        FormulaTest.thKind( "mat col out of range", lvMatOV.errKind, 8 )
        Formula lvMatS = Formula.compile( "m + 1" )
        lvMatS.bindMat( "m", lvM2 )
        FormulaValue lvMatSV = lvMatS.eval()
        FormulaTest.thKind( "matrix var as scalar", lvMatSV.errKind, 8 )
        Matrix lvM23 = Matrix( 2, 3 )
        Formula lvDet2 = Formula.compile( "det(m)" )
        lvDet2.bindMat( "m", lvM23 )
        FormulaValue lvDet2V = lvDet2.eval()
        FormulaTest.thNum( "det non-square zero", lvDet2V.num, 0.0d )

        # setMat 覆盖
        Matrix lvM9 = Matrix( 2, 2 )
        lvM9.setValue( 0, 0, 9.0f )
        lvM9.setValue( 1, 1, 9.0f )
        Formula lvDet3 = Formula.compile( "det(m)" )
        lvDet3.bindMat( "m", lvM2 )
        FormulaTest.th( "setMat", lvDet3.setMat( "m", lvM9 ) )
        FormulaValue lvDet3V = lvDet3.eval()
        FormulaTest.thNum( "setMat re-eval", lvDet3V.num, 81.0d )
        FormulaTest.th( "setMat missing false", !lvDet3.setMat( "nope", lvM9 ) )

        # ── 多项式化简 / 恒等式判定（§9.2.1 diffZero）────
        Formula lvId1 = Formula.diffZero( "(a + b) * (a - b)", "a * a - b * b" )
        FormulaTest.th( "diffZero square-diff can simplify", lvId1.canSimplify() )
        FormulaTest.th( "diffZero square-diff identity", lvId1.isIdentity() )

        Formula lvId2 = Formula.diffZero( "(a + b) ^ 2", "a * a + 2 * a * b + b * b" )
        FormulaTest.th( "diffZero binomial square identity", lvId2.isIdentity() )

        Formula lvId3 = Formula.diffZero( "a * (b + c)", "a * b + a * c" )
        FormulaTest.th( "diffZero distribute identity", lvId3.isIdentity() )

        Formula lvId4 = Formula.diffZero( "a + b", "b + a" )
        FormulaTest.th( "diffZero commutative identity", lvId4.isIdentity() )

        Formula lvId5 = Formula.diffZero( "x ^ 3 - 1", "(x - 1) * (x * x + x + 1)" )
        FormulaTest.th( "diffZero cubic factor identity", lvId5.isIdentity() )

        Formula lvId6 = Formula.diffZero( "2 * 3", "6" )
        FormulaTest.th( "diffZero constant identity", lvId6.isIdentity() )

        Formula lvId7 = Formula.diffZero( "a + b", "a - b" )
        FormulaTest.th( "diffZero not identity", !lvId7.isIdentity() )
        FormulaTest.th( "diffZero rest has terms", lvId7.restTermCount() > 0 )
        FormulaTest.th( "diffZero rest text non empty", lvId7.rest() != "" )
        FormulaTest.th( "diffZero identity rest is zero", lvId1.rest() == "0" )
        Console.println( "diffZero rest sample: " + lvId7.rest() )

        Formula lvId8 = Formula.diffZero( "sin(a)", "a" )
        FormulaTest.th( "diffZero func not polynomial", !lvId8.canSimplify() )
        FormulaTest.th( "diffZero func not identity", !lvId8.isIdentity() )

        Formula lvId9 = Formula.diffZero( "a / b", "1" )
        FormulaTest.th( "diffZero division not polynomial", !lvId9.canSimplify() )

        Formula lvId10 = Formula.diffZero( "a ^ 0.5", "1" )
        FormulaTest.th( "diffZero frac power not polynomial", !lvId10.canSimplify() )

        Formula lvId11 = Formula.diffZero( "a ^ -1", "1" )
        FormulaTest.th( "diffZero neg power not polynomial", !lvId11.canSimplify() )

        Formula lvId12 = Formula.diffZero( "a > b", "1" )
        FormulaTest.th( "diffZero compare not polynomial", !lvId12.canSimplify() )

        Formula lvId13 = Formula.diffZero( "1 +", "1" )
        FormulaTest.th( "diffZero invalid lhs not simplify", !lvId13.canSimplify() )
        FormulaTest.thKind( "diffZero invalid lhs kind", lvId13.errorKind(), 5 )

        Formula lvId14 = Formula.diffZero( "a", "1 +" )
        FormulaTest.th( "diffZero invalid rhs not simplify", !lvId14.canSimplify() )
        FormulaTest.thKind( "diffZero invalid rhs kind", lvId14.errorKind(), 5 )

        Console.println( "Formula pass=" + FormulaTest.pass.toString() + " fail=" + FormulaTest.fail.toString() )
    }
}
