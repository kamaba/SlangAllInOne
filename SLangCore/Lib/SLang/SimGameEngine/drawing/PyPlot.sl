# =========================================================================
# PyPlot.sl —— 仿 matplotlib.pyplot 的 SLang 绘图门面（薄转发层）
#
# v2.25 合并：有状态会话核心（figure/plot/scatter/bar/hist/pie/show/渲染/图例/配色）
# 已下沉到引擎侧 StatsPlot.PlotMpl（drawing/Plot.sl），本文件只做两件事：
#   1. 把 plt.* 静态调用转发到 StatsPlot.PlotMpl；
#   2. savefig 的 PNG 编码（依赖 SLangImage，引擎主模块不引用该模块，故留在本文件）。
#
# 对标 matplotlib.pyplot：
#   plot(x, y) / plot(y)          折线
#   scatter(x, y)                 散点
#   bar(labels, values)           柱状
#   hist(values, bins)            直方图（全参数走 StatsPlot.HistParams）
#   pie(values, labels)           饼图（独立面板）
#   title(s) / xlabel(s) / ylabel(s)
#   legend(on) / grid(on)
#   show()                        渲染当前图并在终端输出 ASCII 预览
#   savefig(path)                 渲染并保存为 PNG
#   figure(w, h) / close()        新建/清空当前图
#
# 限制：
#   - 内置 3×5 位图字体仅覆盖 ASCII 大写/数字/少量符号，标签请用英文；
#   - 无头环境无窗口，show() 走 ASCII 预览；位图结果经 savefig 落盘；
#   - 一个当前图（figure），多系列叠加在同一坐标轴上；饼图独占面板。
# =========================================================================

import Std;
import SimGameEngine;
import SLangImage;

@Nickname("plt")
public class PyPlot
{
    # ── 生命周期 ────────────────────────────────────────────
    public static void figure()
    {
        StatsPlot.PlotMpl.figure( PlotLayout.defaultWidth, PlotLayout.defaultHeight )
    }

    public static void figure( Int32 w, Int32 h )
    {
        StatsPlot.PlotMpl.figure( w, h )
    }

    public static void close()
    {
        StatsPlot.PlotMpl.close()
    }

    # ── 标题 / 轴标签 / 图例 / 网格 ──────────────────────────
    public static void title( string s ) { StatsPlot.PlotMpl.title( s ) }

    public static void xlabel( string s ) { StatsPlot.PlotMpl.xlabel( s ) }

    public static void ylabel( string s ) { StatsPlot.PlotMpl.ylabel( s ) }

    public static void legend( bool on ) { StatsPlot.PlotMpl.legend( on ) }

    public static void grid( bool on ) { StatsPlot.PlotMpl.grid( on ) }

    # grid(axis=)：on 开关 + 方向（DrawTypes.GRID_AXIS_BOTH/X/Y）
    public static void grid( bool on, Int32 axis ) { StatsPlot.PlotMpl.grid( on, axis ) }

    public static void gridAxis( Int32 axis ) { StatsPlot.PlotMpl.gridAxis( axis ) }

    # grid(color=, linestyle=, linewidth=)
    public static void gridStyle( Int32 color, Int32 lineType, Int32 lineWidth )
    {
        StatsPlot.PlotMpl.gridStyle( color, lineType, lineWidth )
    }

    # ── 数据录入 ───────────────────────────────────────────

    # 折线：显式 x, y
    public static void plot( List<Float32> xs, List<Float32> ys )
    {
        StatsPlot.PlotMpl.plot( xs, ys )
    }

    # 折线：显式 x, y + 图例标签
    public static void plot( List<Float32> xs, List<Float32> ys, string legend )
    {
        StatsPlot.PlotMpl.plot( xs, ys, legend )
    }

    # 折线：仅给 y，x 取 0..n-1
    public static void plot( List<Float32> ys )
    {
        StatsPlot.PlotMpl.plot( ys )
    }

    # 折线 + marker（DrawTypes.MK_*，对标 matplotlib marker 参数）
    public static void plot( List<Float32> xs, List<Float32> ys, Int32 mk )
    {
        StatsPlot.PlotMpl.plot( xs, ys, mk )
    }

    # 折线 + 图例标签 + marker
    public static void plot( List<Float32> xs, List<Float32> ys, string legend, Int32 mk )
    {
        StatsPlot.PlotMpl.plot( xs, ys, legend, mk )
    }

    # 散点
    public static void scatter( List<Float32> xs, List<Float32> ys )
    {
        StatsPlot.PlotMpl.scatter( xs, ys )
    }

    # 散点 + 图例标签
    public static void scatter( List<Float32> xs, List<Float32> ys, string legend )
    {
        StatsPlot.PlotMpl.scatter( xs, ys, legend )
    }

    # 散点 + marker
    public static void scatter( List<Float32> xs, List<Float32> ys, Int32 mk )
    {
        StatsPlot.PlotMpl.scatter( xs, ys, mk )
    }

    # 散点 + 图例标签 + marker
    public static void scatter( List<Float32> xs, List<Float32> ys, string legend, Int32 mk )
    {
        StatsPlot.PlotMpl.scatter( xs, ys, legend, mk )
    }

    # 散点 + 点大小半径 + 透明度
    public static void scatter( List<Float32> xs, List<Float32> ys, Int32 size, Float32 alpha )
    {
        StatsPlot.PlotMpl.scatter( xs, ys, size, alpha )
    }

    # 散点 + 逐点大小数组 + 逐点颜色数组
    public static void scatter( List<Float32> xs, List<Float32> ys, List<Float32> sizes, List<Int32> colors )
    {
        StatsPlot.PlotMpl.scatter( xs, ys, sizes, colors )
    }

    # 柱状：类目标签 + 数值
    public static void bar( List<string> labels, List<Float32> values )
    {
        StatsPlot.PlotMpl.bar( labels, values )
    }

    # 柱状：类目标签 + 数值 + 图例标签
    public static void bar( List<string> labels, List<Float32> values, string legend )
    {
        StatsPlot.PlotMpl.bar( labels, values, legend )
    }

    # 柱状：仅数值，类目取 0..n-1
    public static void bar( List<Float32> values )
    {
        StatsPlot.PlotMpl.bar( values )
    }

    # 直方图：等宽分箱计数（bins<=0 取 10）
    public static void hist( List<Float32> values, Int32 bins )
    {
        StatsPlot.PlotMpl.hist( values, bins )
    }

    # 直方图 + 图例标签
    public static void hist( List<Float32> values, Int32 bins, string legend )
    {
        StatsPlot.PlotMpl.hist( values, bins, legend )
    }

    # 直方图 + 显式颜色
    public static void hist( List<Float32> values, Int32 bins, Int32 color )
    {
        StatsPlot.PlotMpl.hist( values, bins, color )
    }

    # 新建直方图参数对象（bins/range/density/weights/cumulative/bottom/
    # histtype/align/orientation/rwidth/log/color/label/stacked/alpha）
    public static StatsPlot.HistParams histParams()
    {
        ret StatsPlot.HistParams()
    }

    # 直方图 + 全参数对象（对标 matplotlib.pyplot.hist 的关键字参数）
    public static void hist( List<Float32> values, StatsPlot.HistParams p )
    {
        StatsPlot.PlotMpl.hist( values, p )
    }

    # 直方图：显式 bins 覆盖参数对象里的 bins
    public static void hist( List<Float32> values, Int32 bins, StatsPlot.HistParams p )
    {
        StatsPlot.PlotMpl.hist( values, bins, p )
    }

    # 饼图：数值 + 类目标签（独立面板）
    public static void pie( List<Float32> values, List<string> labels )
    {
        StatsPlot.PlotMpl.pie( values, labels )
    }

    # ── DataFrame 直录（doc/27 P3；CSV → df → 图的 plt 门面）──
    public static void plotDf( StatsPlot.DataFrame df, string xCol, string yCol, string legend )
    {
        StatsPlot.PlotMpl.plotDf( df, xCol, yCol, legend )
    }

    public static void plotDfAll( StatsPlot.DataFrame df )
    {
        StatsPlot.PlotMpl.plotDfAll( df )
    }

    public static void barDf( StatsPlot.DataFrame df )
    {
        StatsPlot.PlotMpl.barDf( df )
    }

    public static void barDf( StatsPlot.DataFrame df, bool stacked )
    {
        StatsPlot.PlotMpl.barDf( df, stacked )
    }

    public static void histDf( StatsPlot.DataFrame df, Int32 bins )
    {
        StatsPlot.PlotMpl.histDf( df, bins )
    }

    public static StatsPlot.PlotCanvas boxplotDf( StatsPlot.DataFrame df )
    {
        ret StatsPlot.PlotMpl.boxplotDf( df )
    }

    public static void pieDf( StatsPlot.DataFrame df, string colName )
    {
        StatsPlot.PlotMpl.pieDf( df, colName )
    }

    # ── 渲染 ───────────────────────────────────────────────

    # 渲染当前图，返回画布（饼图复用 StatsPlot.Plot.pie 的独立画布）
    public static StatsPlot.PlotCanvas show()
    {
        ret StatsPlot.PlotMpl.show()
    }

    # 渲染并保存为 PNG（按扩展名推断格式；这里固定 PNG）
    public static bool savefig( string path )
    {
        ret PyPlot.savefigCanvas( StatsPlot.PlotMpl.render(), path )
    }

    # 保存任意 PlotCanvas 为 PNG（箱线图等非 plt 会话画布也走这里）
    public static bool savefigCanvas( StatsPlot.PlotCanvas c, string path )
    {
        if c == null
        {
            ret false
        }
        Int32 w = c.width()
        Int32 h = c.height()
        Array<UInt8> rgba = Array<UInt8>( w * h * 4 )
        Int32 y = 0
        while y < h
        {
            Int32 x = 0
            while x < w
            {
                Int32 col = c.pixelAt( x, y )
                Int32 idx = ( y * w + x ) * 4
                rgba[ idx ] = DrawTypes.redOf( col )
                rgba[ idx + 1 ] = DrawTypes.greenOf( col )
                rgba[ idx + 2 ] = DrawTypes.blueOf( col )
                rgba[ idx + 3 ] = 255
                x = x + 1
            }
            y = y + 1
        }
        Image.ImageBuffer b = Image.ImageBuffer.fromBytes( rgba, w, h, Image.EPixelFormat.Rgba8 )
        if b == null
        {
            ret false
        }
        ret Image.ImageIO.save( b, path, Image.EImageFormat.Png, 100 )
    }
}
