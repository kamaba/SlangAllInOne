# ============================================================================
# DrawChart — R 基元风格图表工厂（SimGameEngine 基础绘图 / doc/24）
# ----------------------------------------------------------------------------
# 静态工厂，每个函数产一张 DrawCanvas（默认 GDI 后端；createSoftware 可切软光栅）：
#   plot(xs,ys,p) 散点/折线/阶梯（p.plotType）· scatter · curve（函数曲线采样）
#   hist(values,bins,p) 直方图 · barplot(values,labels,p) 条形图
#   boxplot(flat,sizes,labels,p) 箱线图 · pie(values,labels,p) 饼图
# 叠加：abline(canvas,slope,intercept,p) 参考线 · legend(canvas,labels,colors,p) 图例
# 参数：par() / PlotParams；统计辅助 min/max/mean/median/quantile 随类提供（R 口径），
#
# v2.24 分层：本类只做「PlotParams → 布局 / 范围 → PlotData 汇总 → 调 ChartParts 小件
# → 画布写入叠加锚点（PlotFrame）」；轴 / 刻度 / 柱 / 箱 / 饼 / 图例的绘制代码全部在
# ChartParts，统计算法在 MathStatsF（Math 库），坐标 / 格式在 DrawMath。
# ============================================================================

import Core;
import Std;
import Math;

public class DrawChart
{
    # ── par() 别名 ──
    public static PlotParams par()
    {
        ret PlotParams.par()
    }

    # ── 描述统计：算法统一在 MathStatsF（Math 库），本类只保留 R 风格绘图口径 ──
    public static Float32 sum( List<Float32> v )
    {
        ret MathStatsF.sum( v )
    }

    public static Float32 minValue( List<Float32> v )
    {
        ret MathStatsF.minValue( v )
    }

    public static Float32 maxValue( List<Float32> v )
    {
        ret MathStatsF.maxValue( v )
    }

    public static Float32 mean( List<Float32> v )
    {
        ret MathStatsF.mean( v )
    }

    public static List<Float32> sorted( List<Float32> v )
    {
        ret MathStatsF.sorted( v )
    }

    public static Float32 quantile( List<Float32> v, Float32 p )
    {
        ret MathStatsF.quantile( v, p, true )
    }

    public static Float32 median( List<Float32> v )
    {
        ret MathStatsF.quantile( v, 0.5f, true )
    }

    # ── 内部工具 ──
    static PlotParams eff( PlotParams p )
    {
        if p == null
        {
            ret PlotParams.create()
        }
        ret p
    }

    static DrawCanvas blank( PlotParams p )
    {
        DrawCanvas c = DrawCanvas.create( p.width, p.height )
        c.fill( p.background )
        ret c
    }

    # 绘图帧：布局来自 PlotParams 边距；范围由调用方按图类型填入
    static PlotFrame frame( PlotParams p, AxisRange xr, AxisRange yr )
    {
        ret PlotFrame.create( PlotData.layoutOf( p ), xr, yr )
    }

    # 坐标轴 / 网格 / 刻度 / 标题 / 轴标题，并记录绘图帧供叠加层使用
    static void axes( DrawCanvas c, PlotParams p, PlotFrame f, bool xTicks )
    {
        if p.grid
        {
            # 类目轴（xTicks=false）不画竖网格，沿用旧观感；数值轴按 p.gridAxis
            Int32 gAxis = p.gridAxis
            if !xTicks && gAxis == DrawTypes.GRID_AXIS_BOTH
            {
                gAxis = DrawTypes.GRID_AXIS_Y
            }
            ChartParts.grid( c, f, p.ticks, p.gridColor, gAxis, p.gridLineType, p.gridLineWidth )
        }
        ChartParts.axes( c, f, p.ticks, p.foreground, 4, xTicks, true )
        ChartParts.title( c, f.area, p.main, p.foreground )
        ChartParts.axisLabels( c, f, p.xlab, p.ylab, p.foreground, p.height )
        c.setFrame( f )
    }

    static AxisRange xdata( List<Float32> xs, PlotParams pp )
    {
        ret PlotData.resolveRange( pp.autoX, PlotData.dataRange( xs, 0.05f ), pp.xlimLow, pp.xlimHigh )
    }

    static AxisRange ydata( List<Float32> ys, PlotParams pp )
    {
        ret PlotData.resolveRange( pp.autoY, PlotData.dataRange( ys, 0.05f ), pp.ylimLow, pp.ylimHigh )
    }

    # ── plot()：散点 / 折线 / 点线同绘 / 阶梯（R plot type=）──
    public static DrawCanvas plot( List<Float32> xs, List<Float32> ys, PlotParams p )
    {
        PlotParams pp = DrawChart.eff( p )
        Int32 n = PlotData.pairCount( xs, ys )
        DrawCanvas c = DrawChart.blank( pp )
        if n == 0 { ret c }
        PlotFrame f = DrawChart.frame( pp, DrawChart.xdata( xs, pp ), DrawChart.ydata( ys, pp ) )
        DrawChart.axes( c, pp, f, true )
        Int32 color = pp.seriesColor
        if pp.plotType == DrawTypes.PLOT_LINES || pp.plotType == DrawTypes.PLOT_BOTH
        {
            ChartParts.lineSeries( c, f, xs, ys, n, pp.lineType, pp.lineWidth, color, 0, color )
        }
        if pp.plotType == DrawTypes.PLOT_STEPS
        {
            ChartParts.stepSeries( c, f, xs, ys, n, pp.lineType, pp.lineWidth, color )
        }
        if pp.plotType == DrawTypes.PLOT_POINTS
        {
            ChartParts.markerSeries( c, f, xs, ys, n, pp.pointSymbol, pp.pointSize, color, null, null, pp.pointAlpha )
        }
        if pp.plotType == DrawTypes.PLOT_BOTH || pp.plotType == DrawTypes.PLOT_STEPS
        {
            ChartParts.pointSeries( c, f, xs, ys, n, pp.pointSymbol, pp.charScale, color )
        }
        ret c
    }

    public static DrawCanvas plotY( List<Float32> ys, PlotParams p )
    {
        Int32 n = 0
        if ys != null { n = ys.length }
        ret DrawChart.plot( PlotData.indexSeq( n ), ys, p )
    }

    public static DrawCanvas scatter( List<Float32> xs, List<Float32> ys, PlotParams p )
    {
        PlotParams pp = DrawChart.eff( p )
        pp.plotType = DrawTypes.PLOT_POINTS
        ret DrawChart.plot( xs, ys, pp )
    }

    # 逐点大小 / 颜色数组（matplotlib scatter s= 数组 / c= 数组）；
    # sizes/colors 可空或长度不足 → 回退统一 pointSize / seriesColor；alpha 走 pp.pointAlpha。
    # 暂缓：cmap/norm/vmin/vmax 色标着色与 colorbar、edgecolors/linewidths 描边、plotnonfinite 跳过。
    public static DrawCanvas scatter( List<Float32> xs, List<Float32> ys, List<Float32> sizes, List<Int32> colors, PlotParams p )
    {
        PlotParams pp = DrawChart.eff( p )
        pp.plotType = DrawTypes.PLOT_POINTS
        Int32 n = PlotData.pairCount( xs, ys )
        DrawCanvas c = DrawChart.blank( pp )
        if n == 0 { ret c }
        PlotFrame f = DrawChart.frame( pp, DrawChart.xdata( xs, pp ), DrawChart.ydata( ys, pp ) )
        DrawChart.axes( c, pp, f, true )
        ChartParts.markerSeries( c, f, xs, ys, n, pp.pointSymbol, pp.pointSize, pp.seriesColor, sizes, colors, pp.pointAlpha )
        ret c
    }

    # 函数曲线：传入采样点（y=f(x) 的离散采样），强制折线
    public static DrawCanvas curve( List<Float32> xs, List<Float32> ys, PlotParams p )
    {
        PlotParams pp = DrawChart.eff( p )
        pp.plotType = DrawTypes.PLOT_LINES
        ret DrawChart.plot( xs, ys, pp )
    }

    # ── hist()：直方图（bins<=0 自动 Sturges）──
    public static List<Float32> histBreaks( List<Float32> v, Int32 bins )
    {
        ret MathStatsF.histBreaksEx( v, bins, 64, 2 )
    }

    public static List<Int32> histCounts( List<Float32> v, Int32 bins )
    {
        ret MathStatsF.histCountsEx( v, bins, 64, 2 )
    }

    public static DrawCanvas hist( List<Float32> values, Int32 bins, PlotParams p )
    {
        HistData h = PlotData.hist( values, bins, 64, 2, false )
        ret DrawChart.barplot( h.counts, null, p )
    }

    # ── barplot()：条形图（零基 y 轴；x 轴按类目 0..n）──
    public static DrawCanvas barplot( List<Float32> values, List<string> labels, PlotParams p )
    {
        PlotParams pp = DrawChart.eff( p )
        DrawCanvas c = DrawChart.blank( pp )
        Int32 n = 0
        if values != null { n = values.length }
        if n == 0 { ret c }
        PlotFrame f = DrawChart.frame( pp, AxisRange.create( 0.0f, SystemConvertFloat32( n ) ), PlotData.zeroRange( values ) )
        DrawChart.axes( c, pp, f, false )
        ChartParts.bars( c, f, values, labels, -1, 0.62f, false, true, pp.foreground )
        ret c
    }

    # ── boxplot()：扁平向量 + 每组长度，等价 R boxplot(list) ──
    public static DrawCanvas boxplot( List<Float32> flat, List<Int32> sizes, List<string> labels, PlotParams p )
    {
        PlotParams pp = DrawChart.eff( p )
        DrawCanvas c = DrawChart.blank( pp )
        BoxData d = PlotData.boxplot( flat, sizes, labels )
        Int32 groups = d.groups.length
        if groups == 0
        {
            ret c
        }
        PlotFrame f = DrawChart.frame( pp, AxisRange.create( 0.0f, SystemConvertFloat32( groups ) ), d.y )
        DrawChart.axes( c, pp, f, false )
        ChartParts.boxplot( c, f, d, pp.foreground, DrawTypes.palette( 1 ) )
        ret c
    }

    # ── pie()：饼图（自 12 点方向顺时针；右侧图例含百分比）──
    public static DrawCanvas pie( List<Float32> values, List<string> labels, PlotParams p )
    {
        PlotParams pp = DrawChart.eff( p )
        DrawCanvas c = DrawChart.blank( pp )
        Int32 n = 0
        if values != null { n = values.length }
        if n == 0 || MathStatsF.sum( values ) <= 0.0f { ret c }
        PlotLayout area = PlotData.layoutOf( pp )
        PieData d = PlotData.pie( values, labels, area )
        ChartParts.pie( c, d, pp.foreground )
        List<string> texts = List<string>()
        List<Int32> cols = List<Int32>()
        Int32 i = 0
        while i < n
        {
            string txt = ""
            if labels != null && i < labels.length { txt = labels._getItem_( i ) }
            txt = txt + " " + DrawMath.format( values._getItem_( i ) / d.total * 100.0f ) + "%"
            texts.add( txt )
            cols.add( DrawTypes.palette( i ) )
            i = i + 1
        }
        ChartParts.legendAt( c, d.legendX, d.legendY, PlotData.legend( texts, cols, pp.seriesColor ), pp.foreground )
        ChartParts.title( c, area, pp.main, pp.foreground )
        c.setFrame( PlotFrame.create( area, AxisRange.create( 0.0f, 1.0f ), AxisRange.create( 0.0f, 1.0f ) ) )
        ret c
    }

    # ── abline()：在已有图上叠加参考线 y = slope*x + intercept ──
    public static bool abline( DrawCanvas c, Float32 slope, Float32 intercept, PlotParams p )
    {
        if c == null || !c.isReady() { ret false }
        PlotFrame f = c.frame()
        if f == null { ret false }
        PlotParams pp = DrawChart.eff( p )
        ChartParts.refLine( c, f, slope, intercept, pp.lineType, pp.lineWidth, pp.seriesColor )
        ret true
    }

    # ── legend()：在已有图上叠加图例（色块 + 标签；位置取 p.legendPos）──
    public static bool legend( DrawCanvas c, List<string> labels, List<Int32> colors, PlotParams p )
    {
        if c == null || !c.isReady() || labels == null { ret false }
        PlotFrame f = c.frame()
        if f == null { ret false }
        PlotParams pp = DrawChart.eff( p )
        ChartParts.legend( c, f, PlotData.legend( labels, colors, pp.seriesColor ), pp.legendPos, pp.foreground )
        ret true
    }
}
