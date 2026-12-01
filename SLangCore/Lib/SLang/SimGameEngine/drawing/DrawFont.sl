# ============================================================================
# DrawFont — 3×5 位图字体（drawing/DrawCanvas 与 StatsPlot.PlotCanvas 共用）
# ----------------------------------------------------------------------------
# 原两个画布各自维护一份完全相同的 48 字形表与文本循环，现统一在此：
#   rasterize(s, x, y, xs, ys) 把字符串展开为像素坐标对，画布只负责点亮像素。
# 这样画布后端（BasicDraw / 软光栅）与文字栅格化彻底解耦。
# 字形顺序与 _chars 一一对应；小写自动转大写，未知字符留作空格推进。
# ============================================================================

public class DrawFont
{
    static List<string> _glyphs = null
    static string _chars = " ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-.%:+/,()=#"

    static void _ensure()
    {
        if DrawFont._glyphs != null { ret }
        List<string> f = List<string>()
        f.add( "000000000000000" )   # ' '
        f.add( "111101111101101" )   # A
        f.add( "110101110101110" )   # B
        f.add( "111100100100111" )   # C
        f.add( "110101101101110" )   # D
        f.add( "111100110100111" )   # E
        f.add( "111100110100100" )   # F
        f.add( "111100101101111" )   # G
        f.add( "101101111101101" )   # H
        f.add( "111010010010111" )   # I
        f.add( "111001001001111" )   # J
        f.add( "101101110101101" )   # K
        f.add( "100100100100111" )   # L
        f.add( "101111111101101" )   # M
        f.add( "110101101101101" )   # N
        f.add( "111101101101111" )   # O
        f.add( "111101111100100" )   # P
        f.add( "111101101111001" )   # Q
        f.add( "111101111110101" )   # R
        f.add( "111100111001111" )   # S
        f.add( "111010010010010" )   # T
        f.add( "101101101101111" )   # U
        f.add( "101101101101010" )   # V
        f.add( "101101111111101" )   # W
        f.add( "101101010101101" )   # X
        f.add( "101101010010010" )   # Y
        f.add( "111001010100111" )   # Z
        f.add( "111101101101111" )   # 0
        f.add( "010110010010111" )   # 1
        f.add( "111001111100111" )   # 2
        f.add( "111001111001111" )   # 3
        f.add( "101101111001001" )   # 4
        f.add( "111100111001111" )   # 5
        f.add( "111100111101111" )   # 6
        f.add( "111001010010010" )   # 7
        f.add( "111101111101111" )   # 8
        f.add( "111101111001111" )   # 9
        f.add( "000000111000000" )   # -
        f.add( "000000000000010" )   # .
        f.add( "110001010100011" )   # %
        f.add( "000010000010000" )   # :
        f.add( "000010111010000" )   # +
        f.add( "001001010100100" )   # /
        f.add( "000000000010100" )   # ,
        f.add( "011100100100011" )   # (
        f.add( "110001001001110" )   # )
        f.add( "000111000111000" )   # =
        f.add( "010111010111010" )   # #
        DrawFont._glyphs = f
    }

    public static Int32 glyphIndex( Int32 code )
    {
        DrawFont._ensure()
        Int32 n = DrawFont._chars.length
        Int32 i = 0
        while i < n
        {
            if SystemStringCharCodeAt( DrawFont._chars, i ) == code { ret i }
            i = i + 1
        }
        ret -1
    }

    # 把字符串展开为像素坐标（追加写入 xs/ys，调用方按对取用）
    public static void rasterize( string s, Int32 x, Int32 y, List<Int32> xs, List<Int32> ys )
    {
        DrawFont._ensure()
        Int32 n = 0
        if s != null { n = s.length }
        Int32 cx = x
        Int32 i = 0
        while i < n
        {
            Int32 code = SystemStringCharCodeAt( s, i )
            if code >= 97 && code <= 122 { code = code - 32 }
            Int32 gi = DrawFont.glyphIndex( code )
            if gi >= 0
            {
                string g = DrawFont._glyphs._getItem_( gi )
                Int32 row = 0
                while row < DrawTypes.GLYPH_H
                {
                    string ln = g.slice( row * DrawTypes.GLYPH_W, row * DrawTypes.GLYPH_W + DrawTypes.GLYPH_W )
                    Int32 k = 0
                    while k < DrawTypes.GLYPH_W
                    {
                        if SystemStringCharCodeAt( ln, k ) == 49
                        {
                            xs.add( cx + k )
                            ys.add( y + row )
                        }
                        k = k + 1
                    }
                    row = row + 1
                }
            }
            cx = cx + DrawTypes.GLYPH_ADVANCE
            i = i + 1
        }
    }
}
