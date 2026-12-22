# Interval —— 区间算术（Arb 球算术思想的最小实现，纯 SL，零 C 改动）
#
# 用途：数值定理的"严格界"断言——v ∈ [lo, hi] 即为证明（区别于"误差 ε 近似判定"）。
# 设计依据：csimple_lang/md/SLang-数据验证与矩阵公式设计.md §9.2.2（M3）。
#
# 约定：
#   - 端点有序：构造时自动排序（lo <= hi）
#   - 除零区间：div 的除数区间含 0 时返回 null（调用方判空），不静默产出 ±Inf
#   - 空区间（intersect 无交集）返回 null
#   - 方法名避开 SL 保留名 get/set/as/data

public class Interval
{
    public Float64 lo = 0.0d
    public Float64 hi = 0.0d

    public void _init_()
    {
        this.lo = 0.0d
        this.hi = 0.0d
    }

    public void _init_( Float64 a, Float64 b )
    {
        if a <= b
        {
            this.lo = a
            this.hi = b
        }
        else
        {
            this.lo = b
            this.hi = a
        }
    }

    # ── 构造 ─────────────────────────────────────────────
    public static Interval mk( Float64 a, Float64 b )
    {
        ret Interval( a, b )
    }

    public static Interval point( Float64 v )
    {
        ret Interval( v, v )
    }

    # ── 四则（静态，返回新区间；不修改入参）────────────────
    public static Interval add( Interval x, Interval y )
    {
        ret Interval( x.lo + y.lo, x.hi + y.hi )
    }

    public static Interval sub( Interval x, Interval y )
    {
        ret Interval( x.lo - y.hi, x.hi - y.lo )
    }

    public static Interval mul( Interval x, Interval y )
    {
        Float64 a = x.lo * y.lo
        Float64 b = x.lo * y.hi
        Float64 c = x.hi * y.lo
        Float64 d = x.hi * y.hi
        Float64 mn = a
        if b < mn { mn = b }
        if c < mn { mn = c }
        if d < mn { mn = d }
        Float64 mx = a
        if b > mx { mx = b }
        if c > mx { mx = c }
        if d > mx { mx = d }
        ret Interval( mn, mx )
    }

    # 除数区间含 0 → null（除零区间语义，调用方判空）
    public static Interval div( Interval x, Interval y )
    {
        if y.lo <= 0.0d
        {
            if y.hi >= 0.0d
            {
                ret null
            }
        }
        Float64 a = x.lo / y.lo
        Float64 b = x.lo / y.hi
        Float64 c = x.hi / y.lo
        Float64 d = x.hi / y.hi
        Float64 mn = a
        if b < mn { mn = b }
        if c < mn { mn = c }
        if d < mn { mn = d }
        Float64 mx = a
        if b > mx { mx = b }
        if c > mx { mx = c }
        if d > mx { mx = d }
        ret Interval( mn, mx )
    }

    public static Interval scale( Interval x, Float64 k )
    {
        ret Interval( x.lo * k, x.hi * k )
    }

    # ── 关系与度量 ───────────────────────────────────────
    public static bool contains( Interval iv, Float64 v )
    {
        if v < iv.lo { ret false }
        if v > iv.hi { ret false }
        ret true
    }

    # 区间包含区间
    public static bool containsInterval( Interval outer, Interval inner )
    {
        if inner.lo < outer.lo { ret false }
        if inner.hi > outer.hi { ret false }
        ret true
    }

    public static bool overlaps( Interval x, Interval y )
    {
        if x.hi < y.lo { ret false }
        if y.hi < x.lo { ret false }
        ret true
    }

    # 交集；无交集返回 null
    public static Interval intersect( Interval x, Interval y )
    {
        Float64 mn = x.lo
        if y.lo > mn { mn = y.lo }
        Float64 mx = x.hi
        if y.hi < mx { mx = y.hi }
        if mn > mx { ret null }
        ret Interval( mn, mx )
    }

    # 并集外壳（最小包含区间）
    public static Interval hull( Interval x, Interval y )
    {
        Float64 mn = x.lo
        if y.lo < mn { mn = y.lo }
        Float64 mx = x.hi
        if y.hi > mx { mx = y.hi }
        ret Interval( mn, mx )
    }

    public static Float64 width( Interval iv )
    {
        ret iv.hi - iv.lo
    }

    public static Float64 mid( Interval iv )
    {
        ret ( iv.lo + iv.hi ) / 2.0d
    }

    # ── 实例便捷方法 ─────────────────────────────────────
    public Float64 widthValue()
    {
        ret this.hi - this.lo
    }

    public Float64 midValue()
    {
        ret ( this.lo + this.hi ) / 2.0d
    }

    public bool containsValue( Float64 v )
    {
        if v < this.lo { ret false }
        if v > this.hi { ret false }
        ret true
    }

    public bool isPoint()
    {
        ret this.lo == this.hi
    }

    # 端点均有限（无 NaN / Inf）：有限数 x-x == 0；NaN/Inf 的 x-x 为 NaN ≠ 0
    public bool isFinite()
    {
        Float64 a = this.lo - this.lo
        if a != 0.0d { ret false }
        Float64 b = this.hi - this.hi
        if b != 0.0d { ret false }
        ret true
    }

    override string toString()
    {
        ret "[" + this.lo.toString() + ", " + this.hi.toString() + "]"
    }
}
