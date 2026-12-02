# =========================================================================
# drawing/DrawRaster.sl —— 软件光栅（渲染层 · DrawCanvas 的 SOFTWARE 后端）
#
# 分层定位：渲染层。只认「一段 RGBA8 原生缓冲 + 宽高 + 像素坐标」，不认图表。
#   · 不依赖窗口 / GL / GDI，是无头环境、wasm、PNG 落盘（PyPlot.savefig）的像素来源
#   · 全部为无状态静态函数，px == 0 时静默返回；越界像素一律丢弃
#   · 坐标一律 Int32；需要 Float32 顶点的多边形仍以 Float32 列表输入（扫描线求交需要小数）
#
# 像素契约（与 DrawPixels 一致）：RGBA8 top-down、alpha 恒 255、颜色打包 0x00RRGGBB。
# 算法来源：line / fillPolygon / fillCircle 沿用原 StatsPlot.PlotCanvas 已验证实现，
#           ellipse / arc / linePattern 为统一后端时补齐。
# =========================================================================

import Core;
import Std;

public class DrawRaster
{
    # ── 单像素 ─────────────────────────────────────────────

    # 写一像素（越界 / 空缓冲忽略）
    public static void put( Int64 px, Int32 w, Int32 h, Int32 x, Int32 y, Int32 c )
    {
        if px == 0 { ret }
        if x < 0 || y < 0 { ret }
        if x >= w || y >= h { ret }
        Int32 idx = ( y * w + x ) * 4
        Memory.writeI8( px, idx, DrawTypes.redOf( c ) )
        Memory.writeI8( px, idx + 1, DrawTypes.greenOf( c ) )
        Memory.writeI8( px, idx + 2, DrawTypes.blueOf( c ) )
        Memory.writeI8( px, idx + 3, 255 )
    }

    # ── 整块 ───────────────────────────────────────────────

    public static void fill( Int64 px, Int32 w, Int32 h, Int32 c )
    {
        if px == 0 { ret }
        Int32 rr = DrawTypes.redOf( c )
        Int32 gg = DrawTypes.greenOf( c )
        Int32 bb = DrawTypes.blueOf( c )
        Int32 total = w * h
        Int32 i = 0
        while i < total
        {
            Int32 idx = i * 4
            Memory.writeI8( px, idx, rr )
            Memory.writeI8( px, idx + 1, gg )
            Memory.writeI8( px, idx + 2, bb )
            Memory.writeI8( px, idx + 3, 255 )
            i = i + 1
        }
    }

    public static void fillRect( Int64 px, Int32 w, Int32 h, Int32 x, Int32 y, Int32 rw, Int32 rh, Int32 c )
    {
        Int32 y0 = y
        if y0 < 0 { y0 = 0 }
        Int32 y1 = y + rh
        if y1 > h { y1 = h }
        Int32 x0 = x
        if x0 < 0 { x0 = 0 }
        Int32 x1 = x + rw
        if x1 > w { x1 = w }
        Int32 yy = y0
        while yy < y1
        {
            Int32 xx = x0
            while xx < x1
            {
                DrawRaster.put( px, w, h, xx, yy, c )
                xx = xx + 1
            }
            yy = yy + 1
        }
    }

    # ── 直线 ───────────────────────────────────────────────

    # Bresenham 直线
    public static void line( Int64 px, Int32 w, Int32 h, Int32 x0, Int32 y0, Int32 x1, Int32 y1, Int32 c )
    {
        Int32 ax = x0
        Int32 ay = y0
        Int32 bx = x1
        Int32 by = y1
        Int32 dx = bx - ax
        Int32 dy = by - ay
        Int32 adx = dx
        if adx < 0 { adx = 0 - adx }
        Int32 ady = dy
        if ady < 0 { ady = 0 - ady }
        Int32 sx = 1
        if dx < 0 { sx = -1 }
        Int32 sy = 1
        if dy < 0 { sy = -1 }
        Int32 err = adx - ady
        Int32 negA = 0 - ady
        Int32 guard = 0
        Int32 maxStep = adx + ady + 2
        while guard < maxStep
        {
            DrawRaster.put( px, w, h, ax, ay, c )
            if ax == bx && ay == by
            {
                break
            }
            Int32 e2 = err * 2
            if e2 > negA
            {
                err = err - ady
                ax = ax + sx
            }
            if e2 < adx
            {
                err = err + adx
                ay = ay + sy
            }
            guard = guard + 1
        }
    }

    # 带线型的直线（style 取 DrawTypes.LTY_*；按步进计数“跳写”，节距为像素数）
    public static void linePattern( Int64 px, Int32 w, Int32 h, Int32 x0, Int32 y0, Int32 x1, Int32 y1, Int32 c, Int32 style )
    {
        if style == DrawTypes.LTY_SOLID
        {
            DrawRaster.line( px, w, h, x0, y0, x1, y1, c )
            ret
        }
        Int32 ax = x0
        Int32 ay = y0
        Int32 dx = x1 - ax
        Int32 dy = y1 - ay
        Int32 adx = dx
        if adx < 0 { adx = 0 - adx }
        Int32 ady = dy
        if ady < 0 { ady = 0 - ady }
        Int32 sx = 1
        if dx < 0 { sx = -1 }
        Int32 sy = 1
        if dy < 0 { sy = -1 }
        Int32 err = adx - ady
        Int32 negA = 0 - ady
        Int32 guard = 0
        Int32 maxStep = adx + ady + 2
        Int32 k = 0
        while guard < maxStep
        {
            if DrawRaster.patternOn( k, style )
            {
                DrawRaster.put( px, w, h, ax, ay, c )
            }
            if ax == x1 && ay == y1
            {
                break
            }
            Int32 e2 = err * 2
            if e2 > negA
            {
                err = err - ady
                ax = ax + sx
            }
            if e2 < adx
            {
                err = err + adx
                ay = ay + sy
            }
            guard = guard + 1
            k = k + 1
        }
    }

    # 第 k 步是否落笔
    static bool patternOn( Int32 k, Int32 style )
    {
        if style == DrawTypes.LTY_DOTTED
        {
            ret k % 3 == 0
        }
        if style == DrawTypes.LTY_DASHDOT
        {
            Int32 m = k % 8
            if m < 3 { ret true }
            ret m == 4
        }
        # LTY_DASHED：4 落 4 空
        ret ( k / 4 ) % 2 == 0
    }

    # 矩形描边
    public static void rect( Int64 px, Int32 w, Int32 h, Int32 x, Int32 y, Int32 rw, Int32 rh, Int32 c )
    {
        if rw <= 0 || rh <= 0 { ret }
        DrawRaster.line( px, w, h, x, y, x + rw - 1, y, c )
        DrawRaster.line( px, w, h, x, y + rh - 1, x + rw - 1, y + rh - 1, c )
        DrawRaster.line( px, w, h, x, y, x, y + rh - 1, c )
        DrawRaster.line( px, w, h, x + rw - 1, y, x + rw - 1, y + rh - 1, c )
    }

    # ── 圆 / 椭圆 ──────────────────────────────────────────

    # 中点圆描边（八分对称）
    public static void circle( Int64 px, Int32 w, Int32 h, Int32 cx, Int32 cy, Int32 r, Int32 c )
    {
        if r < 0 { ret }
        if r == 0
        {
            DrawRaster.put( px, w, h, cx, cy, c )
            ret
        }
        Int32 x = 0
        Int32 y = r
        Int32 d = 1 - r
        while x <= y
        {
            DrawRaster.put( px, w, h, cx + x, cy + y, c )
            DrawRaster.put( px, w, h, cx - x, cy + y, c )
            DrawRaster.put( px, w, h, cx + x, cy - y, c )
            DrawRaster.put( px, w, h, cx - x, cy - y, c )
            DrawRaster.put( px, w, h, cx + y, cy + x, c )
            DrawRaster.put( px, w, h, cx - y, cy + x, c )
            DrawRaster.put( px, w, h, cx + y, cy - x, c )
            DrawRaster.put( px, w, h, cx - y, cy - x, c )
            if d < 0
            {
                d = d + 2 * x + 3
            }
            else
            {
                d = d + 2 * ( x - y ) + 5
                y = y - 1
            }
            x = x + 1
        }
    }

    # 实心圆（逐行求半宽）
    public static void fillCircle( Int64 px, Int32 w, Int32 h, Int32 cx, Int32 cy, Int32 r, Int32 c )
    {
        if r < 0 { ret }
        Int32 rr = r * r
        Int32 y = cy - r
        while y <= cy + r
        {
            Int32 dy = y - cy
            Int32 xx = r
            while xx > 0 && xx * xx + dy * dy > rr
            {
                xx = xx - 1
            }
            DrawRaster.fillRect( px, w, h, cx - xx, y, 2 * xx + 1, 1, c )
            y = y + 1
        }
    }

    # 中点椭圆描边（判定式放大 4 倍保持整数运算）
    public static void ellipse( Int64 px, Int32 w, Int32 h, Int32 cx, Int32 cy, Int32 rx, Int32 ry, Int32 c )
    {
        if rx < 0 || ry < 0 { ret }
        if rx == 0 && ry == 0
        {
            DrawRaster.put( px, w, h, cx, cy, c )
            ret
        }
        if rx == 0
        {
            DrawRaster.line( px, w, h, cx, cy - ry, cx, cy + ry, c )
            ret
        }
        if ry == 0
        {
            DrawRaster.line( px, w, h, cx - rx, cy, cx + rx, cy, c )
            ret
        }
        Int32 rx2 = rx * rx
        Int32 ry2 = ry * ry
        Int32 x = 0
        Int32 y = ry
        Int32 dx = 0
        Int32 dy = 2 * rx2 * y
        Int32 p = 4 * ry2 - 4 * rx2 * ry + rx2
        while dx < dy
        {
            DrawRaster.put4( px, w, h, cx, cy, x, y, c )
            x = x + 1
            dx = dx + 2 * ry2
            if p < 0
            {
                p = p + 4 * ( dx + ry2 )
            }
            else
            {
                y = y - 1
                dy = dy - 2 * rx2
                p = p + 4 * ( dx - dy + ry2 )
            }
        }
        Int32 t = 2 * x + 1
        Int32 u = y - 1
        p = ry2 * t * t + 4 * rx2 * u * u - 4 * rx2 * ry2
        while y >= 0
        {
            DrawRaster.put4( px, w, h, cx, cy, x, y, c )
            y = y - 1
            dy = dy - 2 * rx2
            if p > 0
            {
                p = p + 4 * ( rx2 - dy )
            }
            else
            {
                x = x + 1
                dx = dx + 2 * ry2
                p = p + 4 * ( dx - dy + rx2 )
            }
        }
    }

    # 实心椭圆（逐行求半宽）
    public static void fillEllipse( Int64 px, Int32 w, Int32 h, Int32 cx, Int32 cy, Int32 rx, Int32 ry, Int32 c )
    {
        if rx < 0 || ry < 0 { ret }
        Int32 rx2 = rx * rx
        Int32 ry2 = ry * ry
        Int32 y = cy - ry
        while y <= cy + ry
        {
            Int32 dy = y - cy
            Int32 xx = rx
            while xx > 0 && xx * xx * ry2 + dy * dy * rx2 > rx2 * ry2
            {
                xx = xx - 1
            }
            DrawRaster.fillRect( px, w, h, cx - xx, y, 2 * xx + 1, 1, c )
            y = y + 1
        }
    }

    # 弧（按角度采样为折线；角度制与 DrawTypes 三角函数一致，单位弧度）
    public static void arc( Int64 px, Int32 w, Int32 h, Int32 cx, Int32 cy, Int32 r, Float32 a0, Float32 a1, Int32 c )
    {
        if r <= 0 { ret }
        Float32 step = 2.0f / SystemConvertFloat32( r )
        if step < 0.05f { step = 0.05f }
        Int32 px0 = cx + ( DrawTypes.cos( a0 ) * SystemConvertFloat32( r ) ) as Int32
        Int32 py0 = cy + ( DrawTypes.sin( a0 ) * SystemConvertFloat32( r ) ) as Int32
        Float32 a = a0 + step
        while a < a1
        {
            Int32 nx = cx + ( DrawTypes.cos( a ) * SystemConvertFloat32( r ) ) as Int32
            Int32 ny = cy + ( DrawTypes.sin( a ) * SystemConvertFloat32( r ) ) as Int32
            DrawRaster.line( px, w, h, px0, py0, nx, ny, c )
            px0 = nx
            py0 = ny
            a = a + step
        }
        Int32 ex = cx + ( DrawTypes.cos( a1 ) * SystemConvertFloat32( r ) ) as Int32
        Int32 ey = cy + ( DrawTypes.sin( a1 ) * SystemConvertFloat32( r ) ) as Int32
        DrawRaster.line( px, w, h, px0, py0, ex, ey, c )
    }

    # ── 多边形 ─────────────────────────────────────────────

    # 多边形描边（顶点 Float32，内部取整；自动闭合）
    public static void polygon( Int64 px, Int32 w, Int32 h, List<Float32> xs, List<Float32> ys, Int32 c )
    {
        Int32 n = xs.length
        if n < 2 { ret }
        Int32 i = 0
        while i < n
        {
            Int32 j = i + 1
            if j >= n { j = 0 }
            DrawRaster.line( px, w, h, xs._getItem_( i ) as Int32, ys._getItem_( i ) as Int32, xs._getItem_( j ) as Int32, ys._getItem_( j ) as Int32, c )
            i = i + 1
        }
    }

    # 多边形扫描线填充（饼图切片 / 箱体；顶点按出现顺序闭合）
    public static void fillPolygon( Int64 px, Int32 w, Int32 h, List<Float32> xs, List<Float32> ys, Int32 c )
    {
        Int32 n = xs.length
        if n < 3
        {
            ret
        }
        Int32 minY = ys._getItem_( 0 ) as Int32
        Int32 maxY = ys._getItem_( 0 ) as Int32
        Int32 i = 0
        while i < n
        {
            Int32 yy = ys._getItem_( i ) as Int32
            if yy < minY { minY = yy }
            if yy > maxY { maxY = yy }
            i = i + 1
        }
        if minY < 0 { minY = 0 }
        if maxY >= h { maxY = h - 1 }
        if maxY < minY { ret }
        Int32 y = minY
        while y <= maxY
        {
            List<Int32> its = List<Int32>()
            Int32 e = 0
            while e < n
            {
                Float32 x0v = xs._getItem_( e )
                Float32 y0v = ys._getItem_( e )
                Int32 e1 = e + 1
                if e1 >= n { e1 = 0 }
                Float32 x1v = xs._getItem_( e1 )
                Float32 y1v = ys._getItem_( e1 )
                Float32 fy = SystemConvertFloat32( y )
                if ( y0v <= fy && fy < y1v ) || ( y1v <= fy && fy < y0v )
                {
                    Float32 den = y1v - y0v
                    if den != 0.0f
                    {
                        Float32 t = ( fy - y0v ) / den
                        Float32 ix = x0v + t * ( x1v - x0v )
                        its.add( ix as Int32 )
                    }
                }
                e = e + 1
            }
            # 交点排序 + 两两成对填充
            Int32 m = its.length
            i = 0
            while i < m
            {
                Int32 j = 0
                while j < m - i - 1
                {
                    if its._getItem_( j ) > its._getItem_( j + 1 )
                    {
                        Int32 t2 = its._getItem_( j )
                        its._setItem_( j, its._getItem_( j + 1 ) )
                        its._setItem_( j + 1, t2 )
                    }
                    j = j + 1
                }
                i = i + 1
            }
            i = 0
            while i + 1 < its.length
            {
                Int32 xa = its._getItem_( i )
                Int32 xb = its._getItem_( i + 1 )
                Int32 xx = xa
                while xx <= xb
                {
                    DrawRaster.put( px, w, h, xx, y, c )
                    xx = xx + 1
                }
                i = i + 2
            }
            y = y + 1
        }
    }

    # ── 内部 ───────────────────────────────────────────────

    # 四分对称落笔（椭圆）
    static void put4( Int64 px, Int32 w, Int32 h, Int32 cx, Int32 cy, Int32 x, Int32 y, Int32 c )
    {
        DrawRaster.put( px, w, h, cx + x, cy + y, c )
        DrawRaster.put( px, w, h, cx - x, cy + y, c )
        DrawRaster.put( px, w, h, cx + x, cy - y, c )
        DrawRaster.put( px, w, h, cx - x, cy - y, c )
    }
}
