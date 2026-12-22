# Validate —— 数据验证 L1（运行时验证 DSL，Math 库纯 SL，基于 Formula）
#
# 设计依据：csimple_lang/md/SLang-数据验证与矩阵公式设计.md v0.2 §3.2 / §9.2.3（M2）
#
# 语义要点：
#   - 规则 = 公式：Validate.rule(text) 一次编译、多次 check
#   - 批量收集：Batch 一次收集全部错误（Zod 风格，不遇错即停）
#   - 变量缺失不默认 null：未绑定变量 → Formula Unbound 错误入 batch
#   - 规则编译失败：Rule 标记 invalid，check 时入 batch（不抛）
#   - 错误不抛；需要硬失败用 Validate.assertTrue(cond, msg)（走现有 throw / label{}catch{}）
#   - 反例模型：失败时记录绑定值快照 "k=v, ..."（Z3 model 的 SLang 形态）
#
# 位置绑定：按规则公式编译期变量出现顺序绑定实参（check1/check2/check3/checkValues），
#           需要显式名字时用 checkNamed(rule, FormulaContext)。
#
# 约定：方法名避开 SL 保留名（get/set/as/data/bind/check），局部变量统一 lv 前缀。

# Validate 侧错误类别（errKind）；1..7 与 Formula 错误类别同值
public class ValidateCode
{
    public static const Int32 OK = 0
    public static const Int32 RULE_INVALID = 1001
    public static const Int32 RULE_FAILED = 1002
    public static const Int32 CONTRACT_FAILED = 1003
    public static const Int32 FORMULA_NOT_BOOL = 1004
}

enum ValidateErrorCode extends Error
{
    AssertFailed = 1
    ContractFailed = 2
}

public class ValidateRule
{
    public Formula formula = null
    public string ruleText = ""
    public string message = ""
    public Int32 code = 0

    public void _init_()
    {
        this.formula = null
        this.ruleText = ""
        this.message = ""
        this.code = 0
    }

    public bool isValid()
    {
        if this.formula == null
        {
            ret false
        }
        ret this.formula.isValid()
    }

    public Int32 compileErrKind()
    {
        if this.formula == null
        {
            ret ValidateCode.RULE_INVALID
        }
        ret this.formula.errorKind()
    }

    public Int32 compileErrPos()
    {
        if this.formula == null
        {
            ret 0
        }
        ret this.formula.errorPos()
    }

    public string compileErrMsg()
    {
        if this.formula == null
        {
            ret "rule not compiled"
        }
        ret this.formula.errorMsg()
    }

    # 链式设置（建议先赋局部变量再链式，避免 Front 解析坑）
    public ValidateRule withMessage( string pMsg )
    {
        this.message = pMsg
        ret this
    }

    public ValidateRule withCode( Int32 pCode )
    {
        this.code = pCode
        ret this
    }

    public Int32 varCount()
    {
        if this.formula == null
        {
            ret 0
        }
        ret this.formula.varCount()
    }

    public string varName( Int32 pI )
    {
        ret this.formula.varName( pI )
    }
}

public class ValidateError
{
    public Int32 code = 0
    public string message = ""
    public string rule = ""
    public string model = ""
    public Int32 errKind = 0

    public void _init_()
    {
        this.code = 0
        this.message = ""
        this.rule = ""
        this.model = ""
        this.errKind = 0
    }

    override string toString()
    {
        string lvS = "[" + this.code.toString() + "/" + this.errKind.toString() + "] " + this.message
        lvS = lvS + " rule={" + this.rule + "} model={" + this.model + "}"
        ret lvS
    }
}

public class ValidateBatch
{
    public List<ValidateError> errors = null

    public void _init_()
    {
        this.errors = List<ValidateError>()
    }

    public bool ok()
    {
        ret this.errors.length == 0
    }

    public Int32 errorCount()
    {
        ret this.errors.length
    }

    public ValidateError errorAt( Int32 pI )
    {
        ret this.errors._getItem_( pI )
    }

    public void clear()
    {
        this.errors.clear()
    }

    # 追加一条错误
    public void pushError( Int32 pCode, Int32 pKind, string pMsg, string pRule, string pModel )
    {
        ValidateError lvE = ValidateError()
        lvE.code = pCode
        lvE.errKind = pKind
        lvE.message = pMsg
        lvE.rule = pRule
        lvE.model = pModel
        this.errors.add( lvE )
    }

    # 拼反例模型串："k=v, k2=v2"
    public string modelOf( ValidateRule pR, FormulaContext pCtx )
    {
        string lvS = ""
        Int32 lvN = pCtx.count()
        Int32 lvI = 0
        while lvI < lvN
        {
            string lvName = pCtx.names._getItem_( lvI )
            Float64 lvV = pCtx.valueAt( lvI )
            if lvI > 0
            {
                lvS = lvS + ", "
            }
            lvS = lvS + lvName + "=" + lvV.toString()
            lvI = lvI + 1
        }
        ret lvS
    }

    # 核心：按规则 + 上下文求值并收集结果
    public void checkWithContext( ValidateRule pR, FormulaContext pCtx )
    {
        if !pR.isValid()
        {
            string lvMsg = "rule invalid: " + pR.compileErrMsg()
            this.pushError( pR.code, ValidateCode.RULE_INVALID, lvMsg, pR.ruleText, "" )
            ret
        }
        Formula lvF = pR.formula
        FormulaValue lvV = lvF.evalWith( pCtx )
        Int32 lvKind = lvV.errKind
        if lvKind != 0
        {
            string lvMsg2 = pR.message
            if lvMsg2 == ""
            {
                lvMsg2 = "rule evaluation error"
            }
            lvMsg2 = lvMsg2 + " (" + lvV.errMsg + ")"
            string lvModel = this.modelOf( pR, pCtx )
            this.pushError( pR.code, lvKind, lvMsg2, pR.ruleText, lvModel )
            ret
        }
        if lvV.num == 0.0d
        {
            string lvMsg3 = pR.message
            if lvMsg3 == ""
            {
                lvMsg3 = "rule failed"
            }
            string lvModel2 = this.modelOf( pR, pCtx )
            this.pushError( pR.code, ValidateCode.RULE_FAILED, lvMsg3, pR.ruleText, lvModel2 )
        }
    }

    # 位置绑定：按规则变量序绑定 1 个实参
    public void check1( ValidateRule pR, Float64 pA )
    {
        FormulaContext lvC = this.contextOf( pR )
        Int32 lvN = pR.varCount()
        if lvN >= 1
        {
            string lvN0 = pR.varName( 0 )
            lvC.bindValue( lvN0, pA )
        }
        this.checkWithContext( pR, lvC )
    }

    public void check2( ValidateRule pR, Float64 pA, Float64 pB )
    {
        FormulaContext lvC = this.contextOf( pR )
        Int32 lvN = pR.varCount()
        if lvN >= 1
        {
            string lvN0 = pR.varName( 0 )
            lvC.bindValue( lvN0, pA )
        }
        if lvN >= 2
        {
            string lvN1 = pR.varName( 1 )
            lvC.bindValue( lvN1, pB )
        }
        this.checkWithContext( pR, lvC )
    }

    public void check3( ValidateRule pR, Float64 pA, Float64 pB, Float64 pC )
    {
        FormulaContext lvC = this.contextOf( pR )
        Int32 lvN = pR.varCount()
        if lvN >= 1
        {
            string lvN0 = pR.varName( 0 )
            lvC.bindValue( lvN0, pA )
        }
        if lvN >= 2
        {
            string lvN1 = pR.varName( 1 )
            lvC.bindValue( lvN1, pB )
        }
        if lvN >= 3
        {
            string lvN2 = pR.varName( 2 )
            lvC.bindValue( lvN2, pC )
        }
        this.checkWithContext( pR, lvC )
    }

    # 按变量序绑定任意个实参
    public void checkValues( ValidateRule pR, List<Float64> pVals )
    {
        FormulaContext lvC = this.contextOf( pR )
        Int32 lvN = pR.varCount()
        Int32 lvM = pVals.length
        Int32 lvI = 0
        while lvI < lvN
        {
            if lvI < lvM
            {
                string lvName = pR.varName( lvI )
                Float64 lvV = pVals._getItem_( lvI )
                lvC.bindValue( lvName, lvV )
            }
            lvI = lvI + 1
        }
        this.checkWithContext( pR, lvC )
    }

    # 显式命名绑定
    public void checkNamed( ValidateRule pR, FormulaContext pCtx )
    {
        this.checkWithContext( pR, pCtx )
    }

    # 规则无效时返回空上下文（checkWithContext 负责记录 invalid 错误）
    public FormulaContext contextOf( ValidateRule pR )
    {
        ret FormulaContext()
    }

    # 契约失败反例报告（形态 A 包装器显式传参）
    public void failContract( string pRule, List<string> pNames, List<Float64> pVals )
    {
        string lvModel = ""
        Int32 lvN = pNames.length
        Int32 lvM = pVals.length
        Int32 lvI = 0
        while lvI < lvN
        {
            if lvI < lvM
            {
                if lvI > 0
                {
                    lvModel = lvModel + ", "
                }
                string lvName = pNames._getItem_( lvI )
                Float64 lvV = pVals._getItem_( lvI )
                lvModel = lvModel + lvName + "=" + lvV.toString()
            }
            lvI = lvI + 1
        }
        this.pushError( 0, ValidateCode.CONTRACT_FAILED, "contract violated", pRule, lvModel )
    }
}

public class Validate
{
    # 当前批量（begin() 时设置；failContract / assertTrue 写入此批）
    public static ValidateBatch current = null

    public static ValidateRule rule( string pText )
    {
        ValidateRule lvR = ValidateRule()
        lvR.ruleText = pText
        lvR.formula = Formula.compile( pText )
        ret lvR
    }

    public static ValidateRule ruleWith( string pText, string pMsg, Int32 pCode )
    {
        ValidateRule lvR = Validate.rule( pText )
        lvR.message = pMsg
        lvR.code = pCode
        ret lvR
    }

    public static ValidateBatch begin()
    {
        ValidateBatch lvB = ValidateBatch()
        Validate.current = lvB
        ret lvB
    }

    public static void failContract( string pRule, List<string> pNames, List<Float64> pVals )
    {
        if Validate.current == null
        {
            ValidateBatch lvB = ValidateBatch()
            Validate.current = lvB
        }
        ValidateBatch lvC = Validate.current
        lvC.failContract( pRule, pNames, pVals )
    }

    # 硬断言：失败抛 ValidateErrorCode.AssertFailed（开发期使用）
    public static void assertTrue( bool pCond, string pMsg ) throws
    {
        if pCond
        {
            ret
        }
        if Validate.current != null
        {
            ValidateBatch lvC = Validate.current
            lvC.pushError( 0, ValidateCode.CONTRACT_FAILED, pMsg, "", "" )
        }
        throw ValidateErrorCode.AssertFailed
    }
}
