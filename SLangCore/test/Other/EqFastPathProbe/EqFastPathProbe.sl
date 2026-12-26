import Std;

# ============================================================================
# EqFastPathProbe.sl — P5-B2 == / != 快路径语义回归探针
#
# 对照矩阵：STRING×STRING / NULL×NULL / 数值×NULL 直通形态 +
# PTR×NULL 魔法保留 + 类 _eq_ 回归。debug:false 走 P5-B2 快路径
# （C 侧 vm_try_compare_equal_int32 新增直通域），debug:true 走
# 慢路径，两轮结果必须逐条一致（语义零漂移证明）。
# ============================================================================

class EqBox
{
    Int32 v = 0
    _init_( Int32 pV )
    {
        this.v = pV
    }
    override bool _eq_( EqBox other )
    {
        if other == null
        {
            ret true
        }
        ret this.v == other.v
    }
}

EqFastPathProbe
{
    static Int32 gErr = 0

    static void check( string pName, bool pGot, bool pWant )
    {
        if pGot != pWant
        {
            Console.println( "[EqFastPath] FAIL " + pName + " got=" + pGot.toString() + " want=" + pWant.toString() )
            gErr = gErr + 1
        }
    }

    static void fun()
    {
        # ---------- 1. STRING×STRING 直通 ----------
        string sA = "hello".format()              # 运行期新对象 "hello"（front/slice 非 public 不可用）
        string sB = "hello"                        # 字面量（驻留与否不影响内容相等判定）
        check( "str-eq-content", sA == sB, true )          # 同内容不同对象：strcmp 路径
        check( "str-ne-content", sA != sB, false )
        check( "str-eq-diff", sA == "world", false )
        check( "str-eq-same-ref", sB == "hello", true )   # 同引用短路
        string sN1 = null
        string sN2 = null
        check( "str-null-eq-null", sN1 == sN2, true )     # 双 null 字符串槽
        check( "str-null-eq-str", sN1 == sA, false )
        check( "str-ne-null", sA != null, true )

        # ---------- 2. NULL×NULL / 数值×NULL 直通 ----------
        check( "null-eq-null", null == null, true )
        Int32 n5 = 5
        check( "i32-eq-null", n5 == null, false )
        check( "i32-ne-null", n5 != null, true )
        check( "bool-eq-null", true == null, false )
        double d1 = 1.5
        check( "f64-eq-null", d1 == null, false )
        Int64 bL = 7
        check( "i64-eq-null", bL == null, false )

        # ---------- 3. PTR×NULL 魔法保留（不走直通） ----------
        EqBox b1 = EqBox( 1 )
        check( "eqbox-eq-null", b1 == null, true )        # 慢路径调 b1._eq_(null) → other==null → true
        check( "eqbox-ne-null", b1 != null, false )        # _ne_ 缺失 → _eq_ 取反

        # ---------- 4. 类 _eq_ 内容比较回归 ----------
        EqBox b2 = EqBox( 1 )
        EqBox b3 = EqBox( 2 )
        check( "eqbox-eq-same", b1 == b2, true )
        check( "eqbox-eq-diff", b1 == b3, false )
        check( "eqbox-ne-diff", b1 != b3, true )

        # ---------- 5. 数值比较回归（P5-B 原域） ----------
        check( "i32-eq", 5 == 5, true )
        check( "i32-ne", 5 != 6, true )
        check( "f64-eq", 1.5 == 1.5, true )
        check( "f64-ne", 2 != 2, false )
        check( "mixed-i32-f64", 5 == 5.0, true )
        check( "bool-eq", true == true, true )

        if gErr == 0
        {
            Console.println( "[EqFastPath] PASS all == != semantics" )
        }
        else
        {
            Console.println( "[EqFastPath] FAIL count=" + gErr.toString() )
        }
    }
}
