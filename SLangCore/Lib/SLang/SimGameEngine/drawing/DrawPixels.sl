# ============================================================================
# DrawPixels — RGBA8 像素回读公共逻辑（drawing/DrawCanvas 与 StatsPlot.PlotCanvas 共用）
# ----------------------------------------------------------------------------
# 两处画布的 pixelAt / nonWhiteCount 实现逐行相同，差别只在缓冲区来源
# （BasicDraw 惰性快照 / PlotCanvas 自有内存）。这里只处理「给定地址」的读，
# 缓冲区生命周期仍归画布自己管。
# 像素契约：RGBA8 top-down，返回打包 0x00RRGGBB，越界 -1。
# ============================================================================

public class DrawPixels
{
    public static Int32 readPixel( Int64 px, Int32 w, Int32 h, Int32 x, Int32 y )
    {
        if px == 0 { ret -1 }
        if x < 0 || y < 0 { ret -1 }
        if x >= w || y >= h { ret -1 }
        Int32 idx = ( y * w + x ) * 4
        Int32 r = SystemConvertInt32( Memory.readUInt8( px, idx ) )
        Int32 g = SystemConvertInt32( Memory.readUInt8( px, idx + 1 ) )
        Int32 b = SystemConvertInt32( Memory.readUInt8( px, idx + 2 ) )
        ret DrawTypes.rgb( r, g, b )
    }

    public static Int32 nonWhiteCount( Int64 px, Int32 w, Int32 h, Int32 x0, Int32 y0, Int32 x1, Int32 y1 )
    {
        if px == 0 { ret 0 }
        Int32 xa = x0
        Int32 ya = y0
        Int32 xb = x1
        Int32 yb = y1
        if xa < 0 { xa = 0 }
        if ya < 0 { ya = 0 }
        if xb > w { xb = w }
        if yb > h { yb = h }
        if xa >= xb || ya >= yb { ret 0 }
        Int32 cnt = 0
        Int32 y = ya
        while y < yb
        {
            Int32 x = xa
            while x < xb
            {
                if DrawPixels.readPixel( px, w, h, x, y ) != DrawTypes.white()
                {
                    cnt = cnt + 1
                }
                x = x + 1
            }
            y = y + 1
        }
        ret cnt
    }
}
