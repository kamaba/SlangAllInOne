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

    # 直方图参数对象：对标 matplotlib.pyplot.hist(x, bins, range, density, weights,
    # cumulative, bottom, histtype, align, orientation, rwidth, log, color, label,
    # stacked, **kwargs)。SLang 无关键字参数，字段名沿用 matplotlib 语义，取默认值即
    # 等价旧调用；**kwargs 里目前只接 alpha，其余见文档“尚未实现”部分。
    public class HistParams
    {
        public Int32 bins = 10                                      # bins：箱数，<=0 取 10，>64 截断到 64
        public bool hasRange = false                                # range：false 用数据 min..max
        public Float32 rangeLo = 0.0f
        public Float32 rangeHi = 0.0f
        public bool density = false                                 # density：归一化到概率密度
        public List<Float32> weights = null                         # weights：逐点权重，null/长度不足回退 1
        public bool cumulative = false                              # cumulative：从左向右累积（含 density）
        public Float32 bottom = 0.0f                                # bottom：柱底基线
        public Int32 histType = DrawTypes.HIST_BAR                   # histtype：DrawTypes.HIST_*
        public Int32 align = DrawTypes.HIST_ALIGN_MID                # align：DrawTypes.HIST_ALIGN_*
        public Int32 orientation = DrawTypes.HIST_VERTICAL           # orientation：DrawTypes.HIST_*
        public Float32 rwidth = 0.6f                                # rwidth：柱宽占箱距比例，<=0 取 0.6
        public bool log = false                                     # log：频数按 log10(1+v) 缩放
        public Int32 color = -1                                     # color：-1 走 mpl 配色循环
        public string legendText = ""                               # label：图例文字（需 plt.legend(true)）
        public bool stacked = false                                 # stacked：同箱多系列向上堆叠
        public Float32 alpha = 1.0f                                 # alpha：0..1，白底混合近似

        public void setBins( Int32 n ) { this.bins = n }

        public void setRange( Float32 lo, Float32 hi )
        {
            this.hasRange = true
            this.rangeLo = lo
            this.rangeHi = hi
        }

        public void clearRange() { this.hasRange = false }

        public void setWeights( List<Float32> w ) { this.weights = w }

        public void setBottom( Float32 b ) { this.bottom = b }

        public void setHistType( Int32 t ) { this.histType = t }

        public void setAlign( Int32 a ) { this.align = a }

        public void setOrientation( Int32 o ) { this.orientation = o }

        public void setRwidth( Float32 w ) { this.rwidth = w }

        public void setColor( Int32 c ) { this.color = c }

        public void setLabel( string s ) { this.legendText = s }

        public void setStacked( bool on ) { this.stacked = on }

        public void setAlpha( Float32 a ) { this.alpha = a }

        public void setLog( bool on ) { this.log = on }

        public void setDensity( bool on ) { this.density = on }

        public void setCumulative( bool on ) { this.cumulative = on }
    }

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
        # hist：柱底（bottoms 非空时逐箱覆盖 bottom）、宽度比例、对齐、方向、类型
        Float32 bottom = 0.0f
        List<Float32> bottoms = null
        Float32 barWidth = 0.6f
        Int32 histAlign = DrawTypes.HIST_ALIGN_MID
        Int32 histOrientation = DrawTypes.HIST_VERTICAL
        Int32 histType = DrawTypes.HIST_BAR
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
        # stacked hist：上一次堆叠到各箱的累计高度（figure/close 时清空）
        static List<Float32> _histStackBase = null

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
            PlotMpl._histStackBase = null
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
            PlotMpl._histStackBase = null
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
            HistParams p = HistParams()
            p.bins = bins
            PlotMpl._addHist( values, p )
        }

        # 直方图 + 图例标签
        public static void hist( List<Float32> values, Int32 bins, string legend )
        {
            HistParams p = HistParams()
            p.bins = bins
            p.legendText = legend
            PlotMpl._addHist( values, p )
        }

        # 直方图 + 显式颜色
        public static void hist( List<Float32> values, Int32 bins, Int32 color )
        {
            HistParams p = HistParams()
            p.bins = bins
            p.color = color
            PlotMpl._addHist( values, p )
        }

        # 直方图 + 全参数（对标 matplotlib.pyplot.hist；SLang 无 kwargs，用 HistParams 传）
        public static void hist( List<Float32> values, HistParams p )
        {
            if p == null
            {
                p = HistParams()
            }
            PlotMpl._addHist( values, p )
        }

        # 直方图：显式 bins 覆盖参数对象里的 bins（其余仍取 p）
        public static void hist( List<Float32> values, Int32 bins, HistParams p )
        {
            if p == null
            {
                p = HistParams()
            }
            p.bins = bins
            PlotMpl._addHist( values, p )
        }

        # 自定义直方图分箱：按 range 等宽切分，并依次应用 weights / density / cumulative / log
        public static HistData histData( List<Float32> values, HistParams p )
        {
            HistData h = HistData()
            h.breaks = List<Float32>()
            h.counts = List<Float32>()
            Int32 k = p.bins
            if k <= 0 { k = 10 }
            if k > 64 { k = 64 }

            Float32 lo = 0.0f
            Float32 hi = 1.0f
            if p.hasRange && p.rangeHi > p.rangeLo
            {
                lo = p.rangeLo
                hi = p.rangeHi
            }
            else if values != null && values.length > 0
            {
                lo = MathStatsF.minValue( values )
                hi = MathStatsF.maxValue( values )
                if hi <= lo { hi = lo + 1.0f }
            }

            Float32 step = ( hi - lo ) / SystemConvertFloat32( k )
            Int32 i = 0
            while i <= k
            {
                Float32 edge = lo + step * SystemConvertFloat32( i )
                h.breaks.add( edge )
                i = i + 1
            }
            i = 0
            while i < k
            {
                h.counts.add( 0.0f )
                i = i + 1
            }

            Float32 totalW = 0.0f
            i = 0
            while values != null && i < values.length
            {
                Float32 x = values._getItem_( i )
                if x >= lo && x <= hi
                {
                    Int32 b = 0
                    while b < k
                    {
                        Float32 a = h.breaks._getItem_( b )
                        Float32 z = h.breaks._getItem_( b + 1 )
                        if x >= a && ( x < z || ( b == k - 1 && x <= z ) )
                        {
                            Float32 w = 1.0f
                            if p.weights != null && i < p.weights.length
                            {
                                w = p.weights._getItem_( i )
                            }
                            h.counts._setItem_( b, h.counts._getItem_( b ) + w )
                            totalW = totalW + w
                            break
                        }
                        b = b + 1
                    }
                }
                i = i + 1
            }

            if p.density && totalW > 0.0f && step > 0.0f
            {
                i = 0
                while i < k
                {
                    Float32 v = h.counts._getItem_( i ) / ( totalW * step )
                    h.counts._setItem_( i, v )
                    i = i + 1
                }
            }
            if p.cumulative
            {
                List<Float32> cum = List<Float32>()
                Float32 acc = 0.0f
                i = 0
                while i < k
                {
                    acc = acc + h.counts._getItem_( i )
                    cum.add( acc )
                    i = i + 1
                }
                h.counts = cum
            }
            if p.log
            {
                i = 0
                while i < k
                {
                    Float32 v = h.counts._getItem_( i )
                    if v < 0.0f { v = 0.0f }
                    h.counts._setItem_( i, Mathf.log10( v + 1.0f ) )
                    i = i + 1
                }
            }
            ret h
        }

        static void _addHist( List<Float32> values, HistParams p )
        {
            PlotMpl._ensureFigure()
            HistData h = PlotMpl.histData( values, p )
            Int32 n = h.counts.length
            List<Float32> bottoms = null
            if p.stacked || p.histType == DrawTypes.HIST_BARSTACKED
            {
                bottoms = List<Float32>()
                if PlotMpl._histStackBase == null || PlotMpl._histStackBase.length != n
                {
                    PlotMpl._histStackBase = List<Float32>()
                    Int32 q = 0
                    while q < n
                    {
                        PlotMpl._histStackBase.add( p.bottom )
                        q = q + 1
                    }
                }
                Int32 j = 0
                while j < n
                {
                    Float32 baseline = PlotMpl._histStackBase._getItem_( j )
                    bottoms.add( baseline )
                    Float32 top = baseline + h.counts._getItem_( j )
                    PlotMpl._histStackBase._setItem_( j, top )
                    j = j + 1
                }
            }

            PlotSeries s = PlotSeries()
            s.kind = "hist"
            s.xs = PlotData.indexSeq( n )
            s.ys = h.counts
            s.labels = h.labels
            Int32 col = p.color
            if col < 0 { col = PlotMpl._palette( PlotMpl._colorIdx ) }
            s.color = DrawTypes.blendOver( col, p.alpha, DrawTypes.white() )
            s.legendLabel = p.legendText
            s.bottom = p.bottom
            s.bottoms = bottoms
            s.barWidth = p.rwidth
            if s.barWidth <= 0.0f || s.barWidth > 1.0f { s.barWidth = 0.6f }
            s.histAlign = p.align
            if s.histAlign < DrawTypes.HIST_ALIGN_LEFT || s.histAlign > DrawTypes.HIST_ALIGN_RIGHT
            {
                s.histAlign = DrawTypes.HIST_ALIGN_MID
            }
            s.histOrientation = p.orientation
            if s.histOrientation < DrawTypes.HIST_VERTICAL || s.histOrientation > DrawTypes.HIST_HORIZONTAL
            {
                s.histOrientation = DrawTypes.HIST_VERTICAL
            }
            s.histType = p.histType
            if s.histType < DrawTypes.HIST_BAR || s.histType > DrawTypes.HIST_STEPFILLED
            {
                s.histType = DrawTypes.HIST_BAR
            }
            PlotMpl._series.add( s )
            PlotMpl._colorIdx = PlotMpl._colorIdx + 1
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

        static void _ensureFigure()
        {
            if PlotMpl._series == null
            {
                PlotMpl.figure( PlotLayout.defaultWidth, PlotLayout.defaultHeight )
            }
        }

        static void _add( string kind, List<Float32> xs, List<Float32> ys, List<string> labels, string legendLabel, Int32 mk, Int32 size, Float32 alpha, List<Float32> sizes, List<Int32> colors )
        {
            PlotMpl._ensureFigure()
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

        # 是否存在横向直方图（决定类目轴放在 y 上）
        static bool hasHorizontalHist()
        {
            Int32 i = 0
            while i < PlotMpl._series.length
            {
                PlotSeries s = PlotMpl._series._getItem_( i )
                if s.kind == "hist" && s.histOrientation == DrawTypes.HIST_HORIZONTAL
                {
                    ret true
                }
                i = i + 1
            }
            ret false
        }

        # 类目轴范围：每个类目占一格，中心 0..n-1，两端各留半格
        static AxisRange categoryAxis( Int32 n )
        {
            if n < 1 { n = 1 }
            Float32 hi = SystemConvertFloat32( n ) - 0.5f
            ret AxisRange.create( -0.5f, hi )
        }

        # 柱 / 直方图系列的最大箱数（用于类目轴长度）
        static Int32 barCount()
        {
            Int32 n = 0
            Int32 i = 0
            while i < PlotMpl._series.length
            {
                PlotSeries s = PlotMpl._series._getItem_( i )
                if ( s.kind == "bar" || s.kind == "hist" ) && s.ys != null && s.ys.length > n
                {
                    n = s.ys.length
                }
                i = i + 1
            }
            ret n
        }

        # 汇总所有系列的 x 或 y 取值；柱 / 直方图把 bottom 计入数值范围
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
                        Float32 v = src._getItem_( j )
                        if !useX && ( s.kind == "bar" || s.kind == "hist" )
                        {
                            Float32 baseline = s.bottom
                            if s.bottoms != null && j < s.bottoms.length
                            {
                                baseline = s.bottoms._getItem_( j )
                            }
                            v = v + baseline
                        }
                        all.add( v )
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

            # 汇总：柱 / 竖向直方图 → y 轴零基 + x 类目轴；横向直方图 → x 数值轴 + y 类目轴
            bool categoryX = PlotMpl.hasBars() && !PlotMpl.hasHorizontalHist()
            bool categoryY = PlotMpl.hasHorizontalHist()
            PlotLayout area = PlotData.layout( PlotMpl._w, PlotMpl._h, PlotMpl.ML, PlotMpl.MT, PlotMpl.MR, PlotMpl.MB, 16 )
            AxisRange xr = PlotData.seriesRange( PlotMpl.collect( true ), false )
            AxisRange yr = PlotData.seriesRange( PlotMpl.collect( false ), categoryX || categoryY )
            if categoryX
            {
                xr = PlotMpl.categoryAxis( PlotMpl.barCount() )
            }
            if categoryY
            {
                yr = PlotMpl.categoryAxis( PlotMpl.barCount() )
            }
            PlotFrame f = ChartParts.frame( c, area, xr, yr, 5, true, !categoryX )

            if PlotMpl._grid
            {
                Int32 gAxis = PlotMpl._gridAxis
                if ( categoryX || categoryY ) && gAxis == DrawTypes.GRID_AXIS_BOTH
                {
                    if categoryX
                    {
                        gAxis = DrawTypes.GRID_AXIS_Y
                    }
                    else
                    {
                        gAxis = DrawTypes.GRID_AXIS_X
                    }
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

        # 取某箱的柱底（bottoms 优先，否则统一 bottom）
        static Float32 barBase( PlotSeries s, Int32 i )
        {
            if s.bottoms != null && i < s.bottoms.length
            {
                ret s.bottoms._getItem_( i )
            }
            ret s.bottom
        }

        # 单系列 → 小件：bar 走 bars；hist 走 histBars/histBarsH/stepSeries；
        # line 走 lineSeries（节点 r=2）；scatter 走 markerSeries（r=3）
        static void _drawSeries( PlotCanvas c, PlotFrame f, PlotSeries s )
        {
            Int32 n = 0
            if s.ys != null { n = s.ys.length }
            if n == 0 { ret }

            if s.kind == "bar"
            {
                ChartParts.bars( c, f, s.ys, s.labels, s.color, 0.6f, false, true, DrawTypes.black() )
                ret
            }

            if s.kind == "hist"
            {
                if s.histOrientation == DrawTypes.HIST_HORIZONTAL
                {
                    ChartParts.histBarsH( c, f, s.ys, s.bottoms, s.bottom, s.labels, s.color, s.barWidth, s.histAlign, false, DrawTypes.black() )
                    ret
                }
                if s.histType == DrawTypes.HIST_STEP
                {
                    List<Float32> stepXs = PlotData.indexSeq( n + 1 )
                    List<Float32> stepYs = List<Float32>()
                    Int32 j = 0
                    while j < n
                    {
                        Float32 v = PlotMpl.barBase( s, j ) + s.ys._getItem_( j )
                        stepYs.add( v )
                        j = j + 1
                    }
                    stepYs.add( PlotMpl.barBase( s, n - 1 ) + s.ys._getItem_( n - 1 ) )
                    ChartParts.stepSeries( c, f, stepXs, stepYs, stepXs.length, DrawTypes.LTY_SOLID, 1, s.color )
                    ret
                }
                bool outline = false
                if s.histType == DrawTypes.HIST_STEPFILLED
                {
                    outline = true
                }
                ChartParts.histBars( c, f, s.ys, s.bottoms, s.bottom, s.labels, s.color, s.barWidth, s.histAlign, outline, DrawTypes.black() )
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
