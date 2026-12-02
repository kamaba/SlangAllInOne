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
# =========================================================================

import Core;
import Std;

namespace StatsPlot
{
    public class Plot
    {
        # ── 布局常量 ───────────────────────────────────────
        static Int32 W = 720
        static Int32 H = 480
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
            PlotFrame f = PlotFrame.create( Plot.area(), AxisRange.create( 0.0f, 1.0f ), yr )
            ChartParts.axes( c, f, 5, DrawTypes.black(), 4, false, false )
            ret f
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
            PlotFrame f = PlotFrame.create( Plot.area(), PlotData.dataRange( xs, 0.05f ), PlotData.dataRange( ys, 0.05f ) )
            ChartParts.axes( c, f, 5, DrawTypes.black(), 4, false, false )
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
            PlotFrame f = PlotFrame.create( Plot.area(), PlotData.dataRange( xs, 0.05f ), PlotData.dataRange( ys, 0.05f ) )
            ChartParts.axes( c, f, 5, DrawTypes.black(), 4, false, false )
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
            if n == 0 || StatsCore.sum( values ) <= 0.0f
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
}
