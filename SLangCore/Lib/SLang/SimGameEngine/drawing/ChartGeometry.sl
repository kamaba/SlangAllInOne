# ============================================================================
# ChartGeometry — 图表几何公共逻辑（DrawChart 与 StatsPlot.Plot 共用）
# ----------------------------------------------------------------------------
# 饼图扇形顶点：两份实现原本各自采样角度，Plot 侧还用跨模块 Mathf.cos/sin
#（引擎内不可靠）。现统一用 DrawTypes.sin/cos，输出纯顶点列表，画布只管填充。
# 箱体五数概括：min/q1/median/q3/max 统一走 StatsCore，避免两份 quantile 调用。
# ============================================================================

public class ChartGeometry
{
    # 自圆心扇形闭合：首顶点为圆心，随后沿 a0→a1 采样，末顶点为 a1
    public static void pieSlice( Int32 cx, Int32 cy, Int32 r, Float32 a0, Float32 a1, Float32 step, List<Float32> xs, List<Float32> ys )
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

    # 箱线图五数：[min, q1, median, q3, max]；空数据返回空列表
    public static List<Float32> boxSummary( List<Float32> v )
    {
        List<Float32> r = List<Float32>()
        if v == null || v.length == 0 { ret r }
        r.add( StatsCore.minValue( v ) )
        r.add( StatsCore.quantile( v, 0.25f, false ) )
        r.add( StatsCore.median( v ) )
        r.add( StatsCore.quantile( v, 0.75f, false ) )
        r.add( StatsCore.maxValue( v ) )
        ret r
    }
}
