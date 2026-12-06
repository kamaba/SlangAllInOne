# =========================================================================
# drawing/ChartParts.sl —— 画图层（把一张图拆成可组合的小件）
#
# 分层定位：数据汇总层（PlotData）与渲染层（DrawCanvas）之间。
#   · 输入：PlotData 的汇总结构（PlotFrame / BoxData / PieData / LegendData）+ 画布 + 颜色/线型
#   · 输出：像素（全部经 DrawCanvas，不直接碰缓冲）
#   · 本文件不做任何统计 / 分箱 / 范围计算；只做「数据坐标 → 像素坐标 → 调图元」
#
# 小件清单：
#   坐标系  grid · axes（轴 + 刻度 + 刻度值）· title · axisLabels
#   系列    point · pointSeries · lineSeries · stepSeries · refLine · fitLine
#   分类    bars（条形 / 直方图柱）· boxplot · pie
#   图例    legend（按 R legendPos 定位）· legendAt（指定锚点）
#
# 三套图表工厂（DrawChart / StatsPlot.Plot / PyPlot）原来各有一份轴 / 刻度 / 柱 / 箱 /
# 饼 / 图例的绘制代码，现统一到这里；工厂只负责「汇总数据 + 挑小件 + 给参数」。
# =========================================================================

import Core;
import Std;

public class ChartParts
{
    # ── 坐标系 ─────────────────────────────────────────────────────────────

    # 网格（兼容旧签名）：vertical=true 双向；false 仅横线。线型实线、线宽 1。
    public static void grid( DrawCanvas c, PlotFrame f, Int32 ticks, Int32 color, bool vertical )
    {
        Int32 axis = DrawTypes.GRID_AXIS_BOTH
        if !vertical
        {
            axis = DrawTypes.GRID_AXIS_Y
        }
        ChartParts.grid( c, f, ticks, color, axis, DrawTypes.LTY_SOLID, 1 )
    }

    # 网格（matplotlib grid 贯通参数）：
    #   axis  = GRID_AXIS_BOTH / X / Y；lineType = LTY_*；lineWidth 1..8。
    #   横线按 y 刻度等分，竖线按 x 刻度等分。
    public static void grid( DrawCanvas c, PlotFrame f, Int32 ticks, Int32 color, Int32 axis, Int32 lineType, Int32 lineWidth )
    {
        bool drawH = axis == DrawTypes.GRID_AXIS_BOTH || axis == DrawTypes.GRID_AXIS_Y
        bool drawV = axis == DrawTypes.GRID_AXIS_BOTH || axis == DrawTypes.GRID_AXIS_X
        Int32 k = 0
        while k <= ticks
        {
            Float32 t = SystemConvertFloat32( k ) / SystemConvertFloat32( ticks )
            if drawH
            {
                Int32 gy = f.mapY( f.y.lo + f.y.span() * t )
                c.lineEx( f.left(), gy, f.right(), gy, color, lineType, lineWidth )
            }
            if drawV
            {
                Int32 gx = f.mapX( f.x.lo + f.x.span() * t )
                c.lineEx( gx, f.top(), gx, f.bottom(), color, lineType, lineWidth )
            }
            k = k + 1
        }
    }

    # 坐标轴：底轴 + 左轴（上端外伸 tickLen）+ ticks 档刻度与刻度值；
    # xTicks=true 时画横轴刻度，xLabels=true 时再标数值（类目轴不标）
    public static void axes( DrawCanvas c, PlotFrame f, Int32 ticks, Int32 fg, Int32 tickLen, bool xTicks, bool xLabels )
    {
        Int32 left = f.left()
        Int32 baseY = f.bottom()
        c.line( left, baseY, f.right(), baseY, fg )
        c.line( left, f.top() - tickLen, left, baseY, fg )
        Int32 i = 0
        while i <= ticks
        {
            Float32 t = SystemConvertFloat32( i ) / SystemConvertFloat32( ticks )
            Int32 iy = f.mapY( f.y.lo + f.y.span() * t )
            c.line( left - tickLen, iy, left, iy, fg )
            string lab = DrawMath.format( f.y.lo + f.y.span() * t )
            c.text( left - 6 - lab.length * DrawTypes.GLYPH_ADVANCE, iy - 2, lab, fg )
            if xTicks
            {
                Int32 ix = f.mapX( f.x.lo + f.x.span() * t )
                c.line( ix, baseY, ix, baseY + tickLen, fg )
                if xLabels
                {
                    string xl = DrawMath.format( f.x.lo + f.x.span() * t )
                    c.text( ix - xl.length * 2, baseY + 6, xl, fg )
                }
            }
            i = i + 1
        }
    }

    # 布局 + 坐标轴合一：由绘图区与 x/y 范围建帧并直接画轴（Plot / PyPlot 共用样板）
    public static PlotFrame frame( DrawCanvas c, PlotLayout area, AxisRange x, AxisRange y, Int32 ticks, bool xTicks, bool xLabels )
    {
        PlotFrame f = PlotFrame.create( area, x, y )
        ChartParts.axes( c, f, ticks, DrawTypes.black(), 4, xTicks, xLabels )
        ret f
    }

    # 标题：绘图区水平居中，贴画布顶部
    public static void title( DrawCanvas c, PlotLayout a, string text, Int32 fg )
    {
        if text == null || text.length == 0 { ret }
        c.text( a.centerX() - text.length * 2, 6, text, fg )
    }

    # 轴标题：xlab 居中贴画布底部，ylab 贴左上
    public static void axisLabels( DrawCanvas c, PlotFrame f, string xlab, string ylab, Int32 fg, Int32 canvasH )
    {
        if ylab != null && ylab.length > 0
        {
            c.text( 4, f.top() - 18, ylab, fg )
        }
        if xlab != null && xlab.length > 0
        {
            c.text( f.left() + f.width() / 2 - xlab.length * 2, canvasH - 14, xlab, fg )
        }
    }

    # ── 系列 / 标记 ─────────────────────────────────────────────────

    # 单个 marker（matplotlib 全套；size 为半宽半径，1..8；alpha 0..1，白底混合）。
    # 形状拆解全部落到渲染层基本图元；本方法不做统计 / 坐标换算。
    # 遗留 PCH_CIRCLE / PCH_SQUARE / PCH_PIXEL 自动映射到对应 MK_*。
    public static void marker( DrawCanvas c, Int32 px, Int32 py, Int32 size, Int32 mk, Int32 color )
    {
        ChartParts.marker( c, px, py, size, mk, color, 1.0f )
    }

    public static void marker( DrawCanvas c, Int32 px, Int32 py, Int32 size, Int32 mk, Int32 color, Float32 alpha )
    {
        Int32 drawCol = DrawTypes.blendOver( color, alpha, DrawTypes.white() )
        Int32 r = size
        if r < 1 { r = 1 }
        if r > 8 { r = 8 }
        Int32 m = mk
        if m == DrawTypes.PCH_CIRCLE { m = DrawTypes.MK_CIRCLE }
        if m == DrawTypes.PCH_SQUARE { m = DrawTypes.MK_SQUARE }
        if m == DrawTypes.PCH_PIXEL { m = DrawTypes.MK_PIXEL }
        if m == DrawTypes.PCH_NONE || m == DrawTypes.MK_NONE { ret }

        if m == DrawTypes.MK_PIXEL
        {
            c.setPixel( px, py, drawCol )
            ret
        }
        if m == DrawTypes.MK_POINT
        {
            c.fillCircle( px, py, 1, drawCol )
            ret
        }
        if m == DrawTypes.MK_CIRCLE
        {
            c.fillCircle( px, py, r, drawCol )
            ret
        }
        if m == DrawTypes.MK_SQUARE
        {
            c.fillRect( px - r, py - r, r * 2 + 1, r * 2 + 1, drawCol )
            ret
        }
        if m == DrawTypes.MK_VLINE
        {
            c.line( px, py - r, px, py + r, drawCol )
            ret
        }
        if m == DrawTypes.MK_HLINE
        {
            c.line( px - r, py, px + r, py, drawCol )
            ret
        }
        if m == DrawTypes.MK_PLUS
        {
            c.line( px - r, py, px + r, py, drawCol )
            c.line( px, py - r, px, py + r, drawCol )
            ret
        }
        if m == DrawTypes.MK_X
        {
            c.line( px - r, py - r, px + r, py + r, drawCol )
            c.line( px - r, py + r, px + r, py - r, drawCol )
            ret
        }

        List<Float32> vx = List<Float32>()
        List<Float32> vy = List<Float32>()

        # 三角（实心）
        if m == DrawTypes.MK_TRI_UP
        {
            vx.add( SystemConvertFloat32( px ) )
            vy.add( SystemConvertFloat32( py - r ) )
            vx.add( SystemConvertFloat32( px - r ) )
            vy.add( SystemConvertFloat32( py + r ) )
            vx.add( SystemConvertFloat32( px + r ) )
            vy.add( SystemConvertFloat32( py + r ) )
            c.fillPolygon( vx, vy, drawCol )
            ret
        }
        if m == DrawTypes.MK_TRI_DOWN
        {
            vx.add( SystemConvertFloat32( px ) )
            vy.add( SystemConvertFloat32( py + r ) )
            vx.add( SystemConvertFloat32( px - r ) )
            vy.add( SystemConvertFloat32( py - r ) )
            vx.add( SystemConvertFloat32( px + r ) )
            vy.add( SystemConvertFloat32( py - r ) )
            c.fillPolygon( vx, vy, drawCol )
            ret
        }
        if m == DrawTypes.MK_TRI_LEFT
        {
            vx.add( SystemConvertFloat32( px - r ) )
            vy.add( SystemConvertFloat32( py ) )
            vx.add( SystemConvertFloat32( px + r ) )
            vy.add( SystemConvertFloat32( py - r ) )
            vx.add( SystemConvertFloat32( px + r ) )
            vy.add( SystemConvertFloat32( py + r ) )
            c.fillPolygon( vx, vy, drawCol )
            ret
        }
        if m == DrawTypes.MK_TRI_RIGHT
        {
            vx.add( SystemConvertFloat32( px + r ) )
            vy.add( SystemConvertFloat32( py ) )
            vx.add( SystemConvertFloat32( px - r ) )
            vy.add( SystemConvertFloat32( py - r ) )
            vx.add( SystemConvertFloat32( px - r ) )
            vy.add( SystemConvertFloat32( py + r ) )
            c.fillPolygon( vx, vy, drawCol )
            ret
        }

        # 菱形 / 瘦菱形
        if m == DrawTypes.MK_DIAMOND || m == DrawTypes.MK_THIN_DIAMOND
        {
            Float32 hw = SystemConvertFloat32( r )
            if m == DrawTypes.MK_THIN_DIAMOND { hw = hw * 0.55f }
            vx.add( SystemConvertFloat32( px ) )
            vy.add( SystemConvertFloat32( py - r ) )
            vx.add( SystemConvertFloat32( px ) + hw )
            vy.add( SystemConvertFloat32( py ) )
            vx.add( SystemConvertFloat32( px ) )
            vy.add( SystemConvertFloat32( py + r ) )
            vx.add( SystemConvertFloat32( px ) - hw )
            vy.add( SystemConvertFloat32( py ) )
            c.fillPolygon( vx, vy, drawCol )
            ret
        }

        # 正多边形
        if m == DrawTypes.MK_PENTAGON
        {
            DrawMath.polygonVertices( px, py, r, 5, -1.5707963f, vx, vy )
            c.fillPolygon( vx, vy, drawCol )
            ret
        }
        if m == DrawTypes.MK_HEX1
        {
            DrawMath.polygonVertices( px, py, r, 6, -1.5707963f, vx, vy )
            c.fillPolygon( vx, vy, drawCol )
            ret
        }
        if m == DrawTypes.MK_HEX2
        {
            DrawMath.polygonVertices( px, py, r, 6, 0.0f, vx, vy )
            c.fillPolygon( vx, vy, drawCol )
            ret
        }
        if m == DrawTypes.MK_OCTAGON
        {
            DrawMath.polygonVertices( px, py, r, 8, 0.3926991f, vx, vy )
            c.fillPolygon( vx, vy, drawCol )
            ret
        }

        # 五角星：10 顶点，外 r / 内 0.45r 交替
        if m == DrawTypes.MK_STAR
        {
            Float32 outer = SystemConvertFloat32( r )
            Float32 inner = outer * 0.45f
            Int32 k = 0
            while k < 10
            {
                Float32 rad = outer
                if k % 2 == 1 { rad = inner }
                Float32 a = -1.5707963f + SystemConvertFloat32( k ) * 0.62831853f
                vx.add( SystemConvertFloat32( px ) + rad * DrawTypes.cos( a ) )
                vy.add( SystemConvertFloat32( py ) + rad * DrawTypes.sin( a ) )
                k = k + 1
            }
            c.fillPolygon( vx, vy, drawCol )
            ret
        }

        # 实心加号：竖条 + 横条
        if m == DrawTypes.MK_PLUS_FILLED
        {
            Int32 bw = r / 2 + 1
            c.fillRect( px - bw, py - r, bw * 2 + 1, r * 2 + 1, drawCol )
            c.fillRect( px - r, py - bw, r * 2 + 1, bw * 2 + 1, drawCol )
            ret
        }

        # 实心叉：两条粗对角线
        if m == DrawTypes.MK_X_FILLED
        {
            Int32 bw = r / 2 + 1
            c.lineEx( px - r, py - r, px + r, py + r, drawCol, DrawTypes.LTY_SOLID, bw )
            c.lineEx( px - r, py + r, px + r, py - r, drawCol, DrawTypes.LTY_SOLID, bw )
            ret
        }

        # 三叉（1/2/3/4）
        if m == DrawTypes.MK_TRIDOWN
        {
            c.line( px, py, px, py + r, drawCol )
            c.line( px, py, px - r, py - r, drawCol )
            c.line( px, py, px + r, py - r, drawCol )
            ret
        }
        if m == DrawTypes.MK_TRIUP
        {
            c.line( px, py, px, py - r, drawCol )
            c.line( px, py, px - r, py + r, drawCol )
            c.line( px, py, px + r, py + r, drawCol )
            ret
        }
        if m == DrawTypes.MK_TRILEFT
        {
            c.line( px, py, px - r, py, drawCol )
            c.line( px, py, px + r, py - r, drawCol )
            c.line( px, py, px + r, py + r, drawCol )
            ret
        }
        if m == DrawTypes.MK_TRIRIGHT
        {
            c.line( px, py, px + r, py, drawCol )
            c.line( px, py, px - r, py - r, drawCol )
            c.line( px, py, px - r, py + r, drawCol )
            ret
        }
    }

    # 一串 marker（兼容旧签名：统一大小 / 颜色 / 不透明）
    public static void markerSeries( DrawCanvas c, PlotFrame f, List<Float32> xs, List<Float32> ys, Int32 n, Int32 mk, Int32 size, Int32 color )
    {
        ChartParts.markerSeries( c, f, xs, ys, n, mk, size, color, null, null, 1.0f )
    }

    # 全参：sizes/colors 可空（空 → 统一值）；sizes 逐点半径 1..8；alpha 0..1
    public static void markerSeries( DrawCanvas c, PlotFrame f, List<Float32> xs, List<Float32> ys, Int32 n, Int32 mk, Int32 size, Int32 color, List<Float32> sizes, List<Int32> colors, Float32 alpha )
    {
        Int32 i = 0
        while i < n
        {
            Int32 r = size
            if sizes != null && i < sizes.length
            {
                r = sizes._getItem_( i ) as Int32
            }
            Int32 col = color
            if colors != null && i < colors.length
            {
                col = colors._getItem_( i )
            }
            ChartParts.marker( c, f.mapX( xs._getItem_( i ) ), f.mapY( ys._getItem_( i ) ), r, mk, col, alpha )
            i = i + 1
        }
    }

    # 遗留：单个点标记（PCH_* / MK_*，直接走 marker）
    public static void point( DrawCanvas c, Int32 px, Int32 py, Int32 symbol, Int32 scale, Int32 color )
    {
        ChartParts.marker( c, px, py, scale, symbol, color )
    }

    # 一串点标记（遗留别名 → markerSeries）
    public static void pointSeries( DrawCanvas c, PlotFrame f, List<Float32> xs, List<Float32> ys, Int32 n, Int32 symbol, Int32 scale, Int32 color )
    {
        ChartParts.markerSeries( c, f, xs, ys, n, symbol, scale, color )
    }

    # 一串实心圆点（散点 / 折线节点）
    public static void dotSeries( DrawCanvas c, PlotFrame f, List<Float32> xs, List<Float32> ys, Int32 n, Int32 radius, Int32 color )
    {
        Int32 i = 0
        while i < n
        {
            c.fillCircle( f.mapX( xs._getItem_( i ) ), f.mapY( ys._getItem_( i ) ), radius, color )
            i = i + 1
        }
    }

    # 折线（逐段 lineEx，支持线型 / 线宽）；dotRadius>0 时在每个数据点画实心点
    public static void lineSeries( DrawCanvas c, PlotFrame f, List<Float32> xs, List<Float32> ys, Int32 n, Int32 lty, Int32 width, Int32 color, Int32 dotRadius, Int32 dotColor )
    {
        Int32 i = 0
        while i < n - 1
        {
            c.lineEx( f.mapX( xs._getItem_( i ) ), f.mapY( ys._getItem_( i ) ), f.mapX( xs._getItem_( i + 1 ) ), f.mapY( ys._getItem_( i + 1 ) ), color, lty, width )
            i = i + 1
        }
        if dotRadius > 0
        {
            i = 0
            while i < n
            {
                c.fillCircle( f.mapX( xs._getItem_( i ) ), f.mapY( ys._getItem_( i ) ), dotRadius, dotColor )
                i = i + 1
            }
        }
    }

    # 阶梯线：先水平到下一点 x，再垂直到下一点 y
    public static void stepSeries( DrawCanvas c, PlotFrame f, List<Float32> xs, List<Float32> ys, Int32 n, Int32 lty, Int32 width, Int32 color )
    {
        Int32 i = 0
        while i < n - 1
        {
            Int32 ax = f.mapX( xs._getItem_( i ) )
            Int32 ay = f.mapY( ys._getItem_( i ) )
            Int32 bx = f.mapX( xs._getItem_( i + 1 ) )
            Int32 by = f.mapY( ys._getItem_( i + 1 ) )
            c.lineEx( ax, ay, bx, ay, color, lty, width )
            c.lineEx( bx, ay, bx, by, color, lty, width )
            i = i + 1
        }
    }

    # 参考线 y = slope*x + intercept（横贯绘图区）
    public static void refLine( DrawCanvas c, PlotFrame f, Float32 slope, Float32 intercept, Int32 lty, Int32 width, Int32 color )
    {
        Int32 ay = f.mapY( slope * f.x.lo + intercept )
        Int32 by = f.mapY( slope * f.x.hi + intercept )
        c.lineEx( f.left(), ay, f.right(), by, color, lty, width )
    }

    # 最小二乘拟合线（斜率不可估时静默跳过）
    public static void fitLine( DrawCanvas c, PlotFrame f, List<Float32> xs, List<Float32> ys, Int32 lty, Int32 width, Int32 color )
    {
        LineFit fit = PlotData.linearFit( xs, ys )
        if fit == null { ret }
        ChartParts.refLine( c, f, fit.slope, fit.intercept, lty, width, color )
    }

    # ── 分类图 ─────────────────────────────────────────────────────────────

    # 柱：每根占一个 slot，宽 slot*ratio；color<0 时用调色板；
    # showValues 柱顶标值；showLabels 柱底标类目
    public static void bars( DrawCanvas c, PlotFrame f, List<Float32> values, List<string> labels, Int32 color, Float32 ratio, bool showValues, bool showLabels, Int32 fg )
    {
        Int32 n = values.length
        if n == 0 { ret }
        Float32 slot = SystemConvertFloat32( f.width() ) / SystemConvertFloat32( n )
        Float32 bwf = slot * ratio
        if bwf < 2.0f { bwf = 2.0f }
        Int32 bw = bwf as Int32
        Int32 baseY = f.bottom()
        Int32 k = 0
        while k < n
        {
            Float32 v = values._getItem_( k )
            Int32 by = f.mapY( v )
            if by > baseY { by = baseY }
            Int32 bh = baseY - by + 1
            Int32 bx = ( SystemConvertFloat32( f.left() ) + SystemConvertFloat32( k ) * slot + ( slot - bwf ) * 0.5f ) as Int32
            Int32 col = color
            if col < 0 { col = DrawTypes.palette( k ) }
            c.fillRect( bx, by, bw, bh, col )
            if showValues
            {
                string vl = DrawMath.format( v )
                c.text( bx + bw / 2 - vl.length * 2, by - 13, vl, fg )
            }
            if showLabels && labels != null && k < labels.length
            {
                string lab = labels._getItem_( k )
                c.text( bx + bw / 2 - lab.length * 2, baseY + 6, lab, fg )
            }
            k = k + 1
        }
    }

    # 直方图柱（竖向）：每箱一个 slot；bottoms 非空时逐箱覆盖统一 base；
    # ratio=rwidth；align 控制柱心在 slot 内左/中/右；outline 给 stepfilled 勾边。
    public static void histBars( DrawCanvas c, PlotFrame f, List<Float32> values, List<Float32> bottoms, Float32 baseline, List<string> labels, Int32 color, Float32 ratio, Int32 align, bool outline, Int32 fg )
    {
        Int32 n = values.length
        if n == 0 { ret }
        Float32 slotF = SystemConvertFloat32( f.width() ) / SystemConvertFloat32( n )
        Float32 bwF = slotF * ratio
        if bwF < 2.0f { bwF = 2.0f }
        if bwF > slotF { bwF = slotF }
        Int32 bw = bwF as Int32
        if bw < 1 { bw = 1 }

        Float32 shift = 0.0f
        if align == DrawTypes.HIST_ALIGN_LEFT
        {
            shift = ( bwF - slotF ) * 0.5f
        }
        if align == DrawTypes.HIST_ALIGN_RIGHT
        {
            shift = ( slotF - bwF ) * 0.5f
        }

        Int32 k = 0
        while k < n
        {
            Float32 v = values._getItem_( k )
            Float32 b = baseline
            if bottoms != null && k < bottoms.length
            {
                b = bottoms._getItem_( k )
            }
            Float32 cxF = f.mapXF( SystemConvertFloat32( k ) ) + shift
            Float32 bxF = cxF - bwF * 0.5f
            Int32 bx = bxF as Int32
            if bx < f.left() { bx = f.left() }
            if bx + bw > f.right() { bx = f.right() - bw }

            Int32 y0 = f.mapY( b )
            Int32 y1 = f.mapY( b + v )
            if y1 > y0
            {
                Int32 tmp = y0
                y0 = y1
                y1 = tmp
            }
            Int32 by = y1
            if by < f.top() { by = f.top() }
            Int32 bh = y0 - y1 + 1
            if bh < 1 { bh = 1 }

            Int32 col = color
            if col < 0 { col = DrawTypes.palette( k ) }
            c.fillRect( bx, by, bw, bh, col )
            if outline
            {
                c.rect( bx, by, bw, bh, fg )
            }
            if labels != null && k < labels.length
            {
                string lab = labels._getItem_( k )
                c.text( bx + bw / 2 - lab.length * 2, f.bottom() + 6, lab, fg )
            }
            k = k + 1
        }
    }

    # 直方图柱（横向）：orientation=HIST_HORIZONTAL 时用数值 x 轴 + 类目 y 轴
    public static void histBarsH( DrawCanvas c, PlotFrame f, List<Float32> values, List<Float32> bottoms, Float32 baseline, List<string> labels, Int32 color, Float32 ratio, Int32 align, bool outline, Int32 fg )
    {
        Int32 n = values.length
        if n == 0 { ret }
        Float32 slotF = SystemConvertFloat32( f.height() ) / SystemConvertFloat32( n )
        Float32 bhF = slotF * ratio
        if bhF < 2.0f { bhF = 2.0f }
        if bhF > slotF { bhF = slotF }
        Int32 bh = bhF as Int32
        if bh < 1 { bh = 1 }

        Float32 shift = 0.0f
        if align == DrawTypes.HIST_ALIGN_LEFT
        {
            shift = ( bhF - slotF ) * 0.5f
        }
        if align == DrawTypes.HIST_ALIGN_RIGHT
        {
            shift = ( slotF - bhF ) * 0.5f
        }

        Int32 k = 0
        while k < n
        {
            Float32 v = values._getItem_( k )
            Float32 b = baseline
            if bottoms != null && k < bottoms.length
            {
                b = bottoms._getItem_( k )
            }
            Float32 cyF = f.mapYF( SystemConvertFloat32( k ) ) + shift
            Float32 byF = cyF - bhF * 0.5f
            Int32 by = byF as Int32
            if by < f.top() { by = f.top() }
            if by + bh > f.bottom() { by = f.bottom() - bh }

            Int32 x0 = f.mapX( b )
            Int32 x1 = f.mapX( b + v )
            if x1 < x0
            {
                Int32 tmp = x0
                x0 = x1
                x1 = tmp
            }
            Int32 bx = x0
            if bx < f.left() { bx = f.left() }
            Int32 bw = x1 - x0 + 1
            if bx + bw > f.right() { bw = f.right() - bx }
            if bw < 1 { bw = 1 }

            Int32 col = color
            if col < 0 { col = DrawTypes.palette( k ) }
            c.fillRect( bx, by, bw, bh, col )
            if outline
            {
                c.rect( bx, by, bw, bh, fg )
            }
            if labels != null && k < labels.length
            {
                string lab = labels._getItem_( k )
                c.text( f.left() - lab.length * DrawTypes.GLYPH_ADVANCE - 6, by + bh / 2 - 2, lab, fg )
            }
            k = k + 1
        }
    }

    # 箱线：每组一个 slot；须分上下两段，箱体填充 + 描边，中位线单独配色
    public static void boxplot( DrawCanvas c, PlotFrame f, BoxData d, Int32 fg, Int32 medianColor )
    {
        Int32 n = d.groups.length
        if n == 0 { ret }
        Float32 slot = SystemConvertFloat32( f.width() ) / SystemConvertFloat32( n )
        Float32 bwf = slot * 0.5f
        if bwf < 4.0f { bwf = 4.0f }
        Int32 baseY = f.bottom()
        Int32 g = 0
        while g < n
        {
            BoxGroup bg = d.groups._getItem_( g )
            List<Float32> q = bg.q
            if q.length >= 5
            {
                Int32 cx = ( SystemConvertFloat32( f.left() ) + SystemConvertFloat32( g ) * slot + slot * 0.5f ) as Int32
                Int32 halfW = ( bwf * 0.5f ) as Int32
                Int32 yMin = f.mapY( q._getItem_( 0 ) )
                Int32 yMax = f.mapY( q._getItem_( 4 ) )
                Int32 yQ1 = f.mapY( q._getItem_( 1 ) )
                Int32 yQ3 = f.mapY( q._getItem_( 3 ) )
                Int32 yMd = f.mapY( q._getItem_( 2 ) )
                c.line( cx, yMin, cx, yQ1, fg )
                c.line( cx, yQ3, cx, yMax, fg )
                c.line( cx - 4, yMin, cx + 4, yMin, fg )
                c.line( cx - 4, yMax, cx + 4, yMax, fg )
                Int32 bh = yQ1 - yQ3
                if bh < 1 { bh = 1 }
                c.fillRect( cx - halfW, yQ3, halfW * 2 + 1, bh, DrawTypes.palette( g ) )
                c.rect( cx - halfW, yQ3, halfW * 2 + 1, bh, fg )
                c.line( cx - halfW, yMd, cx + halfW, yMd, medianColor )
                if bg.text.length > 0
                {
                    c.text( cx - bg.text.length * 2, baseY + 6, bg.text, fg )
                }
            }
            g = g + 1
        }
    }

    # 饼：逐片填充 + 每片起始半径线 + 外圆描边
    public static void pie( DrawCanvas c, PieData d, Int32 fg )
    {
        Float32 rf = SystemConvertFloat32( d.r )
        Float32 cxf = SystemConvertFloat32( d.cx )
        Float32 cyf = SystemConvertFloat32( d.cy )
        Int32 i = 0
        while i < d.slices.length
        {
            PieSlice s = d.slices._getItem_( i )
            if s.frac > 0.0005f
            {
                c.pieSlice( d.cx, d.cy, d.r, s.a0, s.a1, DrawTypes.palette( s.index ) )
                Int32 ex = ( cxf + rf * DrawTypes.cos( s.a0 ) ) as Int32
                Int32 ey = ( cyf + rf * DrawTypes.sin( s.a0 ) ) as Int32
                c.line( d.cx, d.cy, ex, ey, fg )
            }
            i = i + 1
        }
        c.circle( d.cx, d.cy, d.r, fg )
    }

    # ── 图例 ───────────────────────────────────────────────────────────────

    # 图例：按 DrawTypes.LEGEND_* 定位到绘图区四角
    public static void legend( DrawCanvas c, PlotFrame f, LegendData d, Int32 pos, Int32 fg )
    {
        Int32 n = d.count()
        if n == 0 { ret }
        Int32 lx = f.left() + 10
        Int32 ly = f.top() + 10
        if pos == DrawTypes.LEGEND_TOPRIGHT || pos == DrawTypes.LEGEND_BOTTOMRIGHT
        {
            lx = f.right() - d.widest() - 8
        }
        if pos == DrawTypes.LEGEND_BOTTOMLEFT || pos == DrawTypes.LEGEND_BOTTOMRIGHT
        {
            ly = f.bottom() - n * 16 - 8
        }
        if ly < f.top() { ly = f.top() }
        ChartParts.legendAt( c, lx, ly, d, fg )
    }

    # 图例：指定锚点（色块 9×9 + 标签，行距 16）
    public static void legendAt( DrawCanvas c, Int32 x, Int32 y, LegendData d, Int32 fg )
    {
        Int32 i = 0
        Int32 ly = y
        while i < d.count()
        {
            LegendEntry e = d.entries._getItem_( i )
            if e.marker != DrawTypes.MK_NONE
            {
                ChartParts.marker( c, x + 4, ly + 6, 4, e.marker, e.color )
            }
            else
            {
                c.fillRect( x, ly + 2, 9, 9, e.color )
            }
            c.text( x + 14, ly, e.text, fg )
            ly = ly + 16
            i = i + 1
        }
    }

    # ── doc/27 P3：多序列柱 / 堆叠面积 / 热力 / 表格（渲染小件）──
    # 为什么添加：既有 bars 只画单序列类目柱，无多序列分组/堆叠、无连续色带
    # 网格、无表格快照；本层职责是「汇总结构 → 像素」，归属此处（doc/27 D7）。

    # 分组柱：每组一个 slot，组内按序列并列（R barplot beside=TRUE）
    public static void barsGrouped( DrawCanvas c, PlotFrame f, BarsGroupData d, Int32 fg )
    {
        Int32 groups = 0
        if d.groupLabels != null { groups = d.groupLabels.length }
        Int32 count = 0
        if d.series != null { count = d.series.length }
        if groups < 1 || count < 1 { ret }
        Int32 slot = ( f.right() - f.left() + 1 ) / groups
        if slot < 2 { ret }
        Int32 inGroup = slot * 7 / 10
        if inGroup < 1 { inGroup = 1 }
        Int32 barW = inGroup / count
        if barW < 1 { barW = 1 }
        Int32 baseY = f.mapY( 0.0f )
        Int32 g = 0
        while g < groups
        {
            Int32 slotX = f.left() + slot * g + ( slot - inGroup ) / 2
            Int32 si = 0
            while si < count
            {
                List<Float32> s = d.series._getItem_( si )
                if g < s.length
                {
                    Float32 v = s._getItem_( g )
                    Int32 by = f.mapY( v )
                    Int32 x0 = slotX + barW * si
                    if by <= baseY
                    {
                        c.fillRect( x0, by, barW, baseY - by + 1, DrawTypes.palette( si ) )
                    }
                    else
                    {
                        c.fillRect( x0, baseY, barW, by - baseY + 1, DrawTypes.palette( si ) )
                    }
                }
                si = si + 1
            }
            string lab = d.groupLabels._getItem_( g )
            if lab != null && lab.length > 0
            {
                c.text( slotX + inGroup / 2 - lab.length * 2, f.bottom() + 6, lab, fg )
            }
            g = g + 1
        }
    }

    # 堆叠柱：同槽纵向累计（R barplot 默认 stacked）
    public static void barsStacked( DrawCanvas c, PlotFrame f, BarsGroupData d, Int32 fg )
    {
        Int32 groups = 0
        if d.groupLabels != null { groups = d.groupLabels.length }
        Int32 count = 0
        if d.series != null { count = d.series.length }
        if groups < 1 || count < 1 { ret }
        Int32 slot = ( f.right() - f.left() + 1 ) / groups
        if slot < 1 { ret }
        Int32 barW = slot * 7 / 10
        if barW < 1 { barW = 1 }
        Int32 baseY = f.mapY( 0.0f )
        Int32 g = 0
        while g < groups
        {
            Int32 slotX = f.left() + slot * g + ( slot - barW ) / 2
            Float32 acc = 0.0f
            Int32 si = 0
            while si < count
            {
                List<Float32> s = d.series._getItem_( si )
                if g < s.length
                {
                    Float32 v = s._getItem_( g )
                    Int32 yTop = f.mapY( acc + v )
                    Int32 yBot = f.mapY( acc )
                    if yBot >= yTop
                    {
                        c.fillRect( slotX, yTop, barW, yBot - yTop + 1, DrawTypes.palette( si ) )
                    }
                    acc = acc + v
                }
                si = si + 1
            }
            string lab = d.groupLabels._getItem_( g )
            if lab != null && lab.length > 0
            {
                c.text( slotX + barW / 2 - lab.length * 2, f.bottom() + 6, lab, fg )
            }
            g = g + 1
        }
    }

    # 堆叠面积：逐层 fillPolygon（顶边正序 + 底边逆序），再描顶层边线
    public static void areaSeries( DrawCanvas c, PlotFrame f, AreaData d )
    {
        Int32 count = 0
        if d.series != null { count = d.series.length }
        if count < 1 { ret }
        Int32 n = 0
        Int32 si = 0
        while si < count
        {
            Int32 len = d.series._getItem_( si ).length
            if len > n { n = len }
            si = si + 1
        }
        if n < 1 { ret }
        # cum[si][i] = 前 si+1 层第 i 点累计和（短序列补 0）
        List<List<Float32>> cum = List<List<Float32>>()
        Int32 q = 0
        while q < n
        {
            Float32 acc = 0.0f
            List<Float32> row = List<Float32>()
            Int32 s2 = 0
            while s2 < count
            {
                List<Float32> s = d.series._getItem_( s2 )
                if q < s.length { acc = acc + s._getItem_( q ) }
                row.add( acc )
                s2 = s2 + 1
            }
            cum.add( row )
            q = q + 1
        }
        Int32 sIdx = 0
        while sIdx < count
        {
            # top[i] = 前 sIdx+1 层在第 i 点的累计和（cum 按点建行，此处转置取列）
            List<Float32> top = List<Float32>()
            Int32 i3 = 0
            while i3 < n
            {
                top.add( cum._getItem_( i3 )._getItem_( sIdx ) )
                i3 = i3 + 1
            }
            List<Float32> px = List<Float32>()
            List<Float32> py = List<Float32>()
            Int32 i = 0
            while i < n
            {
                Float32 xv = SystemConvertFloat32( i )
                if d.xs != null && i < d.xs.length { xv = d.xs._getItem_( i ) }
                px.add( SystemConvertFloat32( f.mapX( xv ) ) )
                py.add( SystemConvertFloat32( f.mapY( top._getItem_( i ) ) ) )
                i = i + 1
            }
            # 底边逆序（首层底边为 0 基线）
            Int32 j = n - 1
            while j >= 0
            {
                Float32 xv2 = SystemConvertFloat32( j )
                if d.xs != null && j < d.xs.length { xv2 = d.xs._getItem_( j ) }
                Float32 bv = 0.0f
                if sIdx > 0 { bv = cum._getItem_( j )._getItem_( sIdx - 1 ) }
                px.add( SystemConvertFloat32( f.mapX( xv2 ) ) )
                py.add( SystemConvertFloat32( f.mapY( bv ) ) )
                j = j - 1
            }
            c.fillPolygon( px, py, DrawTypes.palette( sIdx + 1 ) )
            # 描顶边（相邻像素连线）
            Int32 t = 1
            while t < n
            {
                c.line( px._getItem_( t - 1 ) as Int32, py._getItem_( t - 1 ) as Int32, px._getItem_( t ) as Int32, py._getItem_( t ) as Int32, DrawTypes.palette( sIdx + 1 ) )
                t = t + 1
            }
            sIdx = sIdx + 1
        }
    }

    # 热力网格：逐格色块（RdBu 色带归一）+ 行列标签
    public static void heatmap( DrawCanvas c, PlotFrame f, HeatGridData d, Int32 fg )
    {
        if d == null || d.rows < 1 || d.cols < 1 { ret }
        Int32 iw = ( f.right() - f.left() + 1 ) / d.cols
        Int32 ih = ( f.bottom() - f.top() + 1 ) / d.rows
        if iw < 1 { iw = 1 }
        if ih < 1 { ih = 1 }
        Float32 span = d.maxV - d.minV
        Int32 r = 0
        while r < d.rows
        {
            Int32 q2 = 0
            while q2 < d.cols
            {
                if d.values != null && r * d.cols + q2 < d.values.length
                {
                    Float32 t = 0.0f
                    if span > 0.0f { t = ( d.values._getItem_( r * d.cols + q2 ) - d.minV ) / span }
                    c.fillRect( f.left() + iw * q2, f.top() + ih * r, iw, ih, DrawTypes.heatColor( t ) )
                }
                q2 = q2 + 1
            }
            r = r + 1
        }
        # 列标签（底部，放得下才画）
        if d.colLabels != null
        {
            Int32 q3 = 0
            while q3 < d.cols && q3 < d.colLabels.length
            {
                string lab = d.colLabels._getItem_( q3 )
                if lab != null && lab.length > 0 && lab.length * 2 < iw + 6
                {
                    c.text( f.left() + iw * q3 + iw / 2 - lab.length * 2, f.bottom() + 6, lab, fg )
                }
                q3 = q3 + 1
            }
        }
        # 行标签（左侧，放得下才画）
        if d.rowLabels != null
        {
            Int32 r2 = 0
            while r2 < d.rows && r2 < d.rowLabels.length
            {
                string lab2 = d.rowLabels._getItem_( r2 )
                if lab2 != null && lab2.length > 0 && lab2.length * DrawTypes.GLYPH_ADVANCE < ih + 10
                {
                    c.text( f.left() - 6 - lab2.length * DrawTypes.GLYPH_ADVANCE, f.top() + ih * r2 + ih / 2 - 2, lab2, fg )
                }
                r2 = r2 + 1
            }
        }
    }

    # 表格快照：表头黑底白字 + 斑马纹 + 网格线（Excel 预览风）
    public static void tableGrid( DrawCanvas c, PlotFrame f, TableGridData d, Int32 fg )
    {
        if d == null || d.colCount < 1 || d.cells == null { ret }
        Int32 rows = d.rowCount + 1
        Int32 rowH = ( f.bottom() - f.top() + 1 ) / rows
        Int32 colW = ( f.right() - f.left() + 1 ) / d.colCount
        if rowH < 1 { rowH = 1 }
        if colW < 1 { colW = 1 }
        Int32 x0 = f.left()
        Int32 y0 = f.top()
        # 表头底色
        c.fillRect( x0, y0, colW * d.colCount, rowH, DrawTypes.black() )
        # 数据行斑马纹（奇数行浅灰）
        Int32 r = 0
        while r < d.rowCount
        {
            if r % 2 == 1
            {
                c.fillRect( x0, y0 + rowH * ( r + 1 ), colW * d.colCount, rowH, DrawTypes.rgb( 245, 245, 245 ) )
            }
            r = r + 1
        }
        # 网格线
        Int32 q4 = 0
        while q4 <= d.colCount
        {
            c.line( x0 + colW * q4, y0, x0 + colW * q4, y0 + rowH * rows, fg )
            q4 = q4 + 1
        }
        Int32 rr = 0
        while rr <= rows
        {
            c.line( x0, y0 + rowH * rr, x0 + colW * d.colCount, y0 + rowH * rr, fg )
            rr = rr + 1
        }
        # 表头文本（白字）
        if d.headers != null
        {
            Int32 q5 = 0
            while q5 < d.colCount && q5 < d.headers.length
            {
                string h = d.headers._getItem_( q5 )
                if h != null
                {
                    c.text( x0 + colW * q5 + 6, y0 + 4, h, DrawTypes.white() )
                }
                q5 = q5 + 1
            }
        }
        # 数据文本
        Int32 r3 = 0
        while r3 < d.rowCount
        {
            Int32 q6 = 0
            while q6 < d.colCount
            {
                Int32 idx = r3 * d.colCount + q6
                if idx < d.cells.length
                {
                    string v = d.cells._getItem_( idx )
                    if v != null
                    {
                        c.text( x0 + colW * q6 + 6, y0 + rowH * ( r3 + 1 ) + 4, v, fg )
                    }
                }
                q6 = q6 + 1
            }
            r3 = r3 + 1
        }
    }
}
