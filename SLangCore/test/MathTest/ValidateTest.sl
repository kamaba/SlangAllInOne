import Std;
import Math;

# Validate（数据验证 L1）用例（v0.2 M2）：规则编译 / 位置绑定 / 批量收集 / 反例模型 / 硬断言
class ValidateTest
{
    static Int32 pass = 0
    static Int32 fail = 0

    static void th( string pName, bool pOk )
    {
        if pOk
        {
            Console.println( "PASS " + pName )
            ValidateTest.pass = ValidateTest.pass + 1
        }
        else
        {
            Console.println( "FAIL " + pName )
            ValidateTest.fail = ValidateTest.fail + 1
        }
    }

    static void thKind( string pName, Int32 pGot, Int32 pWant )
    {
        ValidateTest.th( pName, pGot == pWant )
    }

    static void fun()
    {
        Console.println( "===== Validate test =====" )
        ValidateTest.pass = 0
        ValidateTest.fail = 0

        # ── 规则编译 ─────────────────────────────────────
        ValidateRule lvR = Validate.rule( "age >= 0 && age <= 150" )
        ValidateTest.th( "rule valid", lvR.isValid() )
        ValidateTest.thKind( "var count 1", lvR.varCount(), 1 )
        string lvVarName = lvR.varName( 0 )
        ValidateTest.th( "var name age", lvVarName == "age" )

        # ── 位置绑定：单变量通过 / 失败 ───────────────────
        ValidateBatch lvB = ValidateBatch()
        lvB.check1( lvR, 25.0d )
        ValidateTest.th( "check1 pass no error", lvB.ok() )
        ValidateTest.thKind( "check1 pass count", lvB.errorCount(), 0 )

        lvB.check1( lvR, 200.0d )
        ValidateTest.thKind( "check1 fail count", lvB.errorCount(), 1 )
        ValidateError lvE = lvB.errorAt( 0 )
        ValidateTest.thKind( "fail err kind", lvE.errKind, 1002 )
        ValidateTest.th( "fail rule text", lvE.rule == "age >= 0 && age <= 150" )
        Console.println( "  model = " + lvE.model )

        # ── ruleWith 自定义 message / code ───────────────
        ValidateRule lvR2 = Validate.ruleWith( "age >= 18", "年龄不足 18", 4001 )
        lvB.clear()
        lvB.check1( lvR2, 12.0d )
        ValidateError lvE2 = lvB.errorAt( 0 )
        ValidateTest.th( "custom message", lvE2.message == "年龄不足 18" )
        ValidateTest.thKind( "custom code", lvE2.code, 4001 )

        # ── 位置绑定：两个变量 ───────────────────────────
        ValidateRule lvR3 = Validate.rule( "w > 0 && h > 0 && w / h >= 0.1" )
        ValidateTest.thKind( "two vars", lvR3.varCount(), 2 )
        lvB.clear()
        lvB.check2( lvR3, 1920.0d, 1080.0d )
        ValidateTest.th( "check2 pass", lvB.ok() )
        lvB.check2( lvR3, -1.0d, 1080.0d )
        ValidateTest.thKind( "check2 fail", lvB.errorCount(), 1 )

        # ── 位置绑定：三个变量 ───────────────────────────
        ValidateRule lvR4 = Validate.rule( "a + b > c" )
        lvB.clear()
        lvB.check3( lvR4, 1.0d, 2.0d, 10.0d )
        ValidateTest.thKind( "check3 fail", lvB.errorCount(), 1 )
        lvB.clear()
        lvB.check3( lvR4, 5.0d, 6.0d, 10.0d )
        ValidateTest.th( "check3 pass", lvB.ok() )

        # ── 规则编译失败 ─────────────────────────────────
        ValidateRule lvBad = Validate.rule( "1 +" )
        ValidateTest.th( "bad rule invalid", !lvBad.isValid() )
        lvB.clear()
        lvB.check1( lvBad, 1.0d )
        ValidateTest.thKind( "bad rule error", lvB.errorCount(), 1 )
        ValidateError lvE3 = lvB.errorAt( 0 )
        ValidateTest.thKind( "bad rule kind", lvE3.errKind, 1001 )

        # ── 变量缺失 → Unbound（不默认 null）─────────────
        ValidateRule lvR5 = Validate.rule( "a > 0 && b > 0" )
        lvB.clear()
        lvB.check1( lvR5, 1.0d )
        ValidateTest.thKind( "unbound error count", lvB.errorCount(), 1 )
        ValidateError lvE4 = lvB.errorAt( 0 )
        ValidateTest.thKind( "unbound err kind", lvE4.errKind, 1 )

        # ── 显式命名绑定 ─────────────────────────────────
        FormulaContext lvC = FormulaContext()
        lvC.bindValue( "w", 100.0d )
        lvC.bindValue( "h", 50.0d )
        lvB.clear()
        lvB.checkNamed( lvR3, lvC )
        ValidateTest.th( "checkNamed pass", lvB.ok() )

        # ── checkValues（任意个实参）─────────────────────
        List<Float64> lvVals = List<Float64>()
        lvVals.add( 2.0d )
        lvVals.add( 3.0d )
        lvVals.add( 10.0d )
        lvB.clear()
        lvB.checkValues( lvR4, lvVals )
        ValidateTest.thKind( "checkValues fail", lvB.errorCount(), 1 )

        # ── 批量收集：一次收集全部错误（不遇错即停）──────
        ValidateBatch lvB2 = Validate.begin()
        lvB2.check1( lvR, -5.0d )
        lvB2.check1( lvR2, 3.0d )
        lvB2.check2( lvR3, -1.0d, -2.0d )
        ValidateTest.thKind( "batch collects 3", lvB2.errorCount(), 3 )
        ValidateTest.th( "batch not ok", !lvB2.ok() )

        # ── 契约失败反例（形态 A 显式传参）───────────────
        lvB2.clear()
        List<string> lvNames = List<string>()
        lvNames.add( "x" )
        lvNames.add( "y" )
        List<Float64> lvVs = List<Float64>()
        lvVs.add( 1.0d )
        lvVs.add( 2.0d )
        Validate.failContract( "x > y", lvNames, lvVs )
        ValidateTest.thKind( "contract error", lvB2.errorCount(), 1 )
        ValidateError lvE5 = lvB2.errorAt( 0 )
        ValidateTest.thKind( "contract kind", lvE5.errKind, 1003 )
        Console.println( "  contract model = " + lvE5.model )

        # ── 硬断言 assertTrue ────────────────────────────
        label lvL
        {
            Validate.assertTrue( true, "should not throw" )
            ValidateTest.th( "assertTrue pass no throw", true )
            Validate.assertTrue( false, "boom" )
            ValidateTest.th( "assertTrue throws", false )
        }
        catch lvEx
        {
            ValidateTest.th( "assertTrue throws", true )
        }

        Console.println( "Validate pass=" + ValidateTest.pass.toString() + " fail=" + ValidateTest.fail.toString() )
    }
}
