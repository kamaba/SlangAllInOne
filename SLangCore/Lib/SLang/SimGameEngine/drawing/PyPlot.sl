# =========================================================================
# PyPlot.sl —— 仿 matplotlib.pyplot 的 SLang 绘图封装（无头软光栅）
#
# 对标 Runoob Matplotlib Pyplot：
#   plot(x, y) / plot(y)          折线
#   scatter(x, y)                 散点
#   bar(labels, values)           柱状
#   hist(values, bins)            直方图
#   pie(values, labels)           饼图（独立面板，复用 StatsPlot.Plot.pie）
#   title(s) / xlabel(s) / ylabel(s)
#   legend(on) / grid(on)
#   show()                        渲染当前图并在终端输出 ASCII 预览
#   savefig(path)                 渲染并保存为 PNG
#   figure(w, h) / close()        新建/清空当前图
#
# 依赖（跨模块消费 SimGameEngine）：StatsPlot.PlotCanvas（软光栅画布）、
#   PlotData（范围 / 直方图汇总）、ChartParts（网格 / 轴 / 柱 / 折线 / 点 / 图例小件）、
#   StatsPlot.Plot.pie（饼图）、StatsPlot.PlotIo.ascii（终端预览）；
#   SLangImage 的 ImageBuffer / ImageIO（PNG 落盘）。
# v2.24：删掉自带的 min/max/格式化/分箱/坐标映射/轴与柱绘制，全部走引擎公共层；
#   本类只剩「当前图状态 + matplotlib 配色 + 把系列翻译成小件调用」。
#
# 限制：
#   - 内置 3×5 位图字体仅覆盖 ASCII 大写/数字/少量符号，标签请用英文；
#   - 无头环境无窗口，show() 走 ASCII 预览；位图结果经 savefig 落盘；
#   - 一个当前图（figure），多系列叠加在同一坐标轴上；饼图独占面板。
# =========================================================================

import Std;
import SimGameEngine;
import SLangImage;
import Math;

# 单条图系列（内部记录；不在用户侧构造）
public class PlotSeries
{
    string kind = "line"            # line / scatter / bar / hist / pie
    List<Float32> xs = null
    List<Float32> ys = null
    List<string> labels = null
    Int32 color = 0
    string legendLabel = ""
}

@Nickname("plt")
public class PyPlot
{
    # ── 画布与布局常量 ────────────────────────────────────
    static StatsPlot.PlotCanvas _c = null
    static List<PlotSeries> _series = null
    static string _title = ""
    static string _xlabel = ""
    static string _ylabel = ""
    static bool _grid = false
    static bool _legend = false
    static Int32 _w = 720
    static Int32 _h = 480
    static Int32 _colorIdx = 0

    static Int32 ML = 56
    static Int32 MR = 16
    static Int32 MT = 34
    static Int32 MB = 44

    # matplotlib 默认 8 色循环
    static Int32 _palette( Int32 i )
    {
        Int32 k = i % 8
        if k == 0 { ret DrawTypes.rgb( 31, 119, 180 ) }
        if k == 1 { ret DrawTypes.rgb( 255, 127, 14 ) }
        if k == 2 { ret DrawTypes.rgb( 44, 160, 44 ) }
        if k == 3 { ret DrawTypes.rgb( 214, 39, 40 ) }
        if k == 4 { ret DrawTypes.rgb( 148, 103, 189 ) }
        if k == 5 { ret DrawTypes.rgb( 140, 86, 75 ) }
        if k == 6 { ret DrawTypes.rgb( 227, 119, 194 ) }
        ret DrawTypes.rgb( 127, 127, 127 )
    }

    # ── 生命周期 ────────────────────────────────────────────

    # 新建一张空图（默认 720×480）
    public static void figure()
    {
        PyPlot.figure( 720, 480 )
    }

    public static void figure( Int32 w, Int32 h )
    {
        if PyPlot._c != null
        {
            PyPlot._c.free()
        }
        PyPlot._w = w
        PyPlot._h = h
        PyPlot._c = StatsPlot.PlotCanvas.create( w, h )
        PyPlot._series = List<PlotSeries>()
        PyPlot._title = ""
        PyPlot._xlabel = ""
        PyPlot._ylabel = ""
        PyPlot._grid = false
        PyPlot._legend = false
        PyPlot._colorIdx = 0
    }

    # 清空并释放当前图
    public static void close()
    {
        if PyPlot._c != null
        {
            PyPlot._c.free()
            PyPlot._c = null
        }
        PyPlot._series = null
    }

    # ── 标题 / 轴标签 / 图例 / 网格 ────────────────────────

    public static void title( string s )
    {
        PyPlot._title = s
    }

    public static void xlabel( string s )
    {
        PyPlot._xlabel = s
    }

    public static void ylabel( string s )
    {
        PyPlot._ylabel = s
    }

    public static void legend( bool on )
    {
        PyPlot._legend = on
    }

    public static void grid( bool on )
    {
        PyPlot._grid = on
    }

    # ── 数据录入 ────────────────────────────────────────────

    # 折线：显式 x, y
    public static void plot( List<Float32> xs, List<Float32> ys )
    {
        PyPlot._add( "line", xs, ys, null, "" )
    }

    # 折线：显式 x, y + 图例标签
    public static void plot( List<Float32> xs, List<Float32> ys, string legend )
    {
        PyPlot._add( "line", xs, ys, null, legend )
    }

    # 折线：仅给 y，x 取 0..n-1
    public static void plot( List<Float32> ys )
    {
        PyPlot.plot( PlotData.indexSeq( ys.length ), ys )
    }

    # 散点
    public static void scatter( List<Float32> xs, List<Float32> ys )
    {
        PyPlot._add( "scatter", xs, ys, null, "" )
    }

    # 散点 + 图例标签
    public static void scatter( List<Float32> xs, List<Float32> ys, string legend )
    {
        PyPlot._add( "scatter", xs, ys, null, legend )
    }

    # 柱状：类目标签 + 数值
    public static void bar( List<string> labels, List<Float32> values )
    {
        PyPlot._add( "bar", null, values, labels, "" )
    }

    # 柱状：类目标签 + 数值 + 图例标签
    public static void bar( List<string> labels, List<Float32> values, string legend )
    {
        PyPlot._add( "bar", null, values, labels, legend )
    }

    # 柱状：仅数值，类目取 0..n-1
    public static void bar( List<Float32> values )
    {
        PyPlot._add( "bar", null, values, null, "" )
    }

    # 直方图：等宽分箱计数（bins<=0 取 10）
    public static void hist( List<Float32> values, Int32 bins )
    {
        Int32 k = bins
        if k <= 0
        {
            k = 10
        }
        HistData h = PlotData.hist( values, k, 64, 0, false )
        PyPlot._add( "hist", PlotData.indexSeq( h.counts.length ), h.counts, null, "" )
    }

    # 饼图：数值 + 类目标签（独立面板）
    public static void pie( List<Float32> values, List<string> labels )
    {
        PyPlot._add( "pie", null, values, labels, "" )
    }

    static void _add( string kind, List<Float32> xs, List<Float32> ys, List<string> labels, string legendLabel )
    {
        if PyPlot._series == null
        {
            PyPlot.figure()
        }
        PlotSeries s = PlotSeries()
        s.kind = kind
        s.xs = xs
        s.ys = ys
        s.labels = labels
        s.color = PyPlot._palette( PyPlot._colorIdx )
        s.legendLabel = legendLabel
        PyPlot._series.add( s )
        PyPlot._colorIdx = PyPlot._colorIdx + 1
    }

    # 是否存在柱 / 直方图系列（决定 y 轴零基 + x 轴按类目）
    static bool hasBars()
    {
        Int32 i = 0
        while i < PyPlot._series.length
        {
            string k = PyPlot._series._getItem_( i ).kind
            if k == "bar" || k == "hist"
            {
                ret true
            }
            i = i + 1
        }
        ret false
    }

    # 汇总所有系列的 x 或 y 取值
    static List<Float32> collect( bool useX )
    {
        List<Float32> all = List<Float32>()
        Int32 i = 0
        while i < PyPlot._series.length
        {
            PlotSeries s = PyPlot._series._getItem_( i )
            List<Float32> src = s.ys
            if useX { src = s.xs }
            if src != null
            {
                Int32 j = 0
                while j < src.length
                {
                    all.add( src._getItem_( j ) )
                    j = j + 1
                }
            }
            i = i + 1
        }
        ret all
    }

    # ── 渲染 ───────────────────────────────────────────────

    # 渲染当前图，返回画布（饼图复用 StatsPlot.Plot.pie 的独立画布）
    public static StatsPlot.PlotCanvas show()
    {
        StatsPlot.PlotCanvas c = PyPlot._render()
        if c == null
        {
            ret null
        }
        Console.println( StatsPlot.PlotIo.ascii( c ) )
        ret c
    }

    # 渲染并保存为 PNG（按扩展名推断格式；这里固定 PNG）
    public static bool savefig( string path )
    {
        StatsPlot.PlotCanvas c = PyPlot._render()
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

    # 渲染：汇总范围 → 网格 / 轴 → 各系列 → 标题 / 轴标签 / 图例
    static StatsPlot.PlotCanvas _render()
    {
        if PyPlot._series == null || PyPlot._series.length == 0
        {
            ret null
        }
        PlotSeries s0 = PyPlot._series._getItem_( 0 )

        # 饼图独占面板
        if s0.kind == "pie"
        {
            ret StatsPlot.Plot.pie( s0.ys, s0.labels, PyPlot._title )
        }

        if PyPlot._c == null
        {
            PyPlot._c = StatsPlot.PlotCanvas.create( PyPlot._w, PyPlot._h )
        }
        StatsPlot.PlotCanvas c = PyPlot._c
        Int32 black = DrawTypes.black()

        # 汇总：柱 / 直方图 → y 轴零基，x 轴为类目位置（只标类目，不标数值）
        bool categoryX = PyPlot.hasBars()
        PlotLayout area = PlotData.layout( PyPlot._w, PyPlot._h, PyPlot.ML, PyPlot.MT, PyPlot.MR, PyPlot.MB, 16 )
        PlotFrame f = PlotFrame.create( area, PlotData.seriesRange( PyPlot.collect( true ), false ), PlotData.seriesRange( PyPlot.collect( false ), categoryX ) )

        if PyPlot._grid
        {
            ChartParts.grid( c, f, 5, DrawTypes.rgb( 228, 228, 228 ), true )
        }
        ChartParts.axes( c, f, 5, black, 4, true, !categoryX )

        Int32 si = 0
        while si < PyPlot._series.length
        {
            PyPlot._drawSeries( c, f, PyPlot._series._getItem_( si ) )
            si = si + 1
        }

        ChartParts.title( c, area, PyPlot._title, black )
        ChartParts.axisLabels( c, f, PyPlot._xlabel, PyPlot._ylabel, black, PyPlot._h )

        # 图例（右上；只列有标签的系列）
        if PyPlot._legend
        {
            List<string> texts = List<string>()
            List<Int32> cols = List<Int32>()
            si = 0
            while si < PyPlot._series.length
            {
                PlotSeries s = PyPlot._series._getItem_( si )
                if s.legendLabel != null && s.legendLabel.length > 0
                {
                    texts.add( s.legendLabel )
                    cols.add( s.color )
                }
                si = si + 1
            }
            ChartParts.legend( c, f, PlotData.legend( texts, cols, black ), DrawTypes.LEGEND_TOPRIGHT, black )
        }

        ret c
    }

    # 单系列 → 小件：bar/hist 走 bars；line 走 lineSeries（节点 r=2）；scatter 走 dotSeries（r=3）
    static void _drawSeries( StatsPlot.PlotCanvas c, PlotFrame f, PlotSeries s )
    {
        Int32 n = 0
        if s.ys != null { n = s.ys.length }
        if n == 0 { ret }

        if s.kind == "bar" || s.kind == "hist"
        {
            ChartParts.bars( c, f, s.ys, s.labels, s.color, 0.6f, false, true, DrawTypes.black() )
            ret
        }

        List<Float32> xs = s.xs
        if xs == null
        {
            xs = PlotData.indexSeq( n )
        }
        Int32 m = PlotData.pairCount( xs, s.ys )

        if s.kind == "line"
        {
            ChartParts.lineSeries( c, f, xs, s.ys, m, DrawTypes.LTY_SOLID, 1, s.color, 2, s.color )
            ret
        }

        if s.kind == "scatter"
        {
            ChartParts.dotSeries( c, f, xs, s.ys, m, 3, s.color )
        }
    }
}
