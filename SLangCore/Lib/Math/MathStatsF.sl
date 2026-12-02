# ============================================================================
# MathStatsF —— Float32 描述统计唯一实现（Math 库；MathStats 为 Float64 版本）
# ----------------------------------------------------------------------------
# 语义对齐 R base：样本方差/标准差（n-1）、quantile type-7 线性插值、
# Pearson 相关、order 排序索引、hist 分箱。
# 统一 null/空集合边界：聚合返回 0，列表返回空列表。
#
# 输入容器：
#   · List<Float32> —— 一维序列（既有 API，签名与原 drawing/StatsCore 一致）
#   · Matrix        —— 行主序稠密矩阵：平坦统计（sum/mean/min/max/var/sd/
#                       median/quantile/sorted）+ 逐行/逐列提取与汇总
# 两套对外 API 保留各自细节：
#   DrawChart.quantile 钳制 p 到 [0,1]，Stats.quantile 不钳制；
#   DrawChart.histBreaks 自动箱数 2+floor(log2 n)、上限 64；
#   Stats.histBreaks   自动箱数 1+floor(log2 n)、上限 40。
# 通过显式参数承载差异，算法本身只有一份。
# ============================================================================

public class MathStatsF
{
    # ── 一维 List<Float32> ────────────────────────────────────────────────

    public static Float32 sum( List<Float32> v )
    {
        Float32 acc = 0.0f
        if v == null { ret acc }
        Int32 i = 0
        while i < v.length
        {
            acc = acc + v._getItem_( i )
            i = i + 1
        }
        ret acc
    }

    public static Float32 mean( List<Float32> v )
    {
        if v == null || v.length == 0 { ret 0.0f }
        ret MathStatsF.sum( v ) / SystemConvertFloat32( v.length )
    }

    public static Float32 minValue( List<Float32> v )
    {
        if v == null || v.length == 0 { ret 0.0f }
        Float32 m = v._getItem_( 0 )
        Int32 i = 1
        while i < v.length
        {
            Float32 x = v._getItem_( i )
            if x < m { m = x }
            i = i + 1
        }
        ret m
    }

    public static Float32 maxValue( List<Float32> v )
    {
        if v == null || v.length == 0 { ret 0.0f }
        Float32 m = v._getItem_( 0 )
        Int32 i = 1
        while i < v.length
        {
            Float32 x = v._getItem_( i )
            if x > m { m = x }
            i = i + 1
        }
        ret m
    }

    # 升序副本（冒泡；数据规模为图表级，避免引入跨模块排序依赖）
    public static List<Float32> sorted( List<Float32> v )
    {
        List<Float32> r = List<Float32>()
        if v == null { ret r }
        Int32 i = 0
        while i < v.length
        {
            r.add( v._getItem_( i ) )
            i = i + 1
        }
        Int32 n = r.length
        i = 0
        while i < n
        {
            Int32 j = 0
            while j < n - i - 1
            {
                Float32 a = r._getItem_( j )
                Float32 b = r._getItem_( j + 1 )
                if a > b
                {
                    r._setItem_( j, b )
                    r._setItem_( j + 1, a )
                }
                j = j + 1
            }
            i = i + 1
        }
        ret r
    }

    # clampP=true 用于 DrawChart（R 风格绘图参数）；false 用于 Stats（纯统计）
    public static Float32 quantile( List<Float32> v, Float32 p, bool clampP )
    {
        List<Float32> s = MathStatsF.sorted( v )
        Int32 n = s.length
        if n == 0 { ret 0.0f }
        if n == 1 { ret s._getItem_( 0 ) }
        Float32 q = p
        if clampP
        {
            if q < 0.0f { q = 0.0f }
            if q > 1.0f { q = 1.0f }
        }
        if q <= 0.0f { ret s._getItem_( 0 ) }
        Float32 h = SystemConvertFloat32( n - 1 ) * q
        Int32 lo = h as Int32
        if lo >= n - 1 { ret s._getItem_( n - 1 ) }
        Int32 hi = lo + 1
        Float32 f = h - SystemConvertFloat32( lo )
        ret s._getItem_( lo ) + f * ( s._getItem_( hi ) - s._getItem_( lo ) )
    }

    public static Float32 quantile( List<Float32> v, Float32 p )
    {
        ret MathStatsF.quantile( v, p, false )
    }

    public static List<Float32> quantiles( List<Float32> v, List<Float32> ps )
    {
        List<Float32> r = List<Float32>()
        if ps == null { ret r }
        Int32 i = 0
        while i < ps.length
        {
            r.add( MathStatsF.quantile( v, ps._getItem_( i ) ) )
            i = i + 1
        }
        ret r
    }

    public static Float32 median( List<Float32> v )
    {
        ret MathStatsF.quantile( v, 0.5f, false )
    }

    public static Float32 sqrt( Float32 x )
    {
        if x <= 0.0f { ret 0.0f }
        Float32 g = x
        Int32 i = 0
        while i < 7
        {
            g = ( g + x / g ) * 0.5f
            i = i + 1
        }
        ret g
    }

    public static Float32 variance( List<Float32> v )
    {
        if v == null || v.length < 2 { ret 0.0f }
        Float32 m = MathStatsF.mean( v )
        Float32 acc = 0.0f
        Int32 i = 0
        while i < v.length
        {
            Float32 d = v._getItem_( i ) - m
            acc = acc + d * d
            i = i + 1
        }
        ret acc / SystemConvertFloat32( v.length - 1 )
    }

    public static Float32 sd( List<Float32> v )
    {
        ret MathStatsF.sqrt( MathStatsF.variance( v ) )
    }

    public static Float32 covariance( List<Float32> x, List<Float32> y )
    {
        if x == null || y == null || x.length < 2 || y.length != x.length { ret 0.0f }
        Float32 mx = MathStatsF.mean( x )
        Float32 my = MathStatsF.mean( y )
        Float32 acc = 0.0f
        Int32 i = 0
        while i < x.length
        {
            acc = acc + ( x._getItem_( i ) - mx ) * ( y._getItem_( i ) - my )
            i = i + 1
        }
        ret acc / SystemConvertFloat32( x.length - 1 )
    }

    public static Float32 correlation( List<Float32> x, List<Float32> y )
    {
        if x == null || y == null || x.length < 2 || y.length != x.length { ret 0.0f }
        Float32 mx = MathStatsF.mean( x )
        Float32 my = MathStatsF.mean( y )
        Float32 sxx = 0.0f
        Float32 syy = 0.0f
        Float32 sxy = 0.0f
        Int32 i = 0
        while i < x.length
        {
            Float32 dx = x._getItem_( i ) - mx
            Float32 dy = y._getItem_( i ) - my
            sxx = sxx + dx * dx
            syy = syy + dy * dy
            sxy = sxy + dx * dy
            i = i + 1
        }
        Float32 den = MathStatsF.sqrt( sxx * syy )
        if den == 0.0f { ret 0.0f }
        ret sxy / den
    }

    # R order：返回升序/降序下标
    public static List<Int32> order( List<Float32> v, bool desc )
    {
        List<Int32> idx = List<Int32>()
        if v == null { ret idx }
        Int32 n = v.length
        Int32 i = 0
        while i < n
        {
            idx.add( i )
            i = i + 1
        }
        i = 0
        while i < n
        {
            Int32 j = 0
            while j < n - i - 1
            {
                Float32 a = v._getItem_( idx._getItem_( j ) )
                Float32 b = v._getItem_( idx._getItem_( j + 1 ) )
                bool swap = false
                if desc
                {
                    if a < b { swap = true }
                }
                else
                {
                    if a > b { swap = true }
                }
                if swap
                {
                    Int32 t = idx._getItem_( j )
                    idx._setItem_( j, idx._getItem_( j + 1 ) )
                    idx._setItem_( j + 1, t )
                }
                j = j + 1
            }
            i = i + 1
        }
        ret idx
    }

    # 向下取整 log2(n)（n<=1 返回 0）
    static Int32 log2Floor( Int32 n )
    {
        Int32 v = n
        Int32 r = 0
        while v > 1
        {
            v = v / 2
            r = r + 1
        }
        ret r
    }

    # autoOffset: Stats=1（ceil(log2 n)），DrawChart=2；maxBins: Stats=40，DrawChart=64
    public static List<Float32> histBreaksEx( List<Float32> v, Int32 bins, Int32 maxBins, Int32 autoOffset )
    {
        List<Float32> br = List<Float32>()
        if v == null || v.length == 0 { ret br }
        Int32 k = bins
        if k <= 0
        {
            k = autoOffset + MathStatsF.log2Floor( v.length )
        }
        if k < 1 { k = 1 }
        if k > maxBins { k = maxBins }
        Float32 lo = MathStatsF.minValue( v )
        Float32 hi = MathStatsF.maxValue( v )
        Float32 span = hi - lo
        if span <= 0.0f { span = 1.0f }
        Float32 step = span / SystemConvertFloat32( k )
        Int32 i = 0
        while i <= k
        {
            br.add( lo + step * SystemConvertFloat32( i ) )
            i = i + 1
        }
        ret br
    }

    public static List<Float32> histBreaks( List<Float32> v, Int32 bins )
    {
        ret MathStatsF.histBreaksEx( v, bins, 40, 1 )
    }

    public static List<Int32> histCountsEx( List<Float32> v, Int32 bins, Int32 maxBins, Int32 autoOffset )
    {
        List<Int32> cnt = List<Int32>()
        List<Float32> br = MathStatsF.histBreaksEx( v, bins, maxBins, autoOffset )
        Int32 nb = br.length - 1
        if nb < 1 { ret cnt }
        Int32 i = 0
        while i < nb
        {
            cnt.add( 0 )
            i = i + 1
        }
        if v == null { ret cnt }
        i = 0
        while i < v.length
        {
            Float32 x = v._getItem_( i )
            Int32 b = 0
            while b < nb
            {
                Float32 a = br._getItem_( b )
                Float32 z = br._getItem_( b + 1 )
                if x >= a && ( x < z || ( b == nb - 1 && x <= z ) )
                {
                    cnt._setItem_( b, cnt._getItem_( b ) + 1 )
                    break
                }
                b = b + 1
            }
            i = i + 1
        }
        ret cnt
    }

    public static List<Int32> histCounts( List<Float32> v, Int32 bins )
    {
        ret MathStatsF.histCountsEx( v, bins, 40, 1 )
    }

    # ── Matrix 输入（行主序稠密矩阵）────────────────────────────────────────

    # 矩阵拍平为一维序列（行优先）
    public static List<Float32> flat( Matrix m )
    {
        List<Float32> r = List<Float32>()
        if m == null { ret r }
        Int32 i = 0
        while i < m.count()
        {
            r.add( m._getItem_( i ) )
            i = i + 1
        }
        ret r
    }

    public static Float32 sum( Matrix m )
    {
        ret MathStatsF.sum( MathStatsF.flat( m ) )
    }

    public static Float32 mean( Matrix m )
    {
        ret MathStatsF.mean( MathStatsF.flat( m ) )
    }

    public static Float32 minValue( Matrix m )
    {
        ret MathStatsF.minValue( MathStatsF.flat( m ) )
    }

    public static Float32 maxValue( Matrix m )
    {
        ret MathStatsF.maxValue( MathStatsF.flat( m ) )
    }

    public static List<Float32> sorted( Matrix m )
    {
        ret MathStatsF.sorted( MathStatsF.flat( m ) )
    }

    public static Float32 variance( Matrix m )
    {
        ret MathStatsF.variance( MathStatsF.flat( m ) )
    }

    public static Float32 sd( Matrix m )
    {
        ret MathStatsF.sd( MathStatsF.flat( m ) )
    }

    public static Float32 median( Matrix m )
    {
        ret MathStatsF.median( MathStatsF.flat( m ) )
    }

    public static Float32 quantile( Matrix m, Float32 p )
    {
        ret MathStatsF.quantile( MathStatsF.flat( m ), p )
    }

    # 取第 row 行（越界返回空列表）
    public static List<Float32> row( Matrix m, Int32 row )
    {
        List<Float32> r = List<Float32>()
        if m == null || row < 0 || row >= m.rows { ret r }
        Int32 j = 0
        while j < m.cols
        {
            r.add( m.getValue( row, j ) )
            j = j + 1
        }
        ret r
    }

    # 取第 col 列（越界返回空列表）
    public static List<Float32> col( Matrix m, Int32 col )
    {
        List<Float32> r = List<Float32>()
        if m == null || col < 0 || col >= m.cols { ret r }
        Int32 i = 0
        while i < m.rows
        {
            r.add( m.getValue( i, col ) )
            i = i + 1
        }
        ret r
    }

    # 逐行求和 → 长度 rows 的列表
    public static List<Float32> rowSums( Matrix m )
    {
        List<Float32> r = List<Float32>()
        if m == null { ret r }
        Int32 i = 0
        while i < m.rows
        {
            r.add( MathStatsF.sum( MathStatsF.row( m, i ) ) )
            i = i + 1
        }
        ret r
    }

    # 逐列求和 → 长度 cols 的列表
    public static List<Float32> colSums( Matrix m )
    {
        List<Float32> r = List<Float32>()
        if m == null { ret r }
        Int32 j = 0
        while j < m.cols
        {
            r.add( MathStatsF.sum( MathStatsF.col( m, j ) ) )
            j = j + 1
        }
        ret r
    }

    # 逐行均值 → 长度 rows 的列表
    public static List<Float32> rowMeans( Matrix m )
    {
        List<Float32> r = List<Float32>()
        if m == null { ret r }
        Int32 i = 0
        while i < m.rows
        {
            r.add( MathStatsF.mean( MathStatsF.row( m, i ) ) )
            i = i + 1
        }
        ret r
    }

    # 逐列均值 → 长度 cols 的列表
    public static List<Float32> colMeans( Matrix m )
    {
        List<Float32> r = List<Float32>()
        if m == null { ret r }
        Int32 j = 0
        while j < m.cols
        {
            r.add( MathStatsF.mean( MathStatsF.col( m, j ) ) )
            j = j + 1
        }
        ret r
    }
}
