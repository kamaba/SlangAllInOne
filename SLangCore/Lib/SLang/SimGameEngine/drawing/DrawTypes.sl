# ============================================================================
# DrawTypes — 绘图常量层（SimGameEngine 基础绘图 / doc/24）
# ----------------------------------------------------------------------------
# 纯常量：线型 / 点符号 / 图例位置 / 调色板 / 字体缩放。
# 颜色为打包 Int32（0x00RRGGBB，低 24 位 RGB），与 DrawCanvas 像素契约一致。
# 命名对齐：R 基元图形（lty/pch/col/cex）语义 + SLang camelCase 风格。
# 零 C 依赖、零跨模块调用。
# ============================================================================

public class DrawTypes
{
    # ── 线型（R lty）──
    public static Int32 LTY_SOLID = 0
    public static Int32 LTY_DASHED = 1
    public static Int32 LTY_DOTTED = 2
    public static Int32 LTY_DASHDOT = 3

    # ── 网格方向（matplotlib grid(axis=)；which=major 本引擎未实现次刻度）──
    # GRID_AXIS_X：竖线（x 刻度位置）；GRID_AXIS_Y：横线（y 刻度位置）
    public static Int32 GRID_AXIS_BOTH = 0
    public static Int32 GRID_AXIS_X = 1
    public static Int32 GRID_AXIS_Y = 2

    # ── 点符号（R pch，遗留兼容；映射到下方 MK_*）──
    public static Int32 PCH_NONE = 0
    public static Int32 PCH_CIRCLE = 1
    public static Int32 PCH_SQUARE = 2
    public static Int32 PCH_PIXEL = 3

    # ── matplotlib 绘图标记（marker；runoob matplotlib-marker）──
    # 实心：MK_PIXEL / MK_POINT / MK_CIRCLE / 三角 ×4 / MK_OCTAGON / MK_SQUARE /
    #       MK_PENTAGON / MK_STAR / MK_HEX1 / MK_HEX2 / MK_DIAMOND / MK_THIN_DIAMOND /
    #       MK_PLUS_FILLED / MK_X_FILLED
    # 空心 / 线：MK_PLUS / MK_X / MK_VLINE / MK_HLINE / MK_TRIDOWN / MK_TRIUP /
    #       MK_TRILEFT / MK_TRIRIGHT
    public static Int32 MK_NONE = 100
    public static Int32 MK_PIXEL = 101         # ',' 单像素
    public static Int32 MK_POINT = 102         # '.' 小点
    public static Int32 MK_CIRCLE = 103        # 'o' 实心圆
    public static Int32 MK_TRI_DOWN = 104      # 'v' 下三角
    public static Int32 MK_TRI_UP = 105        # '^' 上三角
    public static Int32 MK_TRI_LEFT = 106      # '<' 左三角
    public static Int32 MK_TRI_RIGHT = 107     # '>' 右三角
    public static Int32 MK_OCTAGON = 108       # '8' 八边形
    public static Int32 MK_SQUARE = 109       # 's' 方块
    public static Int32 MK_PENTAGON = 110      # 'p' 五边形
    public static Int32 MK_STAR = 111          # '*' 五角星
    public static Int32 MK_HEX1 = 112          # 'h' 六边形（尖顶）
    public static Int32 MK_HEX2 = 113          # 'H' 六边形（平顶）
    public static Int32 MK_DIAMOND = 114      # 'D' 菱形
    public static Int32 MK_THIN_DIAMOND = 115 # 'd' 瘦菱形
    public static Int32 MK_PLUS_FILLED = 116    # 'P' 实心加号
    public static Int32 MK_X_FILLED = 117     # 'X' 实心叉
    public static Int32 MK_PLUS = 118         # '+' 加号
    public static Int32 MK_X = 119             # 'x' 叉
    public static Int32 MK_VLINE = 120         # '|' 竖线
    public static Int32 MK_HLINE = 121         # '_' 横线
    public static Int32 MK_TRIDOWN = 122       # '1' 下三叉
    public static Int32 MK_TRIUP = 123         # '2' 上三叉
    public static Int32 MK_TRILEFT = 124      # '3' 左三叉
    public static Int32 MK_TRIRIGHT = 125      # '4' 右三叉

    # ── 图例位置（R legend 的简化四角 + 右下）──
    public static Int32 LEGEND_TOPRIGHT = 0
    public static Int32 LEGEND_TOPLEFT = 1
    public static Int32 LEGEND_BOTTOMRIGHT = 2
    public static Int32 LEGEND_BOTTOMLEFT = 3

    # ── 绘图类型（R plot(type=...)）──
    public static Int32 PLOT_POINTS = 0
    public static Int32 PLOT_LINES = 1
    public static Int32 PLOT_BOTH = 2
    public static Int32 PLOT_STEPS = 3

    # ── 直方图类型（matplotlib hist(histtype=)；stepfilled 用填充柱近似）──
    public static Int32 HIST_BAR = 0
    public static Int32 HIST_BARSTACKED = 1
    public static Int32 HIST_STEP = 2
    public static Int32 HIST_STEPFILLED = 3

    # ── 直方图对齐（matplotlib hist(align=)：柱中心相对类目槽左/中/右）──
    public static Int32 HIST_ALIGN_LEFT = 0
    public static Int32 HIST_ALIGN_MID = 1
    public static Int32 HIST_ALIGN_RIGHT = 2

    # ── 直方图方向（matplotlib hist(orientation=)）──
    public static Int32 HIST_VERTICAL = 0
    public static Int32 HIST_HORIZONTAL = 1

    # ── 默认字体（3x5 位图字符宽高）──
    public static Int32 GLYPH_W = 3
    public static Int32 GLYPH_H = 5
    public static Int32 GLYPH_ADVANCE = 4

    # ── 绘图自带三角/对数（不依赖跨模块 Mathf 绑定；角度单位弧度）──
    public static Float32 PI = 3.14159265f

    public static Float32 sin( Float32 x )
    {
        Float32 v = x
        Float32 twoPi = 6.28318531f
        Float32 pi = DrawTypes.PI
        Int32 guard = 0
        while guard < 64
        {
            if v <= pi { if v >= ( 0.0f - pi ) { break } }
            if v > pi { v = v - twoPi }
            else { v = v + twoPi }
            guard = guard + 1
        }
        Float32 v2 = v * v
        Float32 r = v - ( v * v2 / 6.0f )
        r = r + ( v * v2 * v2 / 120.0f )
        r = r - ( v * v2 * v2 * v2 / 5040.0f )
        r = r + ( v * v2 * v2 * v2 * v2 / 362880.0f )
        r = r - ( v * v2 * v2 * v2 * v2 * v2 / 39916800.0f )
        ret r
    }

    public static Float32 cos( Float32 x )
    {
        ret DrawTypes.sin( x + DrawTypes.PI * 0.5f )
    }

    public static Int32 log2Floor( Int32 n )
    {
        Int32 v = n
        Int32 r = 0
        while v > 1
        {
            v = v / 2
            r = r + 1
        }
        ret r
    }

    # ── 颜色构造 ──
    public static Int32 rgb( Int32 r, Int32 g, Int32 b )
    {
        Int32 rr = r
        Int32 gg = g
        Int32 bb = b
        if rr < 0 { rr = 0 }
        if rr > 255 { rr = 255 }
        if gg < 0 { gg = 0 }
        if gg > 255 { gg = 255 }
        if bb < 0 { bb = 0 }
        if bb > 255 { bb = 255 }
        ret ( rr << 16 ) | ( gg << 8 ) | bb
    }

    public static Int32 redOf( Int32 c )
    {
        ret ( c >> 16 ) & 255
    }

    public static Int32 greenOf( Int32 c )
    {
        ret ( c >> 8 ) & 255
    }

    public static Int32 blueOf( Int32 c )
    {
        ret c & 255
    }

    # alpha 混合：fg 按 alpha(0..1) 叠到 bg 上，返回打包 RGB（软光栅无 alpha 通道，
    # 散点透明度按与背景色混合近似）。
    public static Int32 blendOver( Int32 fg, Float32 alpha, Int32 bg )
    {
        Float32 a = alpha
        if a < 0.0f { a = 0.0f }
        if a > 1.0f { a = 1.0f }
        Int32 r = ( SystemConvertFloat32( DrawTypes.redOf( fg ) ) * a + SystemConvertFloat32( DrawTypes.redOf( bg ) ) * ( 1.0f - a ) ) as Int32
        Int32 g = ( SystemConvertFloat32( DrawTypes.greenOf( fg ) ) * a + SystemConvertFloat32( DrawTypes.greenOf( bg ) ) * ( 1.0f - a ) ) as Int32
        Int32 b = ( SystemConvertFloat32( DrawTypes.blueOf( fg ) ) * a + SystemConvertFloat32( DrawTypes.blueOf( bg ) ) * ( 1.0f - a ) ) as Int32
        ret DrawTypes.rgb( r, g, b )
    }

    # ── 常用色 ──
    public static Int32 black()
    {
        ret DrawTypes.rgb( 0, 0, 0 )
    }

    public static Int32 white()
    {
        ret DrawTypes.rgb( 255, 255, 255 )
    }

    public static Int32 red()
    {
        ret DrawTypes.rgb( 255, 0, 0 )
    }

    public static Int32 green()
    {
        ret DrawTypes.rgb( 0, 160, 0 )
    }

    public static Int32 blue()
    {
        ret DrawTypes.rgb( 0, 0, 255 )
    }

    public static Int32 gray()
    {
        ret DrawTypes.rgb( 128, 128, 128 )
    }

    public static Int32 lightGray()
    {
        ret DrawTypes.rgb( 220, 220, 220 )
    }

    # ── R 默认调色板 palette()：black/red/green3/blue/cyan/magenta/yellow/gray ──
    public static Int32 palette( Int32 i )
    {
        Int32 k = i % 8
        if k < 0 { k = k + 8 }
        if k == 0 { ret DrawTypes.rgb( 0, 0, 0 ) }
        if k == 1 { ret DrawTypes.rgb( 255, 0, 0 ) }
        if k == 2 { ret DrawTypes.rgb( 0, 205, 0 ) }
        if k == 3 { ret DrawTypes.rgb( 0, 0, 255 ) }
        if k == 4 { ret DrawTypes.rgb( 0, 255, 255 ) }
        if k == 5 { ret DrawTypes.rgb( 255, 0, 255 ) }
        if k == 6 { ret DrawTypes.rgb( 255, 255, 0 ) }
        ret DrawTypes.rgb( 128, 128, 128 )
    }

    # 热力色带 RdBu（doc/27 P3；matplotlib 热力图惯例）：t∈[0,1]，
    # 0=蓝(59,76,192) → 0.5=白(247,247,247) → 1=红(180,4,38)。
    # 为什么添加：palette(i) 是 8 色分类色环，库内无连续数值→颜色
    # 映射（doc/27 D7）；插值直接复用既有 blendOver，不另写混色函数。
    public static Int32 heatColor( Float32 t )
    {
        if t < 0.0f { t = 0.0f }
        if t > 1.0f { t = 1.0f }
        Int32 lo = DrawTypes.rgb( 59, 76, 192 )
        Int32 mid = DrawTypes.rgb( 247, 247, 247 )
        Int32 hi = DrawTypes.rgb( 180, 4, 38 )
        if t <= 0.5f
        {
            ret DrawTypes.blendOver( mid, t / 0.5f, lo )
        }
        ret DrawTypes.blendOver( hi, ( t - 0.5f ) / 0.5f, mid )
    }
}
