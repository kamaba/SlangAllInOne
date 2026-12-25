# Formula —— 字符串公式引擎（Math 库纯 SL 实现，零 C 改动 / 零前端改动）
#
# 设计依据：csimple_lang/md/SLang-数据验证与矩阵公式设计.md v0.2 §5（M1）
#
# 四阶段：
#   1) 词法 + Pratt/递归下降解析（中缀 → 节点树）
#   2) 编译期常量折叠 + 变量槽分配（求值期零字符串查找）
#   3) 变量绑定（bind / setVar / evalWith(Context)）
#   4) 求值（递归遍历节点树；错误走错误值协议，不抛）
#
# 约定：
#   - 求值域统一 Float64；布尔以 1.0 / 0.0 表示（比较、&& || !、三元条件）
#   - 错误不抛：eval() 返回 FormulaValue（errKind != 0 即失败）；evalStrict() 才抛
#   - 不做进程级编译缓存注册表（无 teardown，r7/r8 教训）：Formula 对象自持编译结果
#   - 方法名避开 SL 保留名 get/set/as/data；局部变量统一 lv 前缀，避免与字段同名

# 错误类别（与 Validate 的 ERR_* 对齐）；throw 要求 enum extends Error
enum FormulaError extends Error
{
    OK = 0
    Unbound = 1
    DivZero = 2
    NaN = 3
    NotBool = 4
    Syntax = 5
    UnknownFunc = 6
    Arity = 7
}

# 求值结果：数值 + 错误位
public class FormulaValue
{
    public Float64 num = 0.0d
    public Int32 errKind = 0
    public string errMsg = ""

    public void _init_()
    {
        this.num = 0.0d
        this.errKind = 0
        this.errMsg = ""
    }

    public bool isOk()
    {
        ret this.errKind == 0
    }

    # 布尔判定：非 0 为真；错误值一律 false
    public bool toBool()
    {
        if this.errKind != 0
        {
            ret false
        }
        if this.num != 0.0d
        {
            ret true
        }
        ret false
    }

    public Int32 toInt()
    {
        ret Mathd.truncate( this.num )
    }

    override string toString()
    {
        if this.errKind != 0
        {
            ret "FormulaValue(err=" + this.errKind.toString() + " " + this.errMsg + ")"
        }
        ret this.num.toString()
    }
}

# 命名上下文：一套参数喂多个公式（报表列场景）
public class FormulaContext
{
    public List<string> names = null
    public List<Float64> values = null

    public void _init_()
    {
        this.names = List<string>()
        this.values = List<Float64>()
    }

    public void bindValue( string pName, Float64 pV )
    {
        Int32 lvI = this.indexOfName( pName )
        if lvI >= 0
        {
            this.values._setItem_( lvI, pV )
        }
        else
        {
            this.names.add( pName )
            this.values.add( pV )
        }
    }

    public Int32 indexOfName( string pName )
    {
        Int32 lvI = 0
        Int32 lvN = this.names.length
        while lvI < lvN
        {
            string lvS = this.names._getItem_( lvI )
            if lvS == pName
            {
                ret lvI
            }
            lvI = lvI + 1
        }
        ret -1
    }

    public Float64 valueAt( Int32 pI )
    {
        ret this.values._getItem_( pI )
    }

    public Int32 count()
    {
        ret this.names.length
    }

    public void clear()
    {
        this.names.clear()
        this.values.clear()
    }
}

public class Formula
{
    # ── 节点类型常量 ─────────────────────────────────────
    public static const Int32 K_CONST = 0
    public static const Int32 K_VAR = 1
    public static const Int32 K_NEG = 2
    public static const Int32 K_NOT = 3
    public static const Int32 K_ADD = 4
    public static const Int32 K_SUB = 5
    public static const Int32 K_MUL = 6
    public static const Int32 K_DIV = 7
    public static const Int32 K_MOD = 8
    public static const Int32 K_POW = 9
    public static const Int32 K_LT = 10
    public static const Int32 K_LE = 11
    public static const Int32 K_GT = 12
    public static const Int32 K_GE = 13
    public static const Int32 K_EQ = 14
    public static const Int32 K_NE = 15
    public static const Int32 K_AND = 16
    public static const Int32 K_OR = 17
    public static const Int32 K_TERNARY = 18
    public static const Int32 K_FUNC = 19

    # ── 错误类别常量（与 FormulaError 枚举同值）──────────
    public static const Int32 K_UNBOUND = 1
    public static const Int32 K_DIVZERO = 2
    public static const Int32 K_NAN = 3
    public static const Int32 K_NOTBOOL = 4
    public static const Int32 K_SYNTAX = 5
    public static const Int32 K_UNKNOWN_FUNC = 6
    public static const Int32 K_ARITY = 7
    public static const Int32 K_TYPE = 8

    # ── 编译结果 ─────────────────────────────────────────
    public string srcText = ""
    public bool compiled = false
    public Int32 errPos = 0
    public Int32 errKind = 0
    public string errMsg = ""

    # ── 节点表（并行 List，id = 下标）────────────────────
    public List<Int32> nKind = null
    public List<Int32> nLeft = null
    public List<Int32> nRight = null
    public List<Float64> nConst = null
    public List<Int32> nSlot = null
    public List<Int32> nFunc = null
    public List<Int32> nArgStart = null
    public List<Int32> nArgCount = null
    public List<Int32> argPool = null
    public Int32 nCount = 0
    public Int32 nRoot = -1
    # 编译期常量折叠次数（诊断用；折叠复用左常量节点，右节点成为不可达孤儿）
    public Int32 foldCount = 0

    # ── 变量表 ───────────────────────────────────────────
    public List<string> vNames = null
    public List<Float64> vValues = null
    public List<Int32> vBound = null

    # ── 解析游标 ─────────────────────────────────────────
    public Int32 curPos = 0
    public Int32 srcLen = 0
    public bool hasError = false

    # ── 求值期状态 ───────────────────────────────────────
    public Int32 evErr = 0
    public string evMsg = ""
    public FormulaContext curCtx = null

    # ── 二期：数组 / 矩阵变量绑定（按变量名索引）─────────
    # 变量槽仍是标量语义（K_VAR 节点不变）；数组/矩阵绑定挂在名字 → 对象的
    # Map 上，聚合（sum/avg/count）与矩阵函数（det/trace/norm/mat）在求值期
    # 按实参变量名查表。标量绑定与数组/矩阵绑定同名互斥（bindVar/bindArr/bindMat
    # 互相做类型冲突检查，冲突返回 false 不静默覆盖）。
    public Map<string, Array<Float64>> vArrMap = null
    public Map<string, Matrix> vMatMap = null

    # ── 恒等式判定结果（§9.2.1 diffZero 专用）────────────
    # diffMode = true 表示本实例由 Formula.diffZero 生成：只用于 isIdentity / rest，
    # 不要拿去 eval()（无节点表）。
    public bool diffMode = false
    public bool polyOk = false
    public bool identity = false
    public string lhsText = ""
    public string rhsText = ""
    public string restText = ""
    public Int32 restTerms = 0

    public void _init_()
    {
        this.srcText = ""
        this.compiled = false
        this.errPos = 0
        this.errKind = 0
        this.errMsg = ""
        this.nKind = List<Int32>()
        this.nLeft = List<Int32>()
        this.nRight = List<Int32>()
        this.nConst = List<Float64>()
        this.nSlot = List<Int32>()
        this.nFunc = List<Int32>()
        this.nArgStart = List<Int32>()
        this.nArgCount = List<Int32>()
        this.argPool = List<Int32>()
        this.nCount = 0
        this.nRoot = -1
        this.foldCount = 0
        this.vNames = List<string>()
        this.vValues = List<Float64>()
        this.vBound = List<Int32>()
        this.curPos = 0
        this.srcLen = 0
        this.hasError = false
        this.evErr = 0
        this.evMsg = ""
        this.curCtx = null
        this.vArrMap = Map<string, Array<Float64>>()
        this.vMatMap = Map<string, Matrix>()
        this.diffMode = false
        this.polyOk = false
        this.identity = false
        this.lhsText = ""
        this.rhsText = ""
        this.restText = ""
        this.restTerms = 0
    }

    # ── 入口 ─────────────────────────────────────────────
    public static Formula compile( string pText )
    {
        Formula lvF = Formula()
        lvF.srcText = pText
        lvF.srcLen = SystemStringLength( pText )
        lvF.curPos = 0
        lvF.hasError = false
        Int32 lvRoot = lvF.parseExpr()
        if !lvF.hasError
        {
            lvF.skipWs()
            if lvF.curPos < lvF.srcLen
            {
                lvF.fail( Formula.K_SYNTAX, lvF.curPos, "unexpected trailing input" )
            }
        }
        if lvF.hasError
        {
            lvF.compiled = false
            lvF.nRoot = -1
        }
        else
        {
            lvF.compiled = true
            lvF.nRoot = lvRoot
        }
        ret lvF
    }

    public bool isValid()
    {
        ret this.compiled
    }

    public Int32 errorKind()
    {
        ret this.errKind
    }

    public Int32 errorPos()
    {
        ret this.errPos
    }

    public string errorMsg()
    {
        ret this.errMsg
    }

    public Int32 nodeCount()
    {
        ret this.nCount
    }

    public Int32 varCount()
    {
        ret this.vNames.length
    }

    public string varName( Int32 pI )
    {
        ret this.vNames._getItem_( pI )
    }

    public string formulaText()
    {
        ret this.srcText
    }

    # ── 绑定 ─────────────────────────────────────────────
    public Int32 findVar( string pName )
    {
        Int32 lvI = 0
        Int32 lvN = this.vNames.length
        while lvI < lvN
        {
            string lvS = this.vNames._getItem_( lvI )
            if lvS == pName
            {
                ret lvI
            }
            lvI = lvI + 1
        }
        ret -1
    }

    public Int32 findOrAddVar( string pName )
    {
        Int32 lvI = this.findVar( pName )
        if lvI >= 0
        {
            ret lvI
        }
        this.vNames.add( pName )
        this.vValues.add( 0.0d )
        this.vBound.add( 0 )
        Int32 lvN = this.vNames.length
        ret lvN - 1
    }

    # 新增或覆盖绑定（与数组/矩阵绑定同名冲突时返回 false，不静默覆盖）
    public bool bindVar( string pName, Float64 pV )
    {
        if this.isArr( pName )
        {
            ret false
        }
        if this.isMat( pName )
        {
            ret false
        }
        Int32 lvI = this.findOrAddVar( pName )
        this.vValues._setItem_( lvI, pV )
        this.vBound._setItem_( lvI, 1 )
        ret true
    }

    # 仅覆盖已存在变量；不存在返回 false
    public bool setVar( string pName, Float64 pV )
    {
        Int32 lvI = this.findVar( pName )
        if lvI < 0
        {
            ret false
        }
        this.vValues._setItem_( lvI, pV )
        this.vBound._setItem_( lvI, 1 )
        ret true
    }

    public bool isBound( string pName )
    {
        Int32 lvI = this.findVar( pName )
        if lvI < 0
        {
            ret false
        }
        Int32 lvB = this.vBound._getItem_( lvI )
        ret lvB != 0
    }

    # ── 二期：数组 / 矩阵变量绑定 ────────────────────────
    # 公式串里照常写变量名：sum(xs) / avg(xs) / count(xs) 吃数组变量，
    # det(m) / trace(m) / norm(m) / mat(m, i, j) 吃矩阵变量。
    # 绑定发生在 compile 之后（与 bindVar 同口径）。
    public bool bindArr( string pName, Array<Float64> pArr )
    {
        if this.isMat( pName )
        {
            ret false
        }
        Int32 lvI = this.findOrAddVar( pName )
        this.vBound._setItem_( lvI, 1 )
        this.vArrMap._setItem_( pName, pArr )
        ret true
    }

    # 仅覆盖已存在的数组变量；不存在或不是数组变量返回 false
    public bool setArr( string pName, Array<Float64> pArr )
    {
        if !this.isArr( pName )
        {
            ret false
        }
        this.vArrMap._setItem_( pName, pArr )
        ret true
    }

    public bool bindMat( string pName, Matrix pM )
    {
        if this.isArr( pName )
        {
            ret false
        }
        Int32 lvI = this.findOrAddVar( pName )
        this.vBound._setItem_( lvI, 1 )
        this.vMatMap._setItem_( pName, pM )
        ret true
    }

    # 仅覆盖已存在的矩阵变量；不存在或不是矩阵变量返回 false
    public bool setMat( string pName, Matrix pM )
    {
        if !this.isMat( pName )
        {
            ret false
        }
        this.vMatMap._setItem_( pName, pM )
        ret true
    }

    public bool isArr( string pName )
    {
        if this.vArrMap == null
        {
            ret false
        }
        ret this.vArrMap.containsKey( pName )
    }

    public bool isMat( string pName )
    {
        if this.vMatMap == null
        {
            ret false
        }
        ret this.vMatMap.containsKey( pName )
    }

    # ── 词法辅助 ─────────────────────────────────────────
    public void skipWs()
    {
        Int32 lvGo = 1
        while lvGo == 1
        {
            if this.curPos >= this.srcLen
            {
                lvGo = 0
            }
            else
            {
                Int32 lvC = SystemStringCharCodeAt( this.srcText, this.curPos )
                if lvC == 32
                {
                    this.curPos = this.curPos + 1
                }
                else
                {
                    if lvC == 9
                    {
                        this.curPos = this.curPos + 1
                    }
                    else
                    {
                        if lvC == 10
                        {
                            this.curPos = this.curPos + 1
                        }
                        else
                        {
                            if lvC == 13
                            {
                                this.curPos = this.curPos + 1
                            }
                            else
                            {
                                lvGo = 0
                            }
                        }
                    }
                }
            }
        }
    }

    # 跳过空白后的当前字符码；结束返回 -1
    public Int32 peek()
    {
        this.skipWs()
        if this.curPos >= this.srcLen
        {
            ret -1
        }
        ret SystemStringCharCodeAt( this.srcText, this.curPos )
    }

    # 位置 curPos+1 的字符码（不跳过空白）；越界返回 -1
    public Int32 peekNext()
    {
        Int32 lvP = this.curPos + 1
        if lvP >= this.srcLen
        {
            ret -1
        }
        ret SystemStringCharCodeAt( this.srcText, lvP )
    }

    public void fail( Int32 pKind, Int32 pPos, string pMsg )
    {
        if !this.hasError
        {
            this.hasError = true
            this.errKind = pKind
            this.errPos = pPos
            this.errMsg = pMsg
        }
    }

    public bool identStart( Int32 pC )
    {
        if pC == 95
        {
            ret true
        }
        if pC >= 97
        {
            if pC <= 122
            {
                ret true
            }
        }
        if pC >= 65
        {
            if pC <= 90
            {
                ret true
            }
        }
        ret false
    }

    public bool identPart( Int32 pC )
    {
        if this.identStart( pC )
        {
            ret true
        }
        if pC >= 48
        {
            if pC <= 57
            {
                ret true
            }
        }
        ret false
    }

    public bool isDigit( Int32 pC )
    {
        if pC >= 48
        {
            if pC <= 57
            {
                ret true
            }
        }
        ret false
    }

    public string readIdent()
    {
        Int32 lvStart = this.curPos
        Int32 lvGo = 1
        while lvGo == 1
        {
            if this.curPos >= this.srcLen
            {
                lvGo = 0
            }
            else
            {
                Int32 lvC = SystemStringCharCodeAt( this.srcText, this.curPos )
                if this.identPart( lvC )
                {
                    this.curPos = this.curPos + 1
                }
                else
                {
                    lvGo = 0
                }
            }
        }
        ret SystemStringRange( this.srcText, lvStart, this.curPos )
    }

    # 数字字面量：整数 + 可选小数（手写解析，不依赖 convert 语义）
    public Float64 readNumber()
    {
        Float64 lvV = 0.0d
        Int32 lvGo = 1
        while lvGo == 1
        {
            if this.curPos >= this.srcLen
            {
                lvGo = 0
            }
            else
            {
                Int32 lvC = SystemStringCharCodeAt( this.srcText, this.curPos )
                if this.isDigit( lvC )
                {
                    Int32 lvD = lvC - 48
                    lvV = lvV * 10.0d + lvD.toFloat64()
                    this.curPos = this.curPos + 1
                }
                else
                {
                    lvGo = 0
                }
            }
        }
        # 小数部分：先按整数累加，再除以 10^位数（避免 0.1 累加误差）
        if this.curPos < this.srcLen
        {
            Int32 lvDot = SystemStringCharCodeAt( this.srcText, this.curPos )
            if lvDot == 46
            {
                this.curPos = this.curPos + 1
                Int32 lvFrac = 0
                Int32 lvDigits = 0
                Int32 lvG2 = 1
                while lvG2 == 1
                {
                    if this.curPos >= this.srcLen
                    {
                        lvG2 = 0
                    }
                    else
                    {
                        Int32 lvC2 = SystemStringCharCodeAt( this.srcText, this.curPos )
                        if this.isDigit( lvC2 )
                        {
                            Int32 lvD2 = lvC2 - 48
                            lvFrac = lvFrac * 10 + lvD2
                            lvDigits = lvDigits + 1
                            this.curPos = this.curPos + 1
                        }
                        else
                        {
                            lvG2 = 0
                        }
                    }
                }
                if lvDigits > 0
                {
                    Float64 lvP = Mathd.pow( 10.0d, lvDigits.toFloat64() )
                    lvV = lvV + lvFrac.toFloat64() / lvP
                }
            }
        }
        ret lvV
    }

    # ── 节点构造 ─────────────────────────────────────────
    public Int32 newNode( Int32 pK )
    {
        this.nKind.add( pK )
        this.nLeft.add( -1 )
        this.nRight.add( -1 )
        this.nConst.add( 0.0d )
        this.nSlot.add( -1 )
        this.nFunc.add( 0 )
        this.nArgStart.add( -1 )
        this.nArgCount.add( 0 )
        Int32 lvId = this.nCount
        this.nCount = this.nCount + 1
        ret lvId
    }

    # 编译期常量折叠（文档 §9.2 / M1「编译/优化」项）：
    # 两侧均为常量节点且结果有限（非 NaN / Inf）时，复用左常量节点直接写入折叠值，
    # 右节点成为不可达孤儿（不影响求值可达性）；除零 / 模零 / 溢出 / NaN 一律不折叠，
    # 保留运行期错误协议（§5.5）。
    public Int32 newBinary( Int32 pK, Int32 pL, Int32 pR )
    {
        Int32 lvKL = this.nKind._getItem_( pL )
        Int32 lvKR = this.nKind._getItem_( pR )
        if lvKL == Formula.K_CONST
        {
            if lvKR == Formula.K_CONST
            {
                Float64 lvA = this.nConst._getItem_( pL )
                Float64 lvB = this.nConst._getItem_( pR )
                Float64 lvR = this.foldBinary( pK, lvA, lvB )
                # 有限性：有限数 x-x == 0；NaN / Inf 的 x-x 为 NaN ≠ 0
                Float64 lvZ = lvR - lvR
                if lvZ == 0.0d
                {
                    this.nConst._setItem_( pL, lvR )
                    this.foldCount = this.foldCount + 1
                    ret pL
                }
            }
        }
        Int32 lvN = this.newNode( pK )
        this.nLeft._setItem_( lvN, pL )
        this.nRight._setItem_( lvN, pR )
        ret lvN
    }

    # 折叠求值（语义与 evalNode 逐项一致）；不可折叠时返回 NaN
    public Float64 foldBinary( Int32 pK, Float64 pA, Float64 pB )
    {
        Float64 lvNan = Mathd.sqrt( -1.0d )
        if pK == Formula.K_ADD
        {
            ret pA + pB
        }
        if pK == Formula.K_SUB
        {
            ret pA - pB
        }
        if pK == Formula.K_MUL
        {
            ret pA * pB
        }
        if pK == Formula.K_DIV
        {
            if pB == 0.0d
            {
                ret lvNan
            }
            ret pA / pB
        }
        if pK == Formula.K_MOD
        {
            if pB == 0.0d
            {
                ret lvNan
            }
            Float64 lvQ = pA / pB
            Float64 lvT = Mathd.truncate( lvQ )
            ret pA - pB * lvT.toFloat64()
        }
        if pK == Formula.K_POW
        {
            ret Mathd.pow( pA, pB )
        }
        if pK == Formula.K_AND
        {
            if pA == 0.0d
            {
                ret 0.0d
            }
            if pB == 0.0d
            {
                ret 0.0d
            }
            ret 1.0d
        }
        if pK == Formula.K_OR
        {
            if pA != 0.0d
            {
                ret 1.0d
            }
            if pB != 0.0d
            {
                ret 1.0d
            }
            ret 0.0d
        }
        if pK == Formula.K_LT
        {
            if pA < pB
            {
                ret 1.0d
            }
            ret 0.0d
        }
        if pK == Formula.K_LE
        {
            if pA <= pB
            {
                ret 1.0d
            }
            ret 0.0d
        }
        if pK == Formula.K_GT
        {
            if pA > pB
            {
                ret 1.0d
            }
            ret 0.0d
        }
        if pK == Formula.K_GE
        {
            if pA >= pB
            {
                ret 1.0d
            }
            ret 0.0d
        }
        if pK == Formula.K_EQ
        {
            if pA == pB
            {
                ret 1.0d
            }
            ret 0.0d
        }
        if pK == Formula.K_NE
        {
            if pA != pB
            {
                ret 1.0d
            }
            ret 0.0d
        }
        ret lvNan
    }

    public Int32 newUnary( Int32 pK, Int32 pL )
    {
        Int32 lvN = this.newNode( pK )
        this.nLeft._setItem_( lvN, pL )
        ret lvN
    }

    public Int32 newConst( Float64 pV )
    {
        Int32 lvN = this.newNode( Formula.K_CONST )
        this.nConst._setItem_( lvN, pV )
        ret lvN
    }

    # ── 解析（递归下降 + 优先级分层）────────────────────
    public Int32 parseExpr()
    {
        Int32 lvC = this.parseOr()
        if this.hasError
        {
            ret -1
        }
        Int32 lvK = this.peek()
        if lvK == 63
        {
            this.curPos = this.curPos + 1
            Int32 lvT = this.parseExpr()
            if this.hasError
            {
                ret -1
            }
            Int32 lvE = this.peek()
            if lvE != 58
            {
                this.fail( Formula.K_SYNTAX, this.curPos, "expected ':' in ternary" )
                ret -1
            }
            this.curPos = this.curPos + 1
            Int32 lvF = this.parseExpr()
            if this.hasError
            {
                ret -1
            }
            Int32 lvN = this.newNode( Formula.K_TERNARY )
            this.nLeft._setItem_( lvN, lvC )
            this.nRight._setItem_( lvN, lvT )
            Int32 lvStart = this.argPool.length
            this.argPool.add( lvF )
            this.nArgStart._setItem_( lvN, lvStart )
            this.nArgCount._setItem_( lvN, 1 )
            ret lvN
        }
        ret lvC
    }

    public Int32 parseOr()
    {
        Int32 lvL = this.parseAnd()
        if this.hasError
        {
            ret -1
        }
        Int32 lvGo = 1
        while lvGo == 1
        {
            Int32 lvC = this.peek()
            if lvC == 124
            {
                Int32 lvC2 = this.peekNext()
                if lvC2 == 124
                {
                    this.curPos = this.curPos + 2
                    Int32 lvR = this.parseAnd()
                    if this.hasError
                    {
                        ret -1
                    }
                    lvL = this.newBinary( Formula.K_OR, lvL, lvR )
                }
                else
                {
                    lvGo = 0
                }
            }
            else
            {
                lvGo = 0
            }
        }
        ret lvL
    }

    public Int32 parseAnd()
    {
        Int32 lvL = this.parseEquality()
        if this.hasError
        {
            ret -1
        }
        Int32 lvGo = 1
        while lvGo == 1
        {
            Int32 lvC = this.peek()
            if lvC == 38
            {
                Int32 lvC2 = this.peekNext()
                if lvC2 == 38
                {
                    this.curPos = this.curPos + 2
                    Int32 lvR = this.parseEquality()
                    if this.hasError
                    {
                        ret -1
                    }
                    lvL = this.newBinary( Formula.K_AND, lvL, lvR )
                }
                else
                {
                    lvGo = 0
                }
            }
            else
            {
                lvGo = 0
            }
        }
        ret lvL
    }

    public Int32 parseEquality()
    {
        Int32 lvL = this.parseComparison()
        if this.hasError
        {
            ret -1
        }
        Int32 lvGo = 1
        while lvGo == 1
        {
            Int32 lvC = this.peek()
            Int32 lvC2 = this.peekNext()
            if lvC == 61
            {
                if lvC2 == 61
                {
                    this.curPos = this.curPos + 2
                    Int32 lvR = this.parseComparison()
                    if this.hasError
                    {
                        ret -1
                    }
                    lvL = this.newBinary( Formula.K_EQ, lvL, lvR )
                }
                else
                {
                    this.fail( Formula.K_SYNTAX, this.curPos, "expected '==' (single '=' is not assignment)" )
                    ret -1
                }
            }
            else
            {
                if lvC == 33
                {
                    if lvC2 == 61
                    {
                        this.curPos = this.curPos + 2
                        Int32 lvR2 = this.parseComparison()
                        if this.hasError
                        {
                            ret -1
                        }
                        lvL = this.newBinary( Formula.K_NE, lvL, lvR2 )
                    }
                    else
                    {
                        lvGo = 0
                    }
                }
                else
                {
                    lvGo = 0
                }
            }
        }
        ret lvL
    }

    public Int32 parseComparison()
    {
        Int32 lvL = this.parseAdditive()
        if this.hasError
        {
            ret -1
        }
        Int32 lvGo = 1
        while lvGo == 1
        {
            Int32 lvC = this.peek()
            Int32 lvC2 = this.peekNext()
            if lvC == 60
            {
                if lvC2 == 61
                {
                    this.curPos = this.curPos + 2
                    Int32 lvR = this.parseAdditive()
                    if this.hasError
                    {
                        ret -1
                    }
                    lvL = this.newBinary( Formula.K_LE, lvL, lvR )
                }
                else
                {
                    this.curPos = this.curPos + 1
                    Int32 lvR2 = this.parseAdditive()
                    if this.hasError
                    {
                        ret -1
                    }
                    lvL = this.newBinary( Formula.K_LT, lvL, lvR2 )
                }
            }
            else
            {
                if lvC == 62
                {
                    if lvC2 == 61
                    {
                        this.curPos = this.curPos + 2
                        Int32 lvR3 = this.parseAdditive()
                        if this.hasError
                        {
                            ret -1
                        }
                        lvL = this.newBinary( Formula.K_GE, lvL, lvR3 )
                    }
                    else
                    {
                        this.curPos = this.curPos + 1
                        Int32 lvR4 = this.parseAdditive()
                        if this.hasError
                        {
                            ret -1
                        }
                        lvL = this.newBinary( Formula.K_GT, lvL, lvR4 )
                    }
                }
                else
                {
                    lvGo = 0
                }
            }
        }
        ret lvL
    }

    public Int32 parseAdditive()
    {
        Int32 lvL = this.parseMultiplicative()
        if this.hasError
        {
            ret -1
        }
        Int32 lvGo = 1
        while lvGo == 1
        {
            Int32 lvC = this.peek()
            if lvC == 43
            {
                this.curPos = this.curPos + 1
                Int32 lvR = this.parseMultiplicative()
                if this.hasError
                {
                    ret -1
                }
                lvL = this.newBinary( Formula.K_ADD, lvL, lvR )
            }
            else
            {
                if lvC == 45
                {
                    this.curPos = this.curPos + 1
                    Int32 lvR2 = this.parseMultiplicative()
                    if this.hasError
                    {
                        ret -1
                    }
                    lvL = this.newBinary( Formula.K_SUB, lvL, lvR2 )
                }
                else
                {
                    lvGo = 0
                }
            }
        }
        ret lvL
    }

    public Int32 parseMultiplicative()
    {
        Int32 lvL = this.parseUnary()
        if this.hasError
        {
            ret -1
        }
        Int32 lvGo = 1
        while lvGo == 1
        {
            Int32 lvC = this.peek()
            if lvC == 42
            {
                this.curPos = this.curPos + 1
                Int32 lvR = this.parseUnary()
                if this.hasError
                {
                    ret -1
                }
                lvL = this.newBinary( Formula.K_MUL, lvL, lvR )
            }
            else
            {
                if lvC == 47
                {
                    this.curPos = this.curPos + 1
                    Int32 lvR2 = this.parseUnary()
                    if this.hasError
                    {
                        ret -1
                    }
                    lvL = this.newBinary( Formula.K_DIV, lvL, lvR2 )
                }
                else
                {
                    if lvC == 37
                    {
                        this.curPos = this.curPos + 1
                        Int32 lvR3 = this.parseUnary()
                        if this.hasError
                        {
                            ret -1
                        }
                        lvL = this.newBinary( Formula.K_MOD, lvL, lvR3 )
                    }
                    else
                    {
                        lvGo = 0
                    }
                }
            }
        }
        ret lvL
    }

    public Int32 parseUnary()
    {
        Int32 lvC = this.peek()
        if lvC == 45
        {
            this.curPos = this.curPos + 1
            Int32 lvA = this.parseUnary()
            if this.hasError
            {
                ret -1
            }
            ret this.newUnary( Formula.K_NEG, lvA )
        }
        if lvC == 33
        {
            this.curPos = this.curPos + 1
            Int32 lvB = this.parseUnary()
            if this.hasError
            {
                ret -1
            }
            ret this.newUnary( Formula.K_NOT, lvB )
        }
        ret this.parsePower()
    }

    # 幂：右结合（a ^ b ^ c = a ^ (b ^ c)）
    public Int32 parsePower()
    {
        Int32 lvL = this.parsePrimary()
        if this.hasError
        {
            ret -1
        }
        Int32 lvC = this.peek()
        if lvC == 94
        {
            this.curPos = this.curPos + 1
            Int32 lvR = this.parseUnary()
            if this.hasError
            {
                ret -1
            }
            ret this.newBinary( Formula.K_POW, lvL, lvR )
        }
        ret lvL
    }

    public Int32 parsePrimary()
    {
        Int32 lvC = this.peek()
        if lvC == -1
        {
            this.fail( Formula.K_SYNTAX, this.curPos, "unexpected end of formula" )
            ret -1
        }
        if this.isDigit( lvC )
        {
            Float64 lvV = this.readNumber()
            ret this.newConst( lvV )
        }
        if this.identStart( lvC )
        {
            Int32 lvStart = this.curPos
            string lvName = this.readIdent()
            Int32 lvK = this.peek()
            if lvK == 40
            {
                ret this.parseCall( lvName, lvStart )
            }
            Int32 lvS = this.findOrAddVar( lvName )
            Int32 lvN = this.newNode( Formula.K_VAR )
            this.nSlot._setItem_( lvN, lvS )
            ret lvN
        }
        if lvC == 40
        {
            this.curPos = this.curPos + 1
            Int32 lvE = this.parseExpr()
            if this.hasError
            {
                ret -1
            }
            Int32 lvK2 = this.peek()
            if lvK2 != 41
            {
                this.fail( Formula.K_SYNTAX, this.curPos, "expected ')'" )
                ret -1
            }
            this.curPos = this.curPos + 1
            ret lvE
        }
        this.fail( Formula.K_SYNTAX, this.curPos, "unexpected character" )
        ret -1
    }

    public Int32 parseCall( string pName, Int32 pStart )
    {
        Int32 lvF = this.funcIdOf( pName )
        if lvF == 0
        {
            this.fail( Formula.K_UNKNOWN_FUNC, pStart, "unknown function: " + pName )
            ret -1
        }
        this.curPos = this.curPos + 1
        Int32 lvN = this.newNode( Formula.K_FUNC )
        this.nFunc._setItem_( lvN, lvF )
        Int32 lvStart = this.argPool.length
        this.nArgStart._setItem_( lvN, lvStart )
        Int32 lvCnt = 0
        Int32 lvK = this.peek()
        if lvK == 41
        {
            this.curPos = this.curPos + 1
        }
        else
        {
            Int32 lvGo = 1
            while lvGo == 1
            {
                Int32 lvA = this.parseExpr()
                if this.hasError
                {
                    ret -1
                }
                this.argPool.add( lvA )
                lvCnt = lvCnt + 1
                Int32 lvC = this.peek()
                if lvC == 44
                {
                    this.curPos = this.curPos + 1
                }
                else
                {
                    if lvC == 41
                    {
                        this.curPos = this.curPos + 1
                        lvGo = 0
                    }
                    else
                    {
                        this.fail( Formula.K_SYNTAX, this.curPos, "expected ',' or ')'" )
                        ret -1
                    }
                }
            }
        }
        this.nArgCount._setItem_( lvN, lvCnt )
        ret lvN
    }

    # ── 内建函数表（编译期识别；返回 0 = 未知）────────────
    public Int32 funcIdOf( string pName )
    {
        if pName == "abs" { ret 1 }
        if pName == "sign" { ret 2 }
        if pName == "sqrt" { ret 3 }
        if pName == "exp" { ret 4 }
        if pName == "ln" { ret 5 }
        if pName == "log" { ret 5 }
        if pName == "log10" { ret 6 }
        if pName == "pow" { ret 7 }
        if pName == "floor" { ret 8 }
        if pName == "ceil" { ret 9 }
        if pName == "round" { ret 10 }
        if pName == "min" { ret 11 }
        if pName == "max" { ret 12 }
        if pName == "clamp" { ret 13 }
        if pName == "sin" { ret 14 }
        if pName == "cos" { ret 15 }
        if pName == "tan" { ret 16 }
        if pName == "asin" { ret 17 }
        if pName == "acos" { ret 18 }
        if pName == "atan" { ret 19 }
        if pName == "atan2" { ret 20 }
        if pName == "deg" { ret 21 }
        if pName == "rad" { ret 22 }
        if pName == "if" { ret 23 }
        if pName == "near" { ret 24 }
        # ── 二期：聚合 / 区间 / 矩阵函数 ─────────────────────
        if pName == "sum" { ret 25 }
        if pName == "avg" { ret 26 }
        if pName == "count" { ret 27 }
        if pName == "in" { ret 28 }
        if pName == "det" { ret 29 }
        if pName == "trace" { ret 30 }
        if pName == "norm" { ret 31 }
        if pName == "mat" { ret 32 }
        ret 0
    }

    public Int32 funcArity( Int32 pF )
    {
        if pF == 7 { ret 2 }
        if pF == 11 { ret 2 }
        if pF == 12 { ret 2 }
        if pF == 20 { ret 2 }
        if pF == 13 { ret 3 }
        if pF == 23 { ret 3 }
        if pF == 24 { ret 3 }
        if pF == 28 { ret 3 }
        if pF == 32 { ret 3 }
        ret 1
    }

    # ── 求值 ─────────────────────────────────────────────
    public Float64 evalVar( Int32 pId )
    {
        Int32 lvS = this.nSlot._getItem_( pId )
        string lvName = this.vNames._getItem_( lvS )
        if this.curCtx != null
        {
            Int32 lvI = this.curCtx.indexOfName( lvName )
            if lvI >= 0
            {
                ret this.curCtx.valueAt( lvI )
            }
        }
        # 数组 / 矩阵变量不能当标量读（须走 sum/avg/count、det/trace/norm/mat）
        if this.isArr( lvName )
        {
            this.evErr = Formula.K_TYPE
            this.evMsg = "array variable used as scalar: " + lvName
            ret 0.0d
        }
        if this.isMat( lvName )
        {
            this.evErr = Formula.K_TYPE
            this.evMsg = "matrix variable used as scalar: " + lvName
            ret 0.0d
        }
        Int32 lvB = this.vBound._getItem_( lvS )
        if lvB == 0
        {
            this.evErr = Formula.K_UNBOUND
            this.evMsg = "unbound variable: " + lvName
            ret 0.0d
        }
        ret this.vValues._getItem_( lvS )
    }

    public Float64 evalNode( Int32 pId )
    {
        if this.evErr != 0
        {
            ret 0.0d
        }
        Int32 lvK = this.nKind._getItem_( pId )
        if lvK == Formula.K_CONST
        {
            ret this.nConst._getItem_( pId )
        }
        if lvK == Formula.K_VAR
        {
            ret this.evalVar( pId )
        }
        if lvK == Formula.K_FUNC
        {
            ret this.evalFunc( pId )
        }
        Int32 lvLId = this.nLeft._getItem_( pId )
        Int32 lvRId = this.nRight._getItem_( pId )
        if lvK == Formula.K_NEG
        {
            Float64 lvA = this.evalNode( lvLId )
            ret 0.0d - lvA
        }
        if lvK == Formula.K_NOT
        {
            Float64 lvB = this.evalNode( lvLId )
            if lvB == 0.0d
            {
                ret 1.0d
            }
            ret 0.0d
        }
        if lvK == Formula.K_AND
        {
            Float64 lvC = this.evalNode( lvLId )
            if lvC == 0.0d
            {
                ret 0.0d
            }
            Float64 lvD = this.evalNode( lvRId )
            if lvD == 0.0d
            {
                ret 0.0d
            }
            ret 1.0d
        }
        if lvK == Formula.K_OR
        {
            Float64 lvE = this.evalNode( lvLId )
            if lvE != 0.0d
            {
                ret 1.0d
            }
            Float64 lvF = this.evalNode( lvRId )
            if lvF != 0.0d
            {
                ret 1.0d
            }
            ret 0.0d
        }
        if lvK == Formula.K_TERNARY
        {
            Float64 lvG = this.evalNode( lvLId )
            if lvG != 0.0d
            {
                ret this.evalNode( lvRId )
            }
            Int32 lvStart = this.nArgStart._getItem_( pId )
            Int32 lvElse = this.argPool._getItem_( lvStart )
            ret this.evalNode( lvElse )
        }
        Float64 lvX = this.evalNode( lvLId )
        if this.evErr != 0
        {
            ret 0.0d
        }
        Float64 lvY = this.evalNode( lvRId )
        if this.evErr != 0
        {
            ret 0.0d
        }
        if lvK == Formula.K_ADD
        {
            ret lvX + lvY
        }
        if lvK == Formula.K_SUB
        {
            ret lvX - lvY
        }
        if lvK == Formula.K_MUL
        {
            ret lvX * lvY
        }
        if lvK == Formula.K_DIV
        {
            if lvY == 0.0d
            {
                this.evErr = Formula.K_DIVZERO
                this.evMsg = "division by zero"
                ret 0.0d
            }
            ret lvX / lvY
        }
        if lvK == Formula.K_MOD
        {
            if lvY == 0.0d
            {
                this.evErr = Formula.K_DIVZERO
                this.evMsg = "modulo by zero"
                ret 0.0d
            }
            Float64 lvQ = lvX / lvY
            Float64 lvT = Mathd.truncate( lvQ )
            ret lvX - lvY * lvT.toFloat64()
        }
        if lvK == Formula.K_POW
        {
            ret Mathd.pow( lvX, lvY )
        }
        if lvK == Formula.K_LT
        {
            if lvX < lvY { ret 1.0d }
            ret 0.0d
        }
        if lvK == Formula.K_LE
        {
            if lvX <= lvY { ret 1.0d }
            ret 0.0d
        }
        if lvK == Formula.K_GT
        {
            if lvX > lvY { ret 1.0d }
            ret 0.0d
        }
        if lvK == Formula.K_GE
        {
            if lvX >= lvY { ret 1.0d }
            ret 0.0d
        }
        if lvK == Formula.K_EQ
        {
            if lvX == lvY { ret 1.0d }
            ret 0.0d
        }
        if lvK == Formula.K_NE
        {
            if lvX != lvY { ret 1.0d }
            ret 0.0d
        }
        this.evErr = Formula.K_SYNTAX
        this.evMsg = "unknown node kind"
        ret 0.0d
    }

    public Float64 evalFunc( Int32 pId )
    {
        Int32 lvF = this.nFunc._getItem_( pId )
        Int32 lvStart = this.nArgStart._getItem_( pId )
        Int32 lvCnt = this.nArgCount._getItem_( pId )
        Int32 lvWant = this.funcArity( lvF )
        if lvCnt != lvWant
        {
            this.evErr = Formula.K_ARITY
            this.evMsg = "arity mismatch"
            ret 0.0d
        }
        # ── 二期：聚合 / 矩阵函数（实参是非标量变量，不走下方标量求值）──
        if lvF == 25 { ret this.evalAgg( lvStart, lvCnt, 0 ) }
        if lvF == 26 { ret this.evalAgg( lvStart, lvCnt, 1 ) }
        if lvF == 27 { ret this.evalAgg( lvStart, lvCnt, 2 ) }
        if lvF == 29 { ret this.evalMatFn( lvStart, lvCnt, 0 ) }
        if lvF == 30 { ret this.evalMatFn( lvStart, lvCnt, 1 ) }
        if lvF == 31 { ret this.evalMatFn( lvStart, lvCnt, 2 ) }
        if lvF == 32 { ret this.evalMatAt( lvStart, lvCnt ) }
        Float64 lvA0 = 0.0d
        Float64 lvA1 = 0.0d
        Float64 lvA2 = 0.0d
        Int32 lvI = 0
        while lvI < lvCnt
        {
            Int32 lvIdx = lvStart + lvI
            Int32 lvArg = this.argPool._getItem_( lvIdx )
            Float64 lvV = this.evalNode( lvArg )
            if this.evErr != 0
            {
                ret 0.0d
            }
            if lvI == 0
            {
                lvA0 = lvV
            }
            if lvI == 1
            {
                lvA1 = lvV
            }
            if lvI == 2
            {
                lvA2 = lvV
            }
            lvI = lvI + 1
        }
        if lvF == 1 { ret Mathd.abs( lvA0 ) }
        if lvF == 2
        {
            Int32 lvSg = Mathd.sign( lvA0 )
            ret lvSg.toFloat64()
        }
        if lvF == 3 { ret Mathd.sqrt( lvA0 ) }
        if lvF == 4 { ret Mathd.exp( lvA0 ) }
        if lvF == 5 { ret Mathd.log( lvA0 ) }
        if lvF == 6 { ret Mathd.log10( lvA0 ) }
        if lvF == 7 { ret Mathd.pow( lvA0, lvA1 ) }
        if lvF == 8 { ret Mathd.floor( lvA0 ) }
        if lvF == 9 { ret Mathd.ceil( lvA0 ) }
        if lvF == 10 { ret Mathd.round( lvA0 ) }
        if lvF == 11 { ret Mathd.min( lvA0, lvA1 ) }
        if lvF == 12 { ret Mathd.max( lvA0, lvA1 ) }
        if lvF == 13 { ret Mathd.clamp( lvA0, lvA1, lvA2 ) }
        if lvF == 14 { ret Mathd.sin( lvA0 ) }
        if lvF == 15 { ret Mathd.cos( lvA0 ) }
        if lvF == 16 { ret Mathd.tan( lvA0 ) }
        if lvF == 17 { ret Mathd.asin( lvA0 ) }
        if lvF == 18 { ret Mathd.acos( lvA0 ) }
        if lvF == 19 { ret Mathd.atan( lvA0 ) }
        if lvF == 20 { ret Mathd.atan2( lvA0, lvA1 ) }
        if lvF == 21 { ret Mathd.degrees( lvA0 ) }
        if lvF == 22 { ret Mathd.radians( lvA0 ) }
        if lvF == 23
        {
            if lvA0 != 0.0d
            {
                ret lvA1
            }
            ret lvA2
        }
        if lvF == 24
        {
            Float64 lvD = lvA0 - lvA1
            Float64 lvAbs = Mathd.abs( lvD )
            if lvAbs <= lvA2
            {
                ret 1.0d
            }
            ret 0.0d
        }
        # in(x, lo, hi)：x 落在闭区间 [lo, hi] 内为真
        if lvF == 28
        {
            if lvA0 >= lvA1 && lvA0 <= lvA2
            {
                ret 1.0d
            }
            ret 0.0d
        }
        this.evErr = Formula.K_SYNTAX
        this.evMsg = "unknown function id"
        ret 0.0d
    }

    # ── 二期：聚合 / 矩阵函数求值辅助 ────────────────────
    # 聚合/矩阵实参必须是变量节点：取变量名；失败置 evErr 返 ""
    public string aggArgName( Int32 pStart )
    {
        Int32 lvArg = this.argPool._getItem_( pStart )
        Int32 lvK = this.nKind._getItem_( lvArg )
        if lvK != Formula.K_VAR
        {
            this.evErr = Formula.K_TYPE
            this.evMsg = "argument must be a variable"
            ret ""
        }
        Int32 lvSlot = this.nSlot._getItem_( lvArg )
        ret this.vNames._getItem_( lvSlot )
    }

    # sum / avg / count（pMode：0=sum 1=avg 2=count）
    public Float64 evalAgg( Int32 pStart, Int32 pCnt, Int32 pMode )
    {
        if pCnt != 1
        {
            this.evErr = Formula.K_ARITY
            this.evMsg = "aggregate takes one array variable"
            ret 0.0d
        }
        string lvName = this.aggArgName( pStart )
        if this.evErr != 0
        {
            ret 0.0d
        }
        if !this.isArr( lvName )
        {
            # 完全未绑定 → UNBOUND；绑定了但不是数组（标量/矩阵）→ TYPE
            if this.isBound( lvName )
            {
                this.evErr = Formula.K_TYPE
                this.evMsg = "variable not bound as array: " + lvName
            }
            else
            {
                this.evErr = Formula.K_UNBOUND
                this.evMsg = "unbound variable: " + lvName
            }
            ret 0.0d
        }
        Array<Float64> lvArr = this.vArrMap._getItem_( lvName )
        Int32 lvN = lvArr.length
        if pMode == 2
        {
            ret lvN.toFloat64()
        }
        Float64 lvAcc = 0.0d
        Int32 lvI = 0
        while lvI < lvN
        {
            lvAcc = lvAcc + lvArr[lvI]
            lvI = lvI + 1
        }
        if pMode == 0
        {
            ret lvAcc
        }
        if lvN == 0
        {
            this.evErr = Formula.K_DIVZERO
            this.evMsg = "avg of empty array"
            ret 0.0d
        }
        ret lvAcc / lvN.toFloat64()
    }

    # det / trace / norm（pMode：0=det 1=trace 2=norm；非方阵 det/trace 按 Matrix 语义返回 0）
    public Float64 evalMatFn( Int32 pStart, Int32 pCnt, Int32 pMode )
    {
        if pCnt != 1
        {
            this.evErr = Formula.K_ARITY
            this.evMsg = "matrix function takes one matrix variable"
            ret 0.0d
        }
        string lvName = this.aggArgName( pStart )
        if this.evErr != 0
        {
            ret 0.0d
        }
        if !this.isMat( lvName )
        {
            if this.isBound( lvName )
            {
                this.evErr = Formula.K_TYPE
                this.evMsg = "variable not bound as matrix: " + lvName
            }
            else
            {
                this.evErr = Formula.K_UNBOUND
                this.evMsg = "unbound variable: " + lvName
            }
            ret 0.0d
        }
        Matrix lvM = this.vMatMap._getItem_( lvName )
        if pMode == 0
        {
            ret lvM.det().toFloat64()
        }
        if pMode == 1
        {
            ret lvM.trace().toFloat64()
        }
        ret lvM.norm().toFloat64()
    }

    # mat(m, i, j)：取矩阵元素（下标越界按 K_TYPE 报错，不穿透 VM 数组越界）
    public Float64 evalMatAt( Int32 pStart, Int32 pCnt )
    {
        if pCnt != 3
        {
            this.evErr = Formula.K_ARITY
            this.evMsg = "mat takes (matrix, row, col)"
            ret 0.0d
        }
        string lvName = this.aggArgName( pStart )
        if this.evErr != 0
        {
            ret 0.0d
        }
        if !this.isMat( lvName )
        {
            if this.isBound( lvName )
            {
                this.evErr = Formula.K_TYPE
                this.evMsg = "variable not bound as matrix: " + lvName
            }
            else
            {
                this.evErr = Formula.K_UNBOUND
                this.evMsg = "unbound variable: " + lvName
            }
            ret 0.0d
        }
        Matrix lvM = this.vMatMap._getItem_( lvName )
        Int32 lvRows = lvM.rows
        Int32 lvCols = lvM.cols
        Int32 lvArgR = this.argPool._getItem_( pStart + 1 )
        Float64 lvRV = this.evalNode( lvArgR )
        if this.evErr != 0
        {
            ret 0.0d
        }
        Int32 lvArgC = this.argPool._getItem_( pStart + 2 )
        Float64 lvCV = this.evalNode( lvArgC )
        if this.evErr != 0
        {
            ret 0.0d
        }
        Int32 lvRow = Mathd.truncate( lvRV )
        Int32 lvCol = Mathd.truncate( lvCV )
        if lvRow < 0 || lvRow >= lvRows
        {
            this.evErr = Formula.K_TYPE
            this.evMsg = "matrix row index out of range"
            ret 0.0d
        }
        if lvCol < 0 || lvCol >= lvCols
        {
            this.evErr = Formula.K_TYPE
            this.evMsg = "matrix col index out of range"
            ret 0.0d
        }
        ret lvM.at( lvRow, lvCol ).toFloat64()
    }

    # 求值：失败返回错误值，不抛
    public FormulaValue eval()
    {
        FormulaValue lvR = FormulaValue()
        if this.diffMode
        {
            lvR.errKind = Formula.K_SYNTAX
            lvR.errMsg = "diffZero result cannot be evaluated"
            lvR.num = 0.0d
            ret lvR
        }
        if !this.compiled
        {
            lvR.errKind = this.errKind
            lvR.errMsg = this.errMsg
            lvR.num = 0.0d
            ret lvR
        }
        this.evErr = 0
        this.evMsg = ""
        Int32 lvRoot = this.nRoot
        Float64 lvV = this.evalNode( lvRoot )
        if this.evErr == 0
        {
            if lvV != lvV
            {
                this.evErr = Formula.K_NAN
                this.evMsg = "result is NaN"
            }
        }
        lvR.num = lvV
        lvR.errKind = this.evErr
        lvR.errMsg = this.evMsg
        ret lvR
    }

    # 用命名上下文求值（不污染实例自身绑定）
    public FormulaValue evalWith( FormulaContext pCtx )
    {
        this.curCtx = pCtx
        FormulaValue lvR = this.eval()
        this.curCtx = null
        ret lvR
    }

    # 严格求值：失败抛 FormulaError 成员
    public Float64 evalStrict() throws
    {
        FormulaValue lvR = this.eval()
        Int32 lvE = lvR.errKind
        if lvE == 0
        {
            ret lvR.num
        }
        if lvE == 1
        {
            throw FormulaError.Unbound
        }
        if lvE == 2
        {
            throw FormulaError.DivZero
        }
        if lvE == 3
        {
            throw FormulaError.NaN
        }
        if lvE == 4
        {
            throw FormulaError.NotBool
        }
        if lvE == 5
        {
            throw FormulaError.Syntax
        }
        if lvE == 6
        {
            throw FormulaError.UnknownFunc
        }
        throw FormulaError.Arity
        ret 0.0d
    }

    # ── 恒等式判定（§9.2.1，SymPy「差值归零」思想的纯 SL 实现）──
    # 化简判定用的系数零阈值（避免用静态浮点常量）
    public static Float64 polyEps()
    {
        ret 0.000000001d
    }

    # lhs - rhs 展开合并后所有系数为 0 → 恒等式成立（编译期判定，不依赖选定输入）
    # 非多项式结构（/ % 函数 比较 逻辑 三元、非常量 / 非整数 / 负指数、项数超限）
    # → canSimplify() == false，isIdentity() == false，退回运行期示例化
    public static Formula diffZero( string pLhs, string pRhs )
    {
        Formula lvF = Formula()
        lvF.diffMode = true
        lvF.lhsText = pLhs
        lvF.rhsText = pRhs
        lvF.srcText = "(" + pLhs + ") - (" + pRhs + ")"
        lvF.compiled = false
        lvF.nRoot = -1

        Formula lvL = Formula.compile( pLhs )
        if !lvL.isValid()
        {
            lvF.hasError = true
            lvF.errKind = lvL.errorKind()
            lvF.errPos = lvL.errorPos()
            lvF.errMsg = "lhs: " + lvL.errorMsg()
            ret lvF
        }
        Formula lvR = Formula.compile( pRhs )
        if !lvR.isValid()
        {
            lvF.hasError = true
            lvF.errKind = lvR.errorKind()
            lvF.errPos = lvR.errorPos()
            lvF.errMsg = "rhs: " + lvR.errorMsg()
            ret lvF
        }

        FormulaPolyNames lvNames = FormulaPolyNames()
        FormulaPoly lvPL = FormulaPoly.fromFormula( lvL, lvNames )
        if !lvPL.ok
        {
            lvF.polyOk = false
            lvF.errMsg = "lhs is not a polynomial"
            ret lvF
        }
        FormulaPoly lvPR = FormulaPoly.fromFormula( lvR, lvNames )
        if !lvPR.ok
        {
            lvF.polyOk = false
            lvF.errMsg = "rhs is not a polynomial"
            ret lvF
        }

        FormulaPoly lvD = FormulaPoly()
        lvD.addPoly( lvPL, 1.0d )
        lvD.addPoly( lvPR, -1.0d )

        Float64 lvEps = Formula.polyEps()
        lvF.polyOk = true
        lvF.identity = lvD.isZeroPoly( lvEps )
        lvF.restText = lvD.toText( lvNames, lvEps )
        lvF.restTerms = lvD.termCount()
        ret lvF
    }

    # 是否为可化简的多项式恒等式判定（false = 含非多项式结构或编译失败）
    public bool canSimplify()
    {
        ret this.polyOk
    }

    # 差值化简后恒为 0 → 恒等式成立
    public bool isIdentity()
    {
        ret this.identity
    }

    # 化简余式（字符串）；恒等式成立时为 "0"
    public string rest()
    {
        ret this.restText
    }

    # 余式项数（含系数为 0 的同类项，诊断用）
    public Int32 restTermCount()
    {
        ret this.restTerms
    }

    override string toString()
    {
        if this.diffMode
        {
            string lvPoly = "0"
            if this.polyOk
            {
                lvPoly = "1"
            }
            string lvId = "0"
            if this.identity
            {
                lvId = "1"
            }
            ret "FormulaIdentity(" + this.srcText + " poly=" + lvPoly
                + " identity=" + lvId + " rest=" + this.restText + ")"
        }
        if !this.compiled
        {
            ret "Formula(invalid @" + this.errPos.toString() + " kind=" + this.errKind.toString() + " " + this.errMsg + ")"
        }
        ret "Formula(" + this.srcText + " nodes=" + this.nCount.toString() + " vars=" + this.vNames.length.toString() + ")"
    }
}
