# ============================================================================
# DrawMath — 渲染层数学 / 坐标映射 / 数值格式 / 几何采样
# ----------------------------------------------------------------------------
#   toRgba        0x00RRGGBB → 0xAARRGGBB（BasicDraw 颜色契约）
#   mapX/mapY     数据坐标 → 画布像素（Float32，调用方按需 as Int32）
#   format        数值标签（整数不带小数，其他保留 2 位）
#   pieVertices   自圆心扇形闭合顶点采样（DrawCanvas.pieSlice 唯一来源）
# 纯静态、零 C 依赖、零状态。
# ============================================================================

public class DrawMath
{
    # ── 颜色 ──

    # BasicDraw 颜色契约：补 alpha 255
    public static Int32 toRgba( Int32 c )
    {
        ret ( c & 0xFFFFFF ) | ( 255 << 24 )
    }

    # ── 坐标映射 ──

    # 数据 x → 屏幕 x；hi <= lo 时退化为单位区间，避免除零
    public static Float32 mapX( Float32 v, Float32 lo, Float32 hi, Int32 left, Int32 pw )
    {
        if hi <= lo { hi = lo + 1.0f }
        ret SystemConvertFloat32( left ) + ( v - lo ) / ( hi - lo ) * SystemConvertFloat32( pw )
    }

    # 数据 y → 屏幕 y（y 轴向下）
    public static Float32 mapY( Float32 v, Float32 lo, Float32 hi, Int32 top, Int32 ph )
    {
        if hi <= lo { hi = lo + 1.0f }
        ret SystemConvertFloat32( top + ph ) - ( v - lo ) / ( hi - lo ) * SystemConvertFloat32( ph )
    }

    # ── 几何采样 ──

    # 正 n 边形顶点（角度 rot 起，逆时针；y 轴向下，rot=-π/2 使首顶点朝上）
    public static void polygonVertices( Int32 cx, Int32 cy, Int32 r, Int32 n, Float32 rot, List<Float32> xs, List<Float32> ys )
    {
        Float32 cxf = SystemConvertFloat32( cx )
        Float32 cyf = SystemConvertFloat32( cy )
        Float32 rf = SystemConvertFloat32( r )
        Float32 step = 6.28318531f / SystemConvertFloat32( n )
        Int32 k = 0
        while k < n
        {
            Float32 a = rot + SystemConvertFloat32( k ) * step
            xs.add( cxf + rf * DrawTypes.cos( a ) )
            ys.add( cyf + rf * DrawTypes.sin( a ) )
            k = k + 1
        }
    }

    # 自圆心扇形闭合：首顶点为圆心，随后沿 a0→a1 采样，末顶点为 a1
    public static void pieVertices( Int32 cx, Int32 cy, Int32 r, Float32 a0, Float32 a1, Float32 step, List<Float32> xs, List<Float32> ys )
    {
        Float32 cxf = SystemConvertFloat32( cx )
        Float32 cyf = SystemConvertFloat32( cy )
        Float32 rf = SystemConvertFloat32( r )
        xs.add( cxf )
        ys.add( cyf )
        Float32 st = step
        if st < 0.001f { st = 0.001f }
        Int32 guard = 0
        if a1 < a0
        {
            Float32 a = a0
            while a > a1 && guard < 4096
            {
                xs.add( cxf + rf * DrawTypes.cos( a ) )
                ys.add( cyf + rf * DrawTypes.sin( a ) )
                a = a - st
                guard = guard + 1
            }
        }
        else
        {
            Float32 a = a0
            while a < a1 && guard < 4096
            {
                xs.add( cxf + rf * DrawTypes.cos( a ) )
                ys.add( cyf + rf * DrawTypes.sin( a ) )
                a = a + st
                guard = guard + 1
            }
        }
        xs.add( cxf + rf * DrawTypes.cos( a1 ) )
        ys.add( cyf + rf * DrawTypes.sin( a1 ) )
    }

    # ── 数值格式 ──

    # 刻度 / 标签数值格式：整数不带小数，其余 2 位小数（四舍五入）
    public static string format( Float32 v )
    {
        if v == 0.0f { ret "0" }
        Int32 vi = v as Int32
        Float32 iv = SystemConvertFloat32( vi )
        if v == iv { ret SystemConvertString( vi ) }
        bool neg = v < 0.0f
        Float32 a = v
        if neg { a = 0.0f - a }
        Int32 scaled = ( ( a * 100.0f ) + 0.5f ) as Int32
        Int32 ip = scaled / 100
        Int32 fp = scaled % 100
        string s = ""
        if neg { s = "-" }
        s = s + SystemConvertString( ip )
        s = s + "."
        if fp < 10 { s = s + "0" }
        s = s + SystemConvertString( fp )
        ret s
    }
}
