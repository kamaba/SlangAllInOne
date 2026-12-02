# =========================================================================
# Stats/Plot.sl —— 六种图表工厂（R base 图形族，纯静态函数；画布 720×480 软光栅）
#
# 用法见 doc/02-Usage.md §4；实现说明见 doc/01-Design.md §5.5/D4/D5。
# 图表：barplot（柱状）/ lineplot / lineplotXY（折线）/ scatter（散点+拟合线）
#       / histogram（直方图）/ pie（饼图+图例）/ boxplot（箱线图）
#
# v2.24 分层：本类只做「选布局 → PlotData 汇总 → 调 ChartParts 小件」，
# 不再有坐标 / 分箱 / 五数 / 光栅代码（分别见 PlotData / ChartParts / DrawRaster）。
# 布局常量：边距 left=56 right=14 top=30 bottom=34，刻度 5 档，R 风格类目轴
#（只画 y 刻度，x 轴标类目不标数值）。
#
# v2.25 合并：同文件内的 PlotMpl 承载仿 matplotlib 的有状态会话核心（多系列叠加、
# 一次性渲染、mpl 配色循环、图例/网格/标题/轴标签）；PyPlot.sl 门面（@Nickname plt）
# 全部静态转发到 PlotMpl，自身只留 savefig 的 SLangImage PNG 编码。两套图表实现只写一份。
# =========================================================================

import Core;
import Std;
import Math;

namespace StatsPlot
{
    public class Plot
    {
        # ── 布局常量 ───────────────────────────────────────
        static Int32 W = PlotLayout.defaultWidth
        static Int32 H = PlotLayout.defaultHeight
        static Int32 ML = 56
        static Int32 MR = 14
        static Int32 MT = 30
        static Int32 MB = 34

        # ── 数值标签格式：与 DrawChart / RDataChart 共用 DrawMath ──
        public static string fmtNum( Float32 v )
        {
            ret DrawMath.format( v )
        }

        # ── 内部：空白画布 / 布局 / R 风格坐标轴 ────────────
        static PlotCanvas blank()
        {
            ret PlotCanvas.create( Plot.W, Plot.H )
        }

        static PlotLayout area()
        {
            ret PlotData.layout( Plot.W, Plot.H, Plot.ML, Plot.MT, Plot.MR, Plot.MB, 16 )
        }

        # R 风格坐标轴：底轴 + 左轴 + 5 档 y 刻度值；无 x 数值刻度
        static PlotFrame axes( PlotCanvas c, AxisRange yr )
        {
            ret ChartParts.frame( c, Plot.area(), AxisRange.create( 0.0f, 1.0f ), yr, 5, false, false )
        }

        static void title( PlotCanvas c, string title )
        {
            ChartParts.title( c, Plot.area(), title, DrawTypes.black() )
        }

        # ── 柱状图（R barplot）──────────────────────────────
        public static PlotCanvas barplot( List<Float32> values )
        {
            ret Plot.barplot( values, null, "" )
        }

        public static PlotCanvas barplot( List<Float32> values, List<string> labels, string title )
        {
            PlotCanvas c = Plot.blank()
            Int32 n = 0
            if values != null
            {
                n = values.length
            }
            if n == 0
            {
                ret c
            }
            PlotFrame f = Plot.axes( c, PlotData.zeroRange( values ) )
            ChartParts.bars( c, f, values, labels, -1, 0.6f, true, true, DrawTypes.black() )
            Plot.title( c, title )
            ret c
        }

        # ── 折线图（R plot type="l"）────────────────────────
        public static PlotCanvas lineplot( List<Float32> values, string title )
        {
            Int32 n = 0
            if values != null
            {
                n = values.length
            }
            ret Plot.lineplotXY( PlotData.indexSeq( n ), values, title )
        }

        public static PlotCanvas lineplotXY( List<Float32> xs, List<Float32> ys, string title )
        {
            PlotCanvas c = Plot.blank()
            Int32 n = PlotData.pairCount( xs, ys )
            if n == 0
            {
                ret c
            }
            PlotFrame f = ChartParts.frame( c, Plot.area(), PlotData.dataRange( xs, 0.05f ), PlotData.dataRange( ys, 0.05f ), 5, false, false )
            ChartParts.lineSeries( c, f, xs, ys, n, DrawTypes.LTY_SOLID, 1, DrawTypes.black(), 2, DrawTypes.palette( 1 ) )
            Plot.title( c, title )
            ret c
        }

        # ── 散点图 + 最小二乘拟合线（R plot + abline(lm(y~x))）──
        public static PlotCanvas scatter( List<Float32> xs, List<Float32> ys, string title )
        {
            PlotCanvas c = Plot.blank()
            Int32 n = PlotData.pairCount( xs, ys )
            if n == 0
            {
                ret c
            }
            PlotFrame f = ChartParts.frame( c, Plot.area(), PlotData.dataRange( xs, 0.05f ), PlotData.dataRange( ys, 0.05f ), 5, false, false )
            ChartParts.pointSeries( c, f, xs, ys, n, DrawTypes.PCH_SQUARE, 1, DrawTypes.black() )
            ChartParts.fitLine( c, f, xs, ys, DrawTypes.LTY_SOLID, 1, DrawTypes.rgb( 220, 0, 0 ) )
            Plot.title( c, title )
            ret c
        }

        # ── 直方图（R hist；bins<=0 自动 Sturges；柱数≤6 时标区间起点）──
        public static PlotCanvas histogram( List<Float32> values, Int32 bins, string title )
        {
            bool withLabels = bins > 0 && bins <= 6
            HistData h = PlotData.hist( values, bins, 64, 2, withLabels )
            ret Plot.barplot( h.counts, h.labels, title )
        }

        # ── 饼图（R pie；切片顺时针自 12 点方向，右侧图例）───
        public static PlotCanvas pie( List<Float32> values, List<string> labels, string title )
        {
            PlotCanvas c = Plot.blank()
            Int32 n = 0
            if values != null
            {
                n = values.length
            }
            if n == 0 || MathStatsF.sum( values ) <= 0.0f
            {
                ret c
            }
            PieData d = PlotData.pie( values, labels, Plot.area() )
            ChartParts.pie( c, d, DrawTypes.black() )
            # 图例（右列：色块 + 标签 + 百分比）
            List<string> texts = List<string>()
            List<Int32> cols = List<Int32>()
            Int32 i = 0
            while i < n
            {
                string txt = ""
                if labels != null && i < labels.length
                {
                    txt = labels._getItem_( i )
                }
                if txt.length > 0 { txt = txt + " " }
                txt = txt + Plot.fmtNum( values._getItem_( i ) / d.total * 100.0f ) + "%"
                texts.add( txt )
                cols.add( DrawTypes.palette( i ) )
                i = i + 1
            }
            ChartParts.legendAt( c, d.legendX, d.legendY, PlotData.legend( texts, cols, DrawTypes.black() ), DrawTypes.black() )
            Plot.title( c, title )
            ret c
        }

        # ── 箱线图（R boxplot；每组一箱：须线 min~max + 箱 Q1~Q3 + 中位线）──
        # 跨模块调用限制（嵌套泛型不可作为模块引用边界参数）：组数据以
        # 扁平向量 + 分组计数传入（flat = 各组数据顺序拼接，sizes[i] = 第 i 组长度）
        public static PlotCanvas boxplot( List<Float32> flat, List<Int32> sizes, List<string> labels, string title )
        {
            PlotCanvas c = Plot.blank()
            BoxData d = PlotData.boxplot( flat, sizes, labels )
            if d.groups.length == 0
            {
                ret c
            }
            PlotFrame f = Plot.axes( c, d.y )
            ChartParts.boxplot( c, f, d, DrawTypes.black(), DrawTypes.rgb( 200, 0, 0 ) )
            Plot.title( c, title )
            ret c
        }
    }

    # ── mpl 状态机核心（v2.25 合并）──────────────────────────
    # 仿 matplotlib.pyplot 的有状态会话：多系列叠加在同一坐标轴上，show/savefig 时一次性
    # 渲染。外部门面 PyPlot.sl（@Nickname plt）全部静态转发至此；本类不依赖 SLangImage，
    # PNG 落盘编码留在门面侧。饼图独占面板，复用上面的 Plot.pie。
    public class PlotSeries
    {
        string kind = "line"            # line / scatter / bar / hist / pie
        List<Float32> xs = null
        List<Float32> ys = null
        List<string> labels = null
        Int32 color = 0
        string legendLabel = ""
        Int32 marker = DrawTypes.MK_CIRCLE
        # scatter：marker 半径 / 透明度 / 逐点大小 / 逐点颜色（后两者可空）
        Int32 size = 3
        Float32 alpha = 1.0f
        List<Float32> sizes = null
        List<Int32> colors = null
    }

    public class PlotMpl
    {
        static PlotCanvas _c = null
        static List<PlotSeries> _series = null
        static string _title = ""
        static string _xlabel = ""
        static string _ylabel = ""
        static bool _grid = false
        static Int32 _gridAxis = DrawTypes.GRID_AXIS_BOTH
        static Int32 _gridColor = DrawTypes.rgb( 228, 228, 228 )
        static Int32 _gridLineType = DrawTypes.LTY_SOLID
        static Int32 _gridLineWidth = 1
        static bool _legend = false
        static Int32 _w = PlotLayout.defaultWidth
        static Int32 _h = PlotLayout.defaultHeight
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

        # ── 生命周期 ────────────────────────────────────────
        public static void figure( Int32 w, Int32 h )
        {
            if PlotMpl._c != null
            {
                PlotMpl._c.free()
            }
            PlotMpl._w = w
            PlotMpl._h = h
            PlotMpl._c = PlotCanvas.create( w, h )
            PlotMpl._series = List<PlotSeries>()
            PlotMpl._title = ""
            PlotMpl._xlabel = ""
            PlotMpl._ylabel = ""
            PlotMpl._grid = false
            PlotMpl._gridAxis = DrawTypes.GRID_AXIS_BOTH
            PlotMpl._gridColor = DrawTypes.rgb( 228, 228, 228 )
            PlotMpl._gridLineType = DrawTypes.LTY_SOLID
            PlotMpl._gridLineWidth = 1
            PlotMpl._legend = false
            PlotMpl._colorIdx = 0
        }

        # 清空并释放当前图
        public static void close()
        {
            if PlotMpl._c != null
            {
                PlotMpl._c.free()
                PlotMpl._c = null
            }
            PlotMpl._series = null
        }

        # ── 标题 / 轴标签 / 图例 / 网格 ──────────────────────
        public static void title( string s ) { PlotMpl._title = s }

        public static void xlabel( string s ) { PlotMpl._xlabel = s }

        public static void ylabel( string s ) { PlotMpl._ylabel = s }

        public static void legend( bool on ) { PlotMpl._legend = on }

        public static void grid( bool on ) { PlotMpl._grid = on }

        # grid(axis=)：on 开关 + 方向（GRID_AXIS_BOTH/X/Y）
        public static void grid( bool on, Int32 axis )
        {
            PlotMpl._grid = on
            PlotMpl.gridAxis( axis )
        }

        public static void gridAxis( Int32 axis )
        {
            if axis >= DrawTypes.GRID_AXIS_BOTH && axis <= DrawTypes.GRID_AXIS_Y
            {
                PlotMpl._gridAxis = axis
            }
        }

        # grid(color=, linestyle=, linewidth=)
        public static void gridStyle( Int32 color, Int32 lineType, Int32 lineWidth )
        {
            PlotMpl._gridColor = color
            if lineType >= DrawTypes.LTY_SOLID && lineType <= DrawTypes.LTY_DASHDOT
            {
                PlotMpl._gridLineType = lineType
            }
            if lineWidth >= 1 && lineWidth <= 8
            {
                PlotMpl._gridLineWidth = lineWidth
            }
        }

        # ── 数据录入 ─────────────────────────────────────────

        # 折线：显式 x, y
        public static void plot( List<Float32> xs, List<Float32> ys )
        {
            PlotMpl._add( "line", xs, ys, null, "" )
        }

        # 折线：显式 x, y + 图例标签
        public static void plot( List<Float32> xs, List<Float32> ys, string legend )
        {
            PlotMpl._add( "line", xs, ys, null, legend )
        }

        # 折线：仅给 y，x 取 0..n-1
        public static void plot( List<Float32> ys )
        {
            PlotMpl.plot( PlotData.indexSeq( ys.length ), ys )
        }

        # 折线 + marker（DrawTypes.MK_*，对标 matplotlib marker 参数）
        public static void plot( List<Float32> xs, List<Float32> ys, Int32 mk )
        {
            PlotMpl._add( "line", xs, ys, null, "", mk )
        }

        # 折线 + 图例标签 + marker
        public static void plot( List<Float32> xs, List<Float32> ys, string legend, Int32 mk )
        {
            PlotMpl._add( "line", xs, ys, null, legend, mk )
        }

        # 散点
        public static void scatter( List<Float32> xs, List<Float32> ys )
        {
            PlotMpl._add( "scatter", xs, ys, null, "" )
        }

        # 散点 + 图例标签
        public static void scatter( List<Float32> xs, List<Float32> ys, string legend )
        {
            PlotMpl._add( "scatter", xs, ys, null, legend )
        }

        # 散点 + marker
        public static void scatter( List<Float32> xs, List<Float32> ys, Int32 mk )
        {
            PlotMpl._add( "scatter", xs, ys, null, "", mk )
        }

        # 散点 + 图例标签 + marker
        public static void scatter( List<Float32> xs, List<Float32> ys, string legend, Int32 mk )
        {
            PlotMpl._add( "scatter", xs, ys, null, legend, mk )
        }

        # 散点 + 点大小半径 + 透明度
        public static void scatter( List<Float32> xs, List<Float32> ys, Int32 size, Float32 alpha )
        {
            PlotMpl._add( "scatter", xs, ys, null, "", DrawTypes.MK_CIRCLE, size, alpha, null, null )
        }

        # 散点 + 逐点大小数组 + 逐点颜色数组
        public static void scatter( List<Float32> xs, List<Float32> ys, List<Float32> sizes, List<Int32> colors )
        {
            PlotMpl._add( "scatter", xs, ys, null, "", DrawTypes.MK_CIRCLE, 3, 1.0f, sizes, colors )
        }

        # 柱状：类目标签 + 数值
        public static void bar( List<string> labels, List<Float32> values )
        {
            PlotMpl._add( "bar", null, values, labels, "" )
        }

        # 柱状：类目标签 + 数值 + 图例标签
        public static void bar( List<string> labels, List<Float32> values, string legend )
        {
            PlotMpl._add( "bar", null, values, labels, legend )
        }

        # 柱状：仅数值，类目取 0..n-1
        public static void bar( List<Float32> values )
        {
            PlotMpl._add( "bar", null, values, null, "" )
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
            PlotMpl._add( "hist", PlotData.indexSeq( h.counts.length ), h.counts, null, "" )
        }

        # 饼图：数值 + 类目标签（独立面板）
        public static void pie( List<Float32> values, List<string> labels )
        {
            PlotMpl._add( "pie", null, values, labels, "" )
        }

        static void _add( string kind, List<Float32> xs, List<Float32> ys, List<string> labels, string legendLabel )
        {
            PlotMpl._add( kind, xs, ys, labels, legendLabel, DrawTypes.MK_CIRCLE )
        }

        static void _add( string kind, List<Float32> xs, List<Float32> ys, List<string> labels, string legendLabel, Int32 mk )
        {
            PlotMpl._add( kind, xs, ys, labels, legendLabel, mk, 3, 1.0f, null, null )
        }

        static void _add( string kind, List<Float32> xs, List<Float32> ys, List<string> labels, string legendLabel, Int32 mk, Int32 size, Float32 alpha, List<Float32> sizes, List<Int32> colors )
        {
            if PlotMpl._series == null
            {
                PlotMpl.figure( PlotLayout.defaultWidth, PlotLayout.defaultHeight )
            }
            PlotSeries s = PlotSeries()
            s.kind = kind
            s.xs = xs
            s.ys = ys
            s.labels = labels
            s.color = PlotMpl._palette( PlotMpl._colorIdx )
            s.legendLabel = legendLabel
            s.marker = mk
            s.size = size
            s.alpha = alpha
            s.sizes = sizes
            s.colors = colors
            PlotMpl._series.add( s )
            PlotMpl._colorIdx = PlotMpl._colorIdx + 1
        }

        # 是否存在柱 / 直方图系列（决定 y 轴零基 + x 轴按类目）
        static bool hasBars()
        {
            Int32 i = 0
            while i < PlotMpl._series.length
            {
                string k = PlotMpl._series._getItem_( i ).kind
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
            while i < PlotMpl._series.length
            {
                PlotSeries s = PlotMpl._series._getItem_( i )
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

        # ── 渲染 ─────────────────────────────────────────────

        # 渲染当前图，返回画布（饼图复用 Plot.pie 的独立画布）
        public static PlotCanvas show()
        {
            PlotCanvas c = PlotMpl.render()
            if c == null
            {
                ret null
            }
            Console.println( PlotIo.ascii( c ) )
            ret c
        }

        # 渲染当前图并返回画布（供门面 savefig 编码落盘；不打印 ASCII）
        public static PlotCanvas render()
        {
            ret PlotMpl._render()
        }

        # 渲染：汇总范围 → 网格 / 轴 → 各系列 → 标题 / 轴标签 / 图例
        static PlotCanvas _render()
        {
            if PlotMpl._series == null || PlotMpl._series.length == 0
            {
                ret null
            }
            PlotSeries s0 = PlotMpl._series._getItem_( 0 )

            # 饼图独占面板
            if s0.kind == "pie"
            {
                ret Plot.pie( s0.ys, s0.labels, PlotMpl._title )
            }

            if PlotMpl._c == null
            {
                PlotMpl._c = PlotCanvas.create( PlotMpl._w, PlotMpl._h )
            }
            PlotCanvas c = PlotMpl._c
            Int32 black = DrawTypes.black()

            # 汇总：柱 / 直方图 → y 轴零基，x 轴为类目位置（只标类目，不标数值）
            bool categoryX = PlotMpl.hasBars()
            PlotLayout area = PlotData.layout( PlotMpl._w, PlotMpl._h, PlotMpl.ML, PlotMpl.MT, PlotMpl.MR, PlotMpl.MB, 16 )
            PlotFrame f = ChartParts.frame( c, area, PlotData.seriesRange( PlotMpl.collect( true ), false ), PlotData.seriesRange( PlotMpl.collect( false ), categoryX ), 5, true, !categoryX )

            if PlotMpl._grid
            {
                Int32 gAxis = PlotMpl._gridAxis
                if categoryX && gAxis == DrawTypes.GRID_AXIS_BOTH
                {
                    gAxis = DrawTypes.GRID_AXIS_Y
                }
                ChartParts.grid( c, f, 5, PlotMpl._gridColor, gAxis, PlotMpl._gridLineType, PlotMpl._gridLineWidth )
            }

            Int32 si = 0
            while si < PlotMpl._series.length
            {
                PlotMpl._drawSeries( c, f, PlotMpl._series._getItem_( si ) )
                si = si + 1
            }

            ChartParts.title( c, area, PlotMpl._title, black )
            ChartParts.axisLabels( c, f, PlotMpl._xlabel, PlotMpl._ylabel, black, PlotMpl._h )

            # 图例（右上；只列有标签的系列）
            if PlotMpl._legend
            {
                List<string> texts = List<string>()
                List<Int32> cols = List<Int32>()
                si = 0
                while si < PlotMpl._series.length
                {
                    PlotSeries s = PlotMpl._series._getItem_( si )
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

        # 单系列 → 小件：bar/hist 走 bars；line 走 lineSeries（节点 r=2）；scatter 走 markerSeries（r=3）
        static void _drawSeries( PlotCanvas c, PlotFrame f, PlotSeries s )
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
                ChartParts.lineSeries( c, f, xs, s.ys, m, DrawTypes.LTY_SOLID, 1, s.color, 0, s.color )
                ChartParts.markerSeries( c, f, xs, s.ys, m, s.marker, 2, s.color )
                ret
            }

            if s.kind == "scatter"
            {
                ChartParts.markerSeries( c, f, xs, s.ys, m, s.marker, s.size, s.color, s.sizes, s.colors, s.alpha )
            }
        }
    }
}
