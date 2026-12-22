# FormulaPoly —— 多项式化简（SymPy expand 最小子集，Math 库纯 SL）
#
# 设计依据：csimple_lang/md/SLang-数据验证与矩阵公式设计.md v0.2 §9.2.1（M1 补齐项）
#
# 用途：恒等式判定 —— Formula.diffZero(lhs, rhs) 把两边相减后做
#       常量折叠 → 分配律展开 → 同类项合并；系数全为 0 即恒等式成立。
#
# 表示（并行 List，项 id = 下标）：
#   tCoef  : List<Float64>  单项式系数
#   tStart : List<Int32>    该项变量签名在 pVar / pPow 中的起始下标
#   tCount : List<Int32>    该项变量个数（0 = 常数项）
#   pVar   : List<Int32>    变量 id（FormulaPolyNames 共享名表下标）
#   pPow   : List<Int32>    对应幂次（>= 1）
#   签名内变量按 id 升序且不重复（规范化，保证同类项可比、可合并）
#
# 可化简子集：常量 / 变量 / 一元负 / + - * / ^（指数为 0..POW_LIMIT 的整数常量）
# 不可化简（ok = false）：/ % 函数调用 比较 逻辑 三元 ! ，指数非常量 / 非整数 / 负 / 超限
#   —— 不乐观化简，退回运行期示例化（吸收 SymPy「假设不检查」的教训）
#
# 约定：方法名避开 SL 保留名（get/set/as/data/bind/check）；局部变量统一 lv 前缀，
#       参数统一 p 前缀；下标表达式先入局部变量；条件链不超 2 个运算符；
#       循环内不写 ret（用 lvGo 标志收敛），规避 label/循环内 ret 的解析风险。

# 共享变量名表：lhs / rhs 两侧的变量必须映射到同一套 id，否则同类项无法合并
public class FormulaPolyNames
{
    public List<string> names = null

    public void _init_()
    {
        this.names = List<string>()
    }

    public Int32 slotOf( string pName )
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
        this.names.add( pName )
        Int32 lvM = this.names.length
        ret lvM - 1
    }

    public string nameOf( Int32 pSlot )
    {
        ret this.names._getItem_( pSlot )
    }

    public Int32 count()
    {
        ret this.names.length
    }
}

public class FormulaPoly
{
    # 节点类别（与 Formula 的 K_* 同值；此处自带一份，避免跨类静态常量依赖）
    public static const Int32 KIND_CONST = 0
    public static const Int32 KIND_VAR = 1
    public static const Int32 KIND_NEG = 2
    public static const Int32 KIND_ADD = 4
    public static const Int32 KIND_SUB = 5
    public static const Int32 KIND_MUL = 6
    public static const Int32 KIND_POW = 9

    # 指数上限与项数上限（防展开爆炸；超限即视为不可化简）
    public static const Int32 POW_LIMIT = 64
    public static const Int32 TERM_LIMIT = 4096

    # ── 多项式存储 ───────────────────────────────────────
    public List<Float64> tCoef = null
    public List<Int32> tStart = null
    public List<Int32> tCount = null
    public List<Int32> pVar = null
    public List<Int32> pPow = null

    # 全程可化简标记：遇到非多项式结构 / 超限即置 false
    public bool ok = true

    public void _init_()
    {
        this.tCoef = List<Float64>()
        this.tStart = List<Int32>()
        this.tCount = List<Int32>()
        this.pVar = List<Int32>()
        this.pPow = List<Int32>()
        this.ok = true
    }

    public Int32 termCount()
    {
        ret this.tCoef.length
    }

    public void adoptEmpty()
    {
        this.tCoef = List<Float64>()
        this.tStart = List<Int32>()
        this.tCount = List<Int32>()
        this.pVar = List<Int32>()
        this.pPow = List<Int32>()
    }

    public void adoptFrom( FormulaPoly pO )
    {
        this.tCoef = pO.tCoef
        this.tStart = pO.tStart
        this.tCount = pO.tCount
        this.pVar = pO.pVar
        this.pPow = pO.pPow
    }

    # ── 签名比较与合并 ───────────────────────────────────
    # this 的第 pI 项 与 pSrc 的 pool 区间 [pStart, +pCount) 变量签名是否相同
    public bool sameSigWith( Int32 pI, FormulaPoly pSrc, Int32 pStart, Int32 pCount )
    {
        Int32 lvC1 = this.tCount._getItem_( pI )
        if lvC1 != pCount
        {
            ret false
        }
        Int32 lvS1 = this.tStart._getItem_( pI )
        Int32 lvK = 0
        while lvK < pCount
        {
            Int32 lvA = lvS1 + lvK
            Int32 lvB = pStart + lvK
            Int32 lvVA = this.pVar._getItem_( lvA )
            Int32 lvVB = pSrc.pVar._getItem_( lvB )
            if lvVA != lvVB
            {
                ret false
            }
            Int32 lvPA = this.pPow._getItem_( lvA )
            Int32 lvPB = pSrc.pPow._getItem_( lvB )
            if lvPA != lvPB
            {
                ret false
            }
            lvK = lvK + 1
        }
        ret true
    }

    # 并入一个单项式（签名来自 pSrc 的 pool 区间）：同类项系数相加，否则追加新项
    public void addMonoFrom( FormulaPoly pSrc, Int32 pStart, Int32 pCount, Float64 pCoef )
    {
        Int32 lvI = 0
        Int32 lvN = this.tCoef.length
        Int32 lvHit = -1
        while lvI < lvN
        {
            if lvHit < 0
            {
                if this.sameSigWith( lvI, pSrc, pStart, pCount )
                {
                    lvHit = lvI
                }
            }
            lvI = lvI + 1
        }
        if lvHit >= 0
        {
            Float64 lvOld = this.tCoef._getItem_( lvHit )
            this.tCoef._setItem_( lvHit, lvOld + pCoef )
            ret
        }
        Int32 lvSt = this.pVar.length
        Int32 lvK = 0
        while lvK < pCount
        {
            Int32 lvIdx = pStart + lvK
            Int32 lvV = pSrc.pVar._getItem_( lvIdx )
            Int32 lvP = pSrc.pPow._getItem_( lvIdx )
            this.pVar.add( lvV )
            this.pPow.add( lvP )
            lvK = lvK + 1
        }
        this.tCoef.add( pCoef )
        this.tStart.add( lvSt )
        this.tCount.add( pCount )
    }

    public void addConst( Float64 pCoef )
    {
        this.addMonoFrom( this, 0, 0, pCoef )
    }

    public void addVar( Int32 pSlot, Int32 pPow, Float64 pCoef )
    {
        FormulaPoly lvS = FormulaPoly()
        lvS.pVar.add( pSlot )
        lvS.pPow.add( pPow )
        this.addMonoFrom( lvS, 0, 1, pCoef )
    }

    # 把 pO 的全部项（系数乘 pSign）并入 this（同类项合并）
    public void addPoly( FormulaPoly pO, Float64 pSign )
    {
        Int32 lvJ = 0
        Int32 lvN = pO.tCoef.length
        while lvJ < lvN
        {
            Float64 lvC = pO.tCoef._getItem_( lvJ )
            Int32 lvSt = pO.tStart._getItem_( lvJ )
            Int32 lvCnt = pO.tCount._getItem_( lvJ )
            this.addMonoFrom( pO, lvSt, lvCnt, lvC * pSign )
            lvJ = lvJ + 1
        }
    }

    # 两个单项式签名合并（幂次相加），追加到 this 的 pool；返回新签名长度
    public Int32 mergeInto( FormulaPoly pA, Int32 pSA, Int32 pCA, FormulaPoly pB, Int32 pSB, Int32 pCB )
    {
        Int32 lvI = 0
        Int32 lvJ = 0
        Int32 lvCnt = 0
        while lvI < pCA
        {
            if lvJ < pCB
            {
                Int32 lvIA = pSA + lvI
                Int32 lvJB = pSB + lvJ
                Int32 lvVA = pA.pVar._getItem_( lvIA )
                Int32 lvVB = pB.pVar._getItem_( lvJB )
                if lvVA == lvVB
                {
                    Int32 lvPA = pA.pPow._getItem_( lvIA )
                    Int32 lvPB = pB.pPow._getItem_( lvJB )
                    this.pVar.add( lvVA )
                    this.pPow.add( lvPA + lvPB )
                    lvCnt = lvCnt + 1
                    lvI = lvI + 1
                    lvJ = lvJ + 1
                }
                else
                {
                    if lvVA < lvVB
                    {
                        Int32 lvPA2 = pA.pPow._getItem_( lvIA )
                        this.pVar.add( lvVA )
                        this.pPow.add( lvPA2 )
                        lvCnt = lvCnt + 1
                        lvI = lvI + 1
                    }
                    else
                    {
                        Int32 lvPB2 = pB.pPow._getItem_( lvJB )
                        this.pVar.add( lvVB )
                        this.pPow.add( lvPB2 )
                        lvCnt = lvCnt + 1
                        lvJ = lvJ + 1
                    }
                }
            }
            else
            {
                Int32 lvIA2 = pSA + lvI
                Int32 lvVA2 = pA.pVar._getItem_( lvIA2 )
                Int32 lvPA3 = pA.pPow._getItem_( lvIA2 )
                this.pVar.add( lvVA2 )
                this.pPow.add( lvPA3 )
                lvCnt = lvCnt + 1
                lvI = lvI + 1
            }
        }
        while lvJ < pCB
        {
            Int32 lvJB2 = pSB + lvJ
            Int32 lvVB2 = pB.pVar._getItem_( lvJB2 )
            Int32 lvPB3 = pB.pPow._getItem_( lvJB2 )
            this.pVar.add( lvVB2 )
            this.pPow.add( lvPB3 )
            lvCnt = lvCnt + 1
            lvJ = lvJ + 1
        }
        ret lvCnt
    }

    # 分配律展开：this = this * pO（逐对相乘 + 同类项合并）
    public void mulPoly( FormulaPoly pO )
    {
        FormulaPoly lvScratch = FormulaPoly()
        FormulaPoly lvR = FormulaPoly()
        Int32 lvI = 0
        Int32 lvN1 = this.tCoef.length
        Int32 lvGo = 1
        while lvI < lvN1
        {
            if lvGo == 1
            {
                Float64 lvC1 = this.tCoef._getItem_( lvI )
                Int32 lvS1 = this.tStart._getItem_( lvI )
                Int32 lvK1 = this.tCount._getItem_( lvI )
                Int32 lvJ = 0
                Int32 lvN2 = pO.tCoef.length
                while lvJ < lvN2
                {
                    if lvGo == 1
                    {
                        Float64 lvC2 = pO.tCoef._getItem_( lvJ )
                        Int32 lvS2 = pO.tStart._getItem_( lvJ )
                        Int32 lvK2 = pO.tCount._getItem_( lvJ )
                        Int32 lvSt = lvScratch.pVar.length
                        Int32 lvCnt = lvScratch.mergeInto( this, lvS1, lvK1, pO, lvS2, lvK2 )
                        lvR.addMonoFrom( lvScratch, lvSt, lvCnt, lvC1 * lvC2 )
                        Int32 lvTerms = lvR.tCoef.length
                        if lvTerms > FormulaPoly.TERM_LIMIT
                        {
                            lvGo = 0
                            this.ok = false
                        }
                    }
                    lvJ = lvJ + 1
                }
            }
            lvI = lvI + 1
        }
        if !this.ok
        {
            ret
        }
        this.adoptFrom( lvR )
    }

    # 整数次幂（反复自乘）；pN = 0 时结果为常量 1
    public void powInt( Int32 pN )
    {
        if pN == 0
        {
            this.adoptEmpty()
            this.addConst( 1.0d )
            ret
        }
        FormulaPoly lvAcc = FormulaPoly()
        lvAcc.adoptFrom( this )
        Int32 lvI = 1
        Int32 lvGo = 1
        while lvI < pN
        {
            if lvGo == 1
            {
                lvAcc.mulPoly( this )
                if !lvAcc.ok
                {
                    lvGo = 0
                }
            }
            lvI = lvI + 1
        }
        if !lvAcc.ok
        {
            this.ok = false
            ret
        }
        this.adoptFrom( lvAcc )
    }

    # ── 判定与输出 ───────────────────────────────────────
    # 所有系数绝对值 <= pEps 即视为零多项式（差值恒 0 → 恒等式成立）
    public bool isZeroPoly( Float64 pEps )
    {
        Int32 lvI = 0
        Int32 lvN = this.tCoef.length
        while lvI < lvN
        {
            Float64 lvC = this.tCoef._getItem_( lvI )
            Float64 lvA = Mathd.abs( lvC )
            if lvA > pEps
            {
                ret false
            }
            lvI = lvI + 1
        }
        ret true
    }

    # 化简余式的字符串形式："2*b + -1*c"（系数绝对值 <= pEps 的项不输出）
    public string toText( FormulaPolyNames pNames, Float64 pEps )
    {
        string lvS = ""
        Int32 lvFirst = 1
        Int32 lvI = 0
        Int32 lvN = this.tCoef.length
        while lvI < lvN
        {
            Float64 lvC = this.tCoef._getItem_( lvI )
            Float64 lvA = Mathd.abs( lvC )
            if lvA > pEps
            {
                string lvT = lvC.toString()
                Int32 lvSt = this.tStart._getItem_( lvI )
                Int32 lvCnt = this.tCount._getItem_( lvI )
                Int32 lvK = 0
                while lvK < lvCnt
                {
                    Int32 lvIdx = lvSt + lvK
                    Int32 lvV = this.pVar._getItem_( lvIdx )
                    Int32 lvP = this.pPow._getItem_( lvIdx )
                    string lvName = pNames.nameOf( lvV )
                    lvT = lvT + "*" + lvName
                    if lvP > 1
                    {
                        lvT = lvT + "^" + lvP.toString()
                    }
                    lvK = lvK + 1
                }
                if lvFirst == 1
                {
                    lvS = lvT
                    lvFirst = 0
                }
                else
                {
                    lvS = lvS + " + " + lvT
                }
            }
            lvI = lvI + 1
        }
        if lvFirst == 1
        {
            ret "0"
        }
        ret lvS
    }

    # ── 节点树 → 多项式 ──────────────────────────────────
    public void fromBinary( Formula pF, Int32 pId, Float64 pSign, FormulaPolyNames pNames )
    {
        Int32 lvL = pF.nLeft._getItem_( pId )
        Int32 lvR = pF.nRight._getItem_( pId )
        FormulaPoly lvA = FormulaPoly()
        lvA.fromNode( pF, lvL, pNames )
        FormulaPoly lvB = FormulaPoly()
        lvB.fromNode( pF, lvR, pNames )
        if !lvA.ok
        {
            this.ok = false
            ret
        }
        if !lvB.ok
        {
            this.ok = false
            ret
        }
        this.addPoly( lvA, 1.0d )
        this.addPoly( lvB, pSign )
    }

    # 把 pF 的节点 pId 化简为多项式并累加进 this；遇非多项式结构置 ok = false
    public void fromNode( Formula pF, Int32 pId, FormulaPolyNames pNames )
    {
        if !this.ok
        {
            ret
        }
        if pId < 0
        {
            this.ok = false
            ret
        }
        Int32 lvK = pF.nKind._getItem_( pId )
        if lvK == FormulaPoly.KIND_CONST
        {
            Float64 lvV = pF.nConst._getItem_( pId )
            this.addConst( lvV )
            ret
        }
        if lvK == FormulaPoly.KIND_VAR
        {
            Int32 lvS = pF.nSlot._getItem_( pId )
            string lvName = pF.varName( lvS )
            Int32 lvId = pNames.slotOf( lvName )
            this.addVar( lvId, 1, 1.0d )
            ret
        }
        if lvK == FormulaPoly.KIND_NEG
        {
            Int32 lvL = pF.nLeft._getItem_( pId )
            FormulaPoly lvSub = FormulaPoly()
            lvSub.fromNode( pF, lvL, pNames )
            if !lvSub.ok
            {
                this.ok = false
                ret
            }
            this.addPoly( lvSub, -1.0d )
            ret
        }
        if lvK == FormulaPoly.KIND_ADD
        {
            this.fromBinary( pF, pId, 1.0d, pNames )
            ret
        }
        if lvK == FormulaPoly.KIND_SUB
        {
            this.fromBinary( pF, pId, -1.0d, pNames )
            ret
        }
        if lvK == FormulaPoly.KIND_MUL
        {
            Int32 lvL2 = pF.nLeft._getItem_( pId )
            Int32 lvR2 = pF.nRight._getItem_( pId )
            FormulaPoly lvA = FormulaPoly()
            lvA.fromNode( pF, lvL2, pNames )
            FormulaPoly lvB = FormulaPoly()
            lvB.fromNode( pF, lvR2, pNames )
            if !lvA.ok
            {
                this.ok = false
                ret
            }
            if !lvB.ok
            {
                this.ok = false
                ret
            }
            lvA.mulPoly( lvB )
            if !lvA.ok
            {
                this.ok = false
                ret
            }
            this.addPoly( lvA, 1.0d )
            ret
        }
        if lvK == FormulaPoly.KIND_POW
        {
            Int32 lvL3 = pF.nLeft._getItem_( pId )
            Int32 lvR3 = pF.nRight._getItem_( pId )
            Int32 lvKR = pF.nKind._getItem_( lvR3 )
            if lvKR != FormulaPoly.KIND_CONST
            {
                # 指数非常量（含 a ^ -1 这类一元负指数）→ 不可化简
                this.ok = false
                ret
            }
            Float64 lvE = pF.nConst._getItem_( lvR3 )
            if lvE < 0.0d
            {
                this.ok = false
                ret
            }
            Float64 lvLim = FormulaPoly.POW_LIMIT.toFloat64()
            if lvE > lvLim
            {
                this.ok = false
                ret
            }
            Int32 lvEi = Mathd.truncate( lvE )
            Float64 lvBack = lvEi.toFloat64()
            if lvBack != lvE
            {
                # 非整数指数（如 a ^ 0.5）→ 不可化简
                this.ok = false
                ret
            }
            FormulaPoly lvBase = FormulaPoly()
            lvBase.fromNode( pF, lvL3, pNames )
            if !lvBase.ok
            {
                this.ok = false
                ret
            }
            lvBase.powInt( lvEi )
            if !lvBase.ok
            {
                this.ok = false
                ret
            }
            this.addPoly( lvBase, 1.0d )
            ret
        }
        # 其余（/ % 函数调用 比较 逻辑 三元 !）一律不化简
        this.ok = false
    }

    public static FormulaPoly fromFormula( Formula pF, FormulaPolyNames pNames )
    {
        FormulaPoly lvP = FormulaPoly()
        if !pF.isValid()
        {
            lvP.ok = false
            ret lvP
        }
        Int32 lvRoot = pF.nRoot
        lvP.fromNode( pF, lvRoot, pNames )
        ret lvP
    }
}
