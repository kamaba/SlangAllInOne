# ============================================================================
# DrawMath — 绘图公共数学 / 坐标映射 / 数值格式（drawing + stats 共用）
# ----------------------------------------------------------------------------
# 统一 drawing/DrawChart 与 StatsPlot.Plot/RDataChart 三处重复实现：
#   toRgba   0x00RRGGBB → 0xAARRGGBB（BasicDraw 颜色契约）
#   mapX/mapY 数据坐标 → 画布像素（Float32，调用方按需 as Int32）
#   format   数值标签（整数不带小数，其他保留 2 位）
# 纯静态、零 C 依赖、零状态。
# ============================================================================

public class DrawMath
{
    # BasicDraw 颜色契约：补 alpha 255
    public static Int32 toRgba( Int32 c )
    {
        ret ( c & 0xFFFFFF ) | ( 255 << 24 )
    }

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
