# Contract —— 契约检查层（形态 C：attribute 挂契约，AOP 化）
#
# 设计依据：csimple_lang/md/SLang-数据验证与矩阵公式设计.md §3.4 形态 C / §10.8
#
# 数据通道（P6b+ C2 已落地）：
#   - 规则串经 attribute 构造参数传入（@Require("lo <= hi")），`_init_` 内经
#     Contract.ruleOf() **进程级缓存**取 Formula（同规则串跨使用点不重复解析）
#   - `_enter_` / `_exit_` 内经 Attribute.hostArgNum(name) / hostResultNum() 按名取
#     宿主实参 / 返回值的数值形态，喂 Formula 命名上下文（求值域统一 Float64）
#   - 实参在 enter 钩子已快照为值拷贝，`_exit_` 内同样可读（引用型槽在 exit 期失效）
#   - 返回值仅在宿主**单返回值 + 正常返回**时绑定；void / 多返回值不绑定 `result`
#     （规则引用 result → 记 Unbound 违规）；**异常路径 `_exit_` 直接跳过判定**
#
# 违规语义（两步走，均已落地）：
#   - 违规统一走**单一出口** ContractBase.violate()：先记录进 Contract 静态表
#   - 软语义（默认，Contract.hardAbort == false）：宿主方法**照常执行**
#   - 硬中止（Contract.hardAbort == true）：经 Attribute.hostAbort() 武装 → 宿主方法体
#     **不执行**（requires 违规时 ensures 也不再判定），ContractError 异常传播给宿主调用方，
#     可被 `label { try ... } catch ContractError e { }` 捕获；未捕获按未捕获异常终止运行
#
# 约定：方法名避开 SL 保留名（get/set/as/data/label/half）；
#       局部变量 lv 前缀、参数 p 前缀；循环内不写 ret；条件链 ≤2 运算符。

# 违规记录（诊断用；反例模型形如 "lo=1, hi=0"）
public class ContractViolation
{
    public Int32 kind = 0          # 1 = Require（前置）, 2 = Ensure（后置）
    public string rule = ""
    public string message = ""
    public string model = ""
    public string hostClass = ""
    public string hostMethod = ""

    public void _init_()
    {
        this.kind = 0
        this.rule = ""
        this.message = ""
        this.model = ""
        this.hostClass = ""
        this.hostMethod = ""
    }

    override string toString()
    {
        string lvS = "[Contract]"
        if this.kind == 1
        {
            lvS = lvS + " requires"
        }
        if this.kind == 2
        {
            lvS = lvS + " ensures"
        }
        lvS = lvS + " " + this.hostClass + "." + this.hostMethod
        lvS = lvS + " rule={" + this.rule + "}"
        lvS = lvS + " msg=" + this.message
        if this.model != ""
        {
            lvS = lvS + " model={" + this.model + "}"
        }
        ret lvS
    }
}

# 契约错误类别（硬中止切片启用：违规时抛 ContractError.Require / .Ensure）
public enum ContractError extends Error
{
    Require = 1
    Ensure = 2
}

# 违规登记门面（进程级；SL 静态表随 GC 管理，无 C 侧注册表）
public class Contract
{
    public static List<ContractViolation> _all = null
    public static Int32 _count = 0
    # 硬中止开关：false = 软语义（记录 + 宿主照常执行）；true = 硬中止
    # （宿主方法体不执行，ContractError 传播给宿主调用方）
    public static bool hardAbort = false

    # 规则编译缓存（进程级；key = 规则串原文）
    # 同一规则串跨 attribute 使用点复用同一 Formula 实例：求值只读节点表 +
    # 写实例级临时错误字段，命名上下文由调用方传入（evalWith 不写实例绑定），
    # 因此复用安全；契约检查无 SL 回调，求值不会重入同一实例。
    public static List<string> _ruleKeys = null
    public static List<Formula> _ruleVals = null
    public static Int32 _compileCount = 0
    public static Int32 _cacheHits = 0

    # 取（或编译并缓存）规则公式
    public static Formula ruleOf( string pRule )
    {
        if Contract._ruleKeys == null
        {
            Contract._ruleKeys = List<string>()
            Contract._ruleVals = List<Formula>()
        }
        Int32 lvN = Contract._ruleKeys.length
        Int32 lvI = 0
        while lvI < lvN
        {
            string lvK = Contract._ruleKeys._getItem_( lvI )
            if lvK == pRule
            {
                Contract._cacheHits = Contract._cacheHits + 1
                Formula lvHit = Contract._ruleVals._getItem_( lvI )
                ret lvHit
            }
            lvI = lvI + 1
        }
        Formula lvNew = Formula.compile( pRule )
        Contract._ruleKeys.add( pRule )
        Contract._ruleVals.add( lvNew )
        Contract._compileCount = Contract._compileCount + 1
        ret lvNew
    }

    public static Int32 cacheSize()
    {
        if Contract._ruleKeys == null
        {
            ret 0
        }
        ret Contract._ruleKeys.length
    }

    # 实际编译次数 / 缓存命中次数（诊断用）
    public static Int32 compileCount()
    {
        ret Contract._compileCount
    }

    public static Int32 cacheHits()
    {
        ret Contract._cacheHits
    }

    public static void clearCache()
    {
        if Contract._ruleKeys != null
        {
            Contract._ruleKeys.clear()
            Contract._ruleVals.clear()
        }
        Contract._compileCount = 0
        Contract._cacheHits = 0
    }

    public static List<ContractViolation> all()
    {
        if Contract._all == null
        {
            Contract._all = List<ContractViolation>()
        }
        ret Contract._all
    }

    # 记录一条违规（violate() 的落点）
    public static void record( ContractViolation pV )
    {
        List<ContractViolation> lvAll = Contract.all()
        lvAll.add( pV )
        Contract._count = Contract._count + 1
    }

    public static Int32 violationCount()
    {
        ret Contract._count
    }

    public static ContractViolation violationAt( Int32 pI )
    {
        List<ContractViolation> lvAll = Contract.all()
        ret lvAll._getItem_( pI )
    }

    public static void clear()
    {
        List<ContractViolation> lvAll = Contract.all()
        lvAll.clear()
        Contract._count = 0
    }

    # 汇总串（测试 / 日志用）
    public static string summary()
    {
        string lvS = "contract violations=" + Contract._count.toString()
        List<ContractViolation> lvAll = Contract.all()
        Int32 lvN = lvAll.length
        Int32 lvI = 0
        while lvI < lvN
        {
            ContractViolation lvV = lvAll._getItem_( lvI )
            lvS = lvS + "\n  " + lvV.toString()
            lvI = lvI + 1
        }
        ret lvS
    }
}

# 契约 attribute 基类：规则装载 + 宿主绑定 + 求值判定 + 违规单一出口
public class ContractBase extends Attribute
{
    public Formula formula = null
    public string ruleText = ""
    public Int32 kind = 0

    _init_()
    {
        this._attributeStage = EAttributeStage.Runtime
        this._attributeTargets = EAttributeTarget.Method
        this.formula = null
        this.ruleText = ""
        this.kind = 0
    }

    # 规则装载：经进程级缓存取 Formula（同规则串跨使用点复用，不重复解析）
    public void loadRule( string pRule, Int32 pKind )
    {
        this.ruleText = pRule
        this.kind = pKind
        this.formula = Contract.ruleOf( pRule )
    }

    public bool isRuleValid()
    {
        if this.formula == null
        {
            ret false
        }
        ret this.formula.isValid()
    }

    # 按公式变量名绑定宿主实参（+ ensures 的 result）；取不到的变量不绑定 →
    # 求值期 Formula Unbound 错误（记为违规，不静默当 0）
    public FormulaContext bindHost( bool pWithResult )
    {
        FormulaContext lvCtx = FormulaContext()
        Int32 lvN = 0
        if this.formula != null
        {
            lvN = this.formula.varCount()
        }
        Int32 lvI = 0
        while lvI < lvN
        {
            string lvName = this.formula.varName( lvI )
            object lvRaw = null
            bool lvIsResult = false
            if pWithResult
            {
                if lvName == "result"
                {
                    lvIsResult = true
                }
            }
            if lvIsResult
            {
                lvRaw = this.hostResultNum()
            }
            else
            {
                lvRaw = this.hostArgNum( lvName )
            }
            if lvRaw != null
            {
                double lvVal = lvRaw as double
                lvCtx.bindValue( lvName, lvVal )
            }
            lvI = lvI + 1
        }
        ret lvCtx
    }

    # 反例模型串："k=v, k2=v2"（绑定值快照）
    public string modelOf( FormulaContext pCtx )
    {
        string lvS = ""
        if pCtx == null
        {
            ret lvS
        }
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

    # 核心：绑定 → 求值 → 违规走单一出口
    public void checkHost( bool pWithResult )
    {
        if !this.isRuleValid()
        {
            this.violate( "rule invalid", "" )
            ret
        }
        FormulaContext lvCtx = this.bindHost( pWithResult )
        FormulaValue lvV = this.formula.evalWith( lvCtx )
        Int32 lvErr = lvV.errKind
        if lvErr != 0
        {
            string lvMsg = "evaluation error: " + lvV.errMsg
            this.violate( lvMsg, this.modelOf( lvCtx ) )
            ret
        }
        Float64 lvNum = lvV.num
        if lvNum == 0.0d
        {
            this.violate( "rule failed", this.modelOf( lvCtx ) )
        }
    }

    # 违规单一出口
    #   软语义（默认）：仅记录，宿主照常执行
    #   硬中止（Contract.hardAbort = true）：武装 SystemAttributeContractAbort →
    #     宿主方法体不执行，ContractError 异常传播给宿主调用方（可被 try/catch 捕获）
    public void violate( string pMsg, string pModel )
    {
        ContractViolation lvV = ContractViolation()
        lvV.kind = this.kind
        lvV.rule = this.ruleText
        lvV.message = pMsg
        lvV.model = pModel
        lvV.hostClass = this._ownerClassName
        lvV.hostMethod = this._ownerMemberName
        Contract.record( lvV )
        if Contract.hardAbort
        {
            if this.kind == 1
            {
                this.hostAbort( ContractError.Require )
            }
            else
            {
                this.hostAbort( ContractError.Ensure )
            }
        }
    }
}

# 前置契约：@Require("lo <= hi") —— 方法帧进入时（`_enter_`）判定
public class Require extends ContractBase
{
    _init_( string pRule )
    {
        this._attributeStage = EAttributeStage.Runtime
        this._attributeTargets = EAttributeTarget.Method
        this.loadRule( pRule, 1 )
    }

    public override Attribute _enter_()
    {
        this.checkHost( false )
        ret this
    }
}

# 后置契约：@Ensure("result >= lo && result <= hi") —— 方法帧退出时（`_exit_`）判定
# 异常路径不判定（宿主没有正常返回值可读：经 Attribute.hostThrew() 识别后直接跳过，
# **不记违规**）；void 方法 / 多返回值方法不绑定 `result` → 规则引用 result 时记 Unbound 违规
public class Ensure extends ContractBase
{
    _init_( string pRule )
    {
        this._attributeStage = EAttributeStage.Runtime
        this._attributeTargets = EAttributeTarget.Method
        this.loadRule( pRule, 2 )
    }

    public override void _exit_()
    {
        if this.hostThrew()
        {
            ret
        }
        this.checkHost( true )
    }
}
