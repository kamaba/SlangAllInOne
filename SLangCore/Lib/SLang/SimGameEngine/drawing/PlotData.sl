# =========================================================================
# drawing/PlotData.sl —— 数据汇总层（原始数据 → 可直接绘制的汇总结构）
#
# 分层定位：数据层（DataFrame / MathStatsF）与画图层（ChartParts）之间。
#   · 输入：List<Float32> / List<string> / PlotParams 这类「原始数据 + 用户参数」
#   · 输出：AxisRange / PlotFrame / HistData / BoxData / PieData / LegendData / LineFit
#   · 本文件不碰任何像素；所有类只承载字段与少量纯计算（范围保护、坐标映射、宽度测量）
#
# 合并来源（原三份实现逐处对齐后的唯一出口）：
#   · 5% 外扩范围 + 零基范围 + xlim/ylim 覆盖  ← DrawChart.plot / Plot.lineplotXY / PyPlot._render
#   · 0..n-1 索引序列                              ← DrawChart.plotY / Plot.lineplot / PyPlot.plot / PyPlot.hist
#   · 直方图 breaks+counts                         ← DrawChart.hist* / Plot.histogram / PyPlot._histCounts
#   · 箱线五数                                     ← ChartGeometry.boxSummary
#   · 饼图切片角度 + 几何位置                       ← DrawChart.pie / Plot.pie
#   · 最小二乘拟合                                 ← Plot.scatter 内联
# =========================================================================

import Core;
import Std;
import Math;

# ── 坐标范围 ───────────────────────────────────────────────────────────────
public class AxisRange
{
    Float32 lo = 0.0f
    Float32 hi = 1.0f

    public static AxisRange create( Float32 lo, Float32 hi )
    {
        AxisRange r = AxisRange()
        r.lo = lo
        if hi <= lo { hi = lo + 1.0f }
        r.hi = hi
        ret r
    }

    public Float32 span()
    {
        ret this.hi - this.lo
    }
}

# ── 绘图区布局（像素矩形）──────────────────────────────────────────────────
public class PlotLayout
{
    # 工厂默认画布尺寸（Plot / PyPlot 共用唯一来源；边距按各自风格留在工厂侧）
    public static Int32 defaultWidth = 720
    public static Int32 defaultHeight = 480

    Int32 left = 0
    Int32 top = 0
    Int32 w = 0
    Int32 h = 0

    public static PlotLayout create( Int32 left, Int32 top, Int32 w, Int32 h )
    {
        PlotLayout a = PlotLayout()
        a.left = left
        a.top = top
        a.w = w
        a.h = h
        ret a
    }

    public Int32 right()
    {
        ret this.left + this.w
    }

    public Int32 bottom()
    {
        ret this.top + this.h
    }

    public Int32 centerX()
    {
        ret this.left + this.w / 2
    }

    public Int32 centerY()
    {
        ret this.top + this.h / 2
    }
}

# ── 绘图帧：布局 + 双轴范围 → 数据坐标到像素坐标的唯一映射出口 ──────────────
public class PlotFrame
{
    PlotLayout area = null
    AxisRange x = null
    AxisRange y = null

    public static PlotFrame create( PlotLayout area, AxisRange x, AxisRange y )
    {
        PlotFrame f = PlotFrame()
        f.area = area
        f.x = x
        f.y = y
        ret f
    }

    # 数据 → 像素（截断取整，与 R 基础绘图一致）
    public Int32 mapX( Float32 v )
    {
        ret DrawMath.mapX( v, this.x.lo, this.x.hi, this.area.left, this.area.w ) as Int32
    }

    public Int32 mapY( Float32 v )
    {
        ret DrawMath.mapY( v, this.y.lo, this.y.hi, this.area.top, this.area.h ) as Int32
    }

    public Float32 mapXF( Float32 v )
    {
        ret DrawMath.mapX( v, this.x.lo, this.x.hi, this.area.left, this.area.w )
    }

    public Float32 mapYF( Float32 v )
    {
        ret DrawMath.mapY( v, this.y.lo, this.y.hi, this.area.top, this.area.h )
    }

    public Int32 left() { ret this.area.left }
    public Int32 top() { ret this.area.top }
    public Int32 width() { ret this.area.w }
    public Int32 height() { ret this.area.h }
    public Int32 right() { ret this.area.right() }
    public Int32 bottom() { ret this.area.bottom() }
}

# ── 直方图 ─────────────────────────────────────────────────────────────────
public class HistData
{
    public List<Float32> breaks = null
    public List<Float32> counts = null
    # 每个柱子的类目标签（可选：柱数少时用区间起点做标签）
    public List<string> labels = null
}

# ── 箱线图 ─────────────────────────────────────────────────────────────────
public class BoxGroup
{
    # 五数概括：[min, q1, median, q3, max]
    List<Float32> q = null
    string text = ""
}

public class BoxData
{
    List<BoxGroup> groups = null
    # 所有分组合并后的纵轴范围（已外扩）
    AxisRange y = null
}

# ── 饼图 ───────────────────────────────────────────────────────────────────
public class PieSlice
{
    Float32 value = 0.0f
    Float32 frac = 0.0f
    Float32 a0 = 0.0f
    Float32 a1 = 0.0f
    string text = ""
    Int32 index = 0
}

public class PieData
{
    Int32 cx = 0
    Int32 cy = 0
    Int32 r = 0
    Float32 total = 0.0f
    List<PieSlice> slices = null
    # 图例锚点（饼图右侧）
    Int32 legendX = 0
    Int32 legendY = 0
}

# ── 图例 ───────────────────────────────────────────────────────────────────
public class LegendEntry
{
    string text = ""
    Int32 color = 0
    Int32 marker = DrawTypes.MK_NONE
}

public class LegendData
{
    List<LegendEntry> entries = null

    public Int32 count()
    {
        if this.entries == null { ret 0 }
        ret this.entries.length
    }

    # 最宽条目像素宽（色块 9 + 间距 5 + 文本）
    public Int32 widest()
    {
        Int32 w = 0
        Int32 i = 0
        while i < this.count()
        {
            Int32 lw = this.entries._getItem_( i ).text.length * DrawTypes.GLYPH_ADVANCE
            if lw > w { w = lw }
            i = i + 1
        }
        ret w + 14
    }
}

# ── 最小二乘拟合线 ─────────────────────────────────────────────────────────
public class LineFit
{
    Float32 slope = 0.0f
    Float32 intercept = 0.0f
}

# ── 汇总函数 ───────────────────────────────────────────────────────────────
public class PlotData
{
    # 0..n-1 索引序列（x 省略时的默认横坐标）
    public static List<Float32> indexSeq( Int32 n )
    {
        List<Float32> xs = List<Float32>()
        Int32 i = 0
        while i < n
        {
            xs.add( SystemConvertFloat32( i ) )
            i = i + 1
        }
        ret xs
    }

    # xs / ys 成对点数（任一为 null → 0；长度不等取较短）
    public static Int32 pairCount( List<Float32> xs, List<Float32> ys )
    {
        if xs == null || ys == null { ret 0 }
        Int32 n = xs.length
        if ys.length < n { n = ys.length }
        ret n
    }

    # 数据范围：min..max，两侧各外扩 span*pad（span<=0 退化为 1）
    public static AxisRange dataRange( List<Float32> v, Float32 pad )
    {
        if v == null || v.length == 0
        {
            ret AxisRange.create( 0.0f, 1.0f )
        }
        ret PlotData.padded( MathStatsF.minValue( v ), MathStatsF.maxValue( v ), pad, false )
    }

    # 显式范围：lo/hi，两侧各外扩 (hi-lo)*pad；zeroBase 时先把下限钉到 0（柱状基线）
    public static AxisRange padded( Float32 lo, Float32 hi, Float32 pad, bool zeroBase )
    {
        Float32 span = hi - lo
        if span <= 0.0f { span = 1.0f }
        if zeroBase { lo = 0.0f }
        ret AxisRange.create( lo - span * pad, hi + span * pad )
    }

    # 合并多条序列的范围：把各序列取值汇成一个列表后走 padded；空 → 0..1
    public static AxisRange seriesRange( List<Float32> all, bool zeroBase )
    {
        if all == null || all.length == 0
        {
            ret AxisRange.create( 0.0f, 1.0f )
        }
        ret PlotData.padded( MathStatsF.minValue( all ), MathStatsF.maxValue( all ), 0.05f, zeroBase )
    }

    # R 风格 xlim/ylim：auto=true 用数据范围，否则用用户显式范围
    public static AxisRange resolveRange( bool auto, AxisRange fromData, Float32 lo, Float32 hi )
    {
        if auto { ret fromData }
        ret AxisRange.create( lo, hi )
    }

    # 零基范围 0..max*1.05（柱状图 / 直方图：柱底必须落在轴上，故下限不外扩）
    public static AxisRange zeroRange( List<Float32> v )
    {
        Float32 hi = MathStatsF.maxValue( v )
        if hi <= 0.0f { hi = 1.0f }
        AxisRange r = AxisRange()
        r.lo = 0.0f
        r.hi = hi * 1.05f
        ret r
    }

    # 直方图：breaks + counts（Float32）；withLabels 时用每个区间起点做类目标签
    public static HistData hist( List<Float32> v, Int32 bins, Int32 maxBins, Int32 autoOffset, bool withLabels )
    {
        HistData h = HistData()
        h.breaks = MathStatsF.histBreaksEx( v, bins, maxBins, autoOffset )
        List<Int32> ci = MathStatsF.histCountsEx( v, bins, maxBins, autoOffset )
        h.counts = List<Float32>()
        Int32 i = 0
        while i < ci.length
        {
            h.counts.add( SystemConvertFloat32( ci._getItem_( i ) ) )
            i = i + 1
        }
        if withLabels
        {
            h.labels = List<string>()
            Int32 k = h.breaks.length - 1
            if k != h.counts.length { k = h.counts.length }
            Int32 j = 0
            while j < k
            {
                h.labels.add( DrawMath.format( h.breaks._getItem_( j ) ) )
                j = j + 1
            }
        }
        ret h
    }

    # 箱线图：按 sizes 切分 flat，每组五数 + 标签；纵轴范围为全体数据外扩 5%
    public static BoxData boxplot( List<Float32> flat, List<Int32> sizes, List<string> labels )
    {
        BoxData d = BoxData()
        d.groups = List<BoxGroup>()
        d.y = AxisRange.create( 0.0f, 1.0f )
        if flat == null || sizes == null { ret d }
        Int32 off = 0
        Int32 g = 0
        while g < sizes.length
        {
            List<Float32> sub = List<Float32>()
            Int32 k = sizes._getItem_( g )
            Int32 i = 0
            while i < k && off + i < flat.length
            {
                sub.add( flat._getItem_( off + i ) )
                i = i + 1
            }
            off = off + k
            if sub.length > 0
            {
                BoxGroup bg = BoxGroup()
                bg.q = PlotData.boxSummary( sub )
                if labels != null && g < labels.length
                {
                    bg.text = labels._getItem_( g )
                }
                d.groups.add( bg )
            }
            g = g + 1
        }
        if flat.length > 0
        {
            d.y = PlotData.padded( MathStatsF.minValue( flat ), MathStatsF.maxValue( flat ), 0.05f, false )
        }
        ret d
    }

    # 箱线图五数：[min, q1, median, q3, max]；空数据返回空列表
    public static List<Float32> boxSummary( List<Float32> v )
    {
        List<Float32> r = List<Float32>()
        if v == null || v.length == 0 { ret r }
        r.add( MathStatsF.minValue( v ) )
        r.add( MathStatsF.quantile( v, 0.25f, false ) )
        r.add( MathStatsF.median( v ) )
        r.add( MathStatsF.quantile( v, 0.75f, false ) )
        r.add( MathStatsF.maxValue( v ) )
        ret r
    }

    # 饼图：总量、切片占比与角度（12 点起顺时针）、圆心 / 半径 / 图例位置
    public static PieData pie( List<Float32> values, List<string> labels, PlotLayout area )
    {
        PieData d = PieData()
        d.slices = List<PieSlice>()
        d.cx = area.left + area.w * 32 / 100
        d.cy = area.centerY()
        d.r = 4
        d.total = MathStatsF.sum( values )
        Int32 r = area.h * 38 / 100
        Int32 maxR = d.cx - area.left - 4
        if r > maxR { r = maxR }
        if r < 4 { r = 4 }
        d.r = r
        d.legendX = area.left + area.w * 66 / 100
        d.legendY = area.top + 16
        Int32 n = 0
        if values != null { n = values.length }
        if n == 0 || d.total <= 0.0f
        {
            ret d
        }
        Float32 a = DrawTypes.PI * -0.5f
        Int32 i = 0
        while i < n
        {
            PieSlice s = PieSlice()
            s.value = values._getItem_( i )
            s.frac = s.value / d.total
            if s.frac < 0.0f { s.frac = 0.0f }
            s.a0 = a
            a = a - s.frac * DrawTypes.PI * 2.0f
            s.a1 = a
            if labels != null && i < labels.length
            {
                s.text = labels._getItem_( i )
            }
            s.index = i
            d.slices.add( s )
            i = i + 1
        }
        ret d
    }

    # 图例：标签 + 颜色列表；colors 为 null 或长度不足时用 fallbackColor
    public static LegendData legend( List<string> labels, List<Int32> colors, Int32 fallbackColor )
    {
        ret PlotData.legend( labels, colors, null, fallbackColor )
    }

    # 图例（带标记形状；markers 为 null 或不足时用 MK_NONE → 色块）
    public static LegendData legend( List<string> labels, List<Int32> colors, List<Int32> markers, Int32 fallbackColor )
    {
        LegendData d = LegendData()
        d.entries = List<LegendEntry>()
        if labels == null { ret d }
        Int32 i = 0
        while i < labels.length
        {
            LegendEntry e = LegendEntry()
            e.text = labels._getItem_( i )
            e.color = fallbackColor
            if colors != null && i < colors.length
            {
                e.color = colors._getItem_( i )
            }
            e.marker = DrawTypes.MK_NONE
            if markers != null && i < markers.length
            {
                e.marker = markers._getItem_( i )
            }
            d.entries.add( e )
            i = i + 1
        }
        ret d
    }

    # 最小二乘：slope = cov/var，intercept = meanY - slope*meanX；varX<=0 返回 null
    public static LineFit linearFit( List<Float32> xs, List<Float32> ys )
    {
        if xs == null || ys == null { ret null }
        Int32 n = PlotData.pairCount( xs, ys )
        if n < 2 { ret null }
        Float32 vx = MathStatsF.variance( xs )
        if vx <= 0.0f { ret null }
        LineFit f = LineFit()
        f.slope = MathStatsF.covariance( xs, ys ) / vx
        f.intercept = MathStatsF.mean( ys ) - f.slope * MathStatsF.mean( xs )
        ret f
    }

    # 布局：由边距与画布尺寸算绘图区；短边不小于 minSize
    public static PlotLayout layout( Int32 canvasW, Int32 canvasH, Int32 ml, Int32 mt, Int32 mr, Int32 mb, Int32 minSize )
    {
        Int32 w = canvasW - ml - mr
        Int32 h = canvasH - mt - mb
        if w < minSize { w = minSize }
        if h < minSize { h = minSize }
        ret PlotLayout.create( ml, mt, w, h )
    }

    # 布局：R 风格参数（PlotParams 边距）
    public static PlotLayout layoutOf( PlotParams p )
    {
        ret PlotData.layout( p.width, p.height, p.marginLeft, p.marginTop, p.marginRight, p.marginBottom, 16 )
    }

    # ── doc/27 P3：多序列图汇总（分组/堆叠柱 · 堆叠面积 · 热力 · 表格）──
    # 为什么添加：CSV 多列联动需要一次承载多序列的汇总入口；既有 pie/hist/
    # fiveNumbers 都是单序列语义，无可扩展宿主（doc/27 D0 核对、D7 描述类先行）。

    # 扁平向量 + 每序列长度 → 嵌套序列。跨模块边界只传基础列表（嵌套泛型
    # 跨模块 IR 不可解析，见 DataFrame.fromColumns 注释），还原在引擎内完成；
    # 与 Plot.boxplot 的「扁平 + sizes」同款契约
    #（局部变量名不可用 out：out 为语言保留字，会致解析崩溃——同 data/range）
    public static List<List<Float32>> splitSeries( List<Float32> flat, List<Int32> sizes )
    {
        List<List<Float32>> res = List<List<Float32>>()
        if flat == null || sizes == null
        {
            ret res
        }
        Int32 off = 0
        Int32 si = 0
        while si < sizes.length
        {
            List<Float32> s = List<Float32>()
            Int32 k = 0
            Int32 n = sizes._getItem_( si )
            while k < n && off + k < flat.length
            {
                s.add( flat._getItem_( off + k ) )
                k = k + 1
            }
            res.add( s )
            off = off + n
            si = si + 1
        }
        ret res
    }

    # 分组/堆叠柱汇总：y 零基（堆叠取各组行和峰值，分组取全体最大值）
    public static BarsGroupData bars( List<List<Float32>> series, List<string> seriesNames, List<string> groupLabels, bool stacked )
    {
        BarsGroupData d = BarsGroupData()
        d.series = series
        d.seriesNames = seriesNames
        d.groupLabels = groupLabels
        d.stacked = stacked
        Int32 count = 0
        if series != null
        {
            count = series.length
        }
        Int32 groups = 0
        if groupLabels != null
        {
            groups = groupLabels.length
        }
        Float32 hi = 0.0f
        if stacked
        {
            Int32 g = 0
            while g < groups
            {
                Float32 acc = 0.0f
                Int32 si = 0
                while si < count
                {
                    List<Float32> s = series._getItem_( si )
                    if g < s.length
                    {
                        acc = acc + s._getItem_( g )
                    }
                    si = si + 1
                }
                if acc > hi
                {
                    hi = acc
                }
                g = g + 1
            }
        }
        else
        {
            Int32 si = 0
            while si < count
            {
                List<Float32> s = series._getItem_( si )
                Int32 g = 0
                while g < s.length
                {
                    if s._getItem_( g ) > hi
                    {
                        hi = s._getItem_( g )
                    }
                    g = g + 1
                }
                si = si + 1
            }
        }
        if hi <= 0.0f
        {
            hi = 1.0f
        }
        d.y = AxisRange.create( 0.0f, hi * 1.05f )
        ret d
    }

    # 堆叠面积汇总：y 上界取逐点累计和峰值（matplotlib stackplot 恒堆叠）；
    # xs 为 null 时横轴用 0..n-1
    public static AreaData areaSeries( List<Float32> xs, List<List<Float32>> series, List<string> seriesNames )
    {
        AreaData d = AreaData()
        d.xs = xs
        d.series = series
        d.seriesNames = seriesNames
        Int32 count = 0
        if series != null
        {
            count = series.length
        }
        Int32 n = 0
        Int32 si = 0
        while si < count
        {
            List<Float32> s0 = series._getItem_( si )
            if s0.length > n
            {
                n = s0.length
            }
            si = si + 1
        }
        Float32 hi = 0.0f
        Int32 i = 0
        while i < n
        {
            Float32 acc = 0.0f
            si = 0
            while si < count
            {
                List<Float32> s = series._getItem_( si )
                if i < s.length
                {
                    acc = acc + s._getItem_( i )
                }
                si = si + 1
            }
            if acc > hi
            {
                hi = acc
            }
            i = i + 1
        }
        if hi <= 0.0f
        {
            hi = 1.0f
        }
        d.y = AxisRange.create( 0.0f, hi * 1.05f )
        if xs != null && xs.length > 0
        {
            d.x = PlotData.dataRange( xs, 0.02f )
        }
        else
        {
            d.x = AxisRange.create( 0.0f, SystemConvertFloat32( n - 1 ) )
        }
        ret d
    }

    # 热力网格汇总：values 行优先展平（rows×cols）；min/max 预汇总供色带归一
    public static HeatGridData heatGrid( List<Float32> values, Int32 rows, Int32 cols, List<string> rowLabels, List<string> colLabels )
    {
        HeatGridData d = HeatGridData()
        d.rows = rows
        d.cols = cols
        d.values = values
        d.rowLabels = rowLabels
        d.colLabels = colLabels
        Float32 lo = 0.0f
        Float32 hi = 1.0f
        if values != null && values.length > 0
        {
            lo = values._getItem_( 0 )
            hi = lo
            Int32 i = 1
            while i < values.length
            {
                Float32 v = values._getItem_( i )
                if v < lo
                {
                    lo = v
                }
                if v > hi
                {
                    hi = v
                }
                i = i + 1
            }
            if hi <= lo
            {
                hi = lo + 1.0f
            }
        }
        d.minV = lo
        d.maxV = hi
        ret d
    }

    # 表格网格汇总：cells 行优先展平（rowCount×colCount）
    public static TableGridData tableGrid( List<string> headers, List<string> cells, Int32 colCount )
    {
        TableGridData d = TableGridData()
        d.headers = headers
        d.cells = cells
        d.colCount = colCount
        if colCount > 0 && cells != null
        {
            d.rowCount = cells.length / colCount
        }
        ret d
    }
}

# ── doc/27 P3 新增描述类 ─────────────────────────────────────────────────────
# 为什么添加（D0「复用优先」核对结论）：既有描述类 AxisRange/BoxData/BarData/
# HistData/PieData/LegendData 只承载单序列图型；分组/堆叠柱、堆叠面积、热力
# 网格、表格网格四类图的承载结构在库内无对应物（PlotSeries 是 PlotMpl 状态机
# 的系列记录，职责不同不可复用），按 doc/27 D7「描述类先行」新增；渲染小件
# 全部落在既有 ChartParts，不新建渲染类。

# 分组/堆叠柱状：series[si][g] = 第 si 序列第 g 组；y 为零基纵轴范围
public class BarsGroupData
{
    List<string> groupLabels = null
    List<List<Float32>> series = null
    List<string> seriesNames = null
    bool stacked = false
    AxisRange y = null
}

# 堆叠面积：xs 共享横坐标（null → 0..n-1）；series 逐层堆叠
public class AreaData
{
    List<Float32> xs = null
    List<List<Float32>> series = null
    List<string> seriesNames = null
    AxisRange x = null
    AxisRange y = null
}

# 热力网格：values 行优先展平（rows×cols）；minV/maxV 为预汇总归一范围
public class HeatGridData
{
    Int32 rows = 0
    Int32 cols = 0
    List<Float32> values = null
    Float32 minV = 0.0f
    Float32 maxV = 1.0f
    List<string> rowLabels = null
    List<string> colLabels = null
}

# 表格网格：cells 行优先展平（rowCount×colCount）；headers 为列头
public class TableGridData
{
    List<string> headers = null
    List<string> cells = null
    Int32 colCount = 0
    Int32 rowCount = 0
}
