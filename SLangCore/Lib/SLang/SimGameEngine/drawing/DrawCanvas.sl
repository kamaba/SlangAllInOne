# ============================================================================
# DrawCanvas — 统一画布（渲染层 · SimGameEngine 基础绘图 / doc/24）
# ----------------------------------------------------------------------------
# 一套图元 API，三种后端，画图层（ChartParts）与图表工厂不感知后端：
#   BACKEND_GDI  SLangRender.BasicDraw → Windows GDI 原生（create() 默认）
#   BACKEND_RHI  SLangRender.BasicDraw → RHI 管线三角化（createBackend 显式指定；
#                 GDI 不可用时 create() 自动回退）
#   BACKEND_SOFT DrawRaster 软光栅 → 纯内存 RGBA8（createSoftware；无头 / wasm /
#                 PNG 落盘；原 StatsPlot.PlotCanvas 的全部能力）
# 职责：
#   1. 颜色契约：DrawTypes 0x00RRGGBB；委托 BasicDraw 时补 alpha（DrawMath.toRgba）
#   2. 几何签名：cx/cy/r、x/y/w/h → BasicDraw bbox 端点
#   3. 文本：3×5 位图字体（DrawFont 栅格化 → setPixel 点亮，与后端无关）
#   4. 叠加锚点：记录最近一次图表的 PlotFrame（abline / legend 按此换算坐标）
# 回读：pixelAt / pixelPtr / nonWhiteCount —— 软光栅直接读缓冲；
#       BasicDraw 经 toRgba 惰性快照（绘制后置脏，读取时刷新）到同格式缓存。
# 输出：toTexture() 转发 BasicDraw.createTexture()（软光栅无纹理路径，返回 null）。
# ============================================================================

import Core;
import Std;
import Math;
import SLangRender;

public class DrawCanvas
{
    # 软光栅后端标识（BasicDraw.BACKEND_GDI / BACKEND_RHI 之外）
    public static Int32 BACKEND_SOFT = 2

    BasicDraw _bd = null
    Int32 _w = 0
    Int32 _h = 0
    # 像素缓冲：软光栅为唯一真身；BasicDraw 为惰性快照缓存（RGBA8 top-down）
    Int64 _px = 0
    bool _pxDirty = true
    # 最近一次图表工厂写入的绘图帧（供 abline / legend 叠加用）
    PlotFrame _frame = null

    _init_()
    {
        this._bd = null
        this._w = 0
        this._h = 0
        this._px = 0
        this._pxDirty = true
        this._frame = null
    }

    # ── 创建 / 尺寸 / 释放 ─────────────────────────────────

    # 默认 GDI 后端（Windows；像素行为与测试基准对齐）。GDI 不可用
    # （wasm / 非 Windows）时自动回退 RHI 后端：wasm 里 RHI 走 gles →
    # WebGL2（需渲染后端可用；无 GL 环境两者皆失败 → 画布 0×0，调用方
    # 按 width()==0 跳过上屏）。
    public static DrawCanvas create( Int32 w, Int32 h )
    {
        DrawCanvas c = DrawCanvas.createBackend( w, h, BasicDraw.BACKEND_GDI )
        if c != null && c.width() > 0
        {
            ret c
        }
        if c != null
        {
            c.free()
        }
        if SLang.Render.currentBackend() == "none"
        {
            if SLang.Render.initializeBackend( "gles" ) == false
            {
                SLang.Render.initialize()
            }
        }
        ret DrawCanvas.createBackend( w, h, BasicDraw.BACKEND_RHI )
    }

    # 显式后端创建：BasicDraw.BACKEND_GDI / BasicDraw.BACKEND_RHI
    public static DrawCanvas createBackend( Int32 w, Int32 h, Int32 backend )
    {
        DrawCanvas c = DrawCanvas()
        BasicDraw bd = BasicDraw.create( w, h, backend )
        if bd == null
        {
            ret c
        }
        c._bd = bd
        c._w = w
        c._h = h
        bd.clear( DrawCanvas.col( DrawTypes.white() ) )
        ret c
    }

    # 软光栅创建：纯内存 RGBA8，白底；不依赖窗口 / GL / GDI
    public static DrawCanvas createSoftware( Int32 w, Int32 h )
    {
        DrawCanvas c = DrawCanvas()
        DrawCanvas._initSoftware( c, w, h )
        ret c
    }

    # 软光栅初始化（供子类 StatsPlot.PlotCanvas 复用：子类实例 + 父类字段）
    static void _initSoftware( DrawCanvas c, Int32 w, Int32 h )
    {
        c._bd = null
        c._w = w
        c._h = h
        c._px = 0
        c._pxDirty = true
        c._frame = null
        Int32 total = w * h * 4
        if total <= 0
        {
            ret
        }
        c._px = Memory.alloc( total )
        DrawRaster.fill( c._px, w, h, DrawTypes.white() )
    }

    public Int32 width()
    {
        ret this._w
    }

    public Int32 height()
    {
        ret this._h
    }

    # 后端标识：BACKEND_SOFT / BasicDraw.BACKEND_GDI / BACKEND_RHI；未就绪 -1
    public Int32 backend()
    {
        if this._bd != null
        {
            ret this._bd.backend()
        }
        if this._px != 0
        {
            ret DrawCanvas.BACKEND_SOFT
        }
        ret -1
    }

    public bool isSoftware()
    {
        ret this._bd == null
    }

    # BasicDraw 句柄（需要 bezier/arrow/text 等扩展图元时直用；软光栅为 null）
    public BasicDraw basic()
    {
        ret this._bd
    }

    # 颜色契约：DrawTypes 0x00RRGGBB → BasicDraw 0xAARRGGBB（alpha 恒 255）
    static Int32 col( Int32 c )
    {
        ret DrawMath.toRgba( c )
    }

    public bool isReady()
    {
        if this._bd != null
        {
            ret this._bd.isReady()
        }
        ret this._px != 0
    }

    # ── 叠加锚点（图表工厂写入；abline / legend 读取）────────

    public void setFrame( PlotFrame f )
    {
        this._frame = f
    }

    public PlotFrame frame()
    {
        ret this._frame
    }

    # 兼容入口：按标量写入绘图帧（范围退化时按 AxisRange 规则保护）
    public void setPlotFrame( Int32 left, Int32 top, Int32 w, Int32 h, Float32 xlo, Float32 xhi, Float32 ylo, Float32 yhi )
    {
        this._frame = PlotFrame.create( PlotLayout.create( left, top, w, h ), AxisRange.create( xlo, xhi ), AxisRange.create( ylo, yhi ) )
    }

    public Int32 plotLeft()
    {
        if this._frame == null { ret 0 }
        ret this._frame.area.left
    }

    public Int32 plotTop()
    {
        if this._frame == null { ret 0 }
        ret this._frame.area.top
    }

    public Int32 plotWidth()
    {
        if this._frame == null { ret 0 }
        ret this._frame.area.w
    }

    public Int32 plotHeight()
    {
        if this._frame == null { ret 0 }
        ret this._frame.area.h
    }

    public Float32 xlo()
    {
        if this._frame == null { ret 0.0f }
        ret this._frame.x.lo
    }

    public Float32 xhi()
    {
        if this._frame == null { ret 1.0f }
        ret this._frame.x.hi
    }

    public Float32 ylo()
    {
        if this._frame == null { ret 0.0f }
        ret this._frame.y.lo
    }

    public Float32 yhi()
    {
        if this._frame == null { ret 1.0f }
        ret this._frame.y.hi
    }

    # ── 像素缓冲 / 释放 / 输出 ──────────────────────────────

    # BasicDraw 路径：首次读取时分配快照，脏则刷新；软光栅路径：无需处理
    void _ensurePixels()
    {
        if this._bd == null
        {
            ret
        }
        if this._px == 0
        {
            this._px = Memory.alloc( this._w * this._h * 4 )
            if this._px == 0
            {
                ret
            }
        }
        if this._pxDirty
        {
            this._bd.toRgba( this._px )
            this._pxDirty = false
        }
    }

    public void free()
    {
        if this._bd != null
        {
            this._bd.dispose()
            this._bd = null
        }
        if this._px != 0
        {
            Memory.free( this._px )
            this._px = 0
        }
        this._pxDirty = true
        this._frame = null
    }

    # 转 SLangRender 纹理（转发 BasicDraw.createTexture；调用方持有返回纹理）
    public SLang.RenderTexture toTexture()
    {
        if this._bd == null
        {
            ret null
        }
        ret this._bd.createTexture()
    }

    # RGBA8 top-down 像素块地址（上屏通道：喂 QLabel.setPixmapRgba）
    public Int64 pixelPtr()
    {
        this._ensurePixels()
        ret this._px
    }

    public Int32 pixelAt( Int32 x, Int32 y )
    {
        this._ensurePixels()
        if this._px == 0
        {
            ret -1
        }
        ret DrawPixels.readPixel( this._px, this._w, this._h, x, y )
    }

    public bool pixelIs( Int32 x, Int32 y, Int32 c )
    {
        ret this.pixelAt( x, y ) == c
    }

    # 区域非白像素计数（测试断言主通道）
    public Int32 nonWhiteCount( Int32 x0, Int32 y0, Int32 x1, Int32 y1 )
    {
        this._ensurePixels()
        if this._px == 0 { ret 0 }
        ret DrawPixels.nonWhiteCount( this._px, this._w, this._h, x0, y0, x1, y1 )
    }

    # ── 像素写入 / 清屏 ────────────────────────────────────
    public void setPixel( Int32 x, Int32 y, Int32 c )
    {
        if this._bd != null
        {
            this._bd.point( x, y, DrawCanvas.col( c ) )
            this._pxDirty = true
            ret
        }
        DrawRaster.put( this._px, this._w, this._h, x, y, c )
    }

    # 整幅覆盖（BasicDraw.clear 语义：RHI 路径会丢弃已绘制图元）
    public void fill( Int32 c )
    {
        if this._bd != null
        {
            this._bd.clear( DrawCanvas.col( c ) )
            this._pxDirty = true
            ret
        }
        DrawRaster.fill( this._px, this._w, this._h, c )
    }

    # ── 线 ─────────────────────────────────────────────────
    # 直线（两端包含；GDI LineTo 不落终点像素，故 BasicDraw 路径补一点与软光栅对齐）
    public void line( Int32 x0, Int32 y0, Int32 x1, Int32 y1, Int32 c )
    {
        if this._bd != null
        {
            Int32 rgba = DrawCanvas.col( c )
            this._bd.line( x0, y0, x1, y1, rgba )
            this._bd.point( x1, y1, rgba )
            this._pxDirty = true
            ret
        }
        DrawRaster.line( this._px, this._w, this._h, x0, y0, x1, y1, c )
    }

    # 带线型的线：style 取 DrawTypes.LTY_*；width 1..8
    # 软光栅：线型按步进跳写；线宽用横 / 纵各偏移一份的平行线加粗
    public void lineEx( Int32 x0, Int32 y0, Int32 x1, Int32 y1, Int32 c, Int32 style, Int32 width )
    {
        Int32 w = width
        if w < 1 { w = 1 }
        if w > 8 { w = 8 }
        if this._bd != null
        {
            Int32 pen = BasicDraw.PEN_SOLID
            if style == DrawTypes.LTY_DASHED { pen = BasicDraw.PEN_DASH }
            if style == DrawTypes.LTY_DOTTED { pen = BasicDraw.PEN_DOT }
            if style == DrawTypes.LTY_DASHDOT { pen = BasicDraw.PEN_DASHDOT }
            this._bd.lineEx( x0, y0, x1, y1, w, pen, DrawCanvas.col( c ) )
            this._pxDirty = true
            ret
        }
        Int32 d = 0
        while d < w
        {
            DrawRaster.linePattern( this._px, this._w, this._h, x0 + d, y0, x1 + d, y1, c, style )
            if d > 0
            {
                DrawRaster.linePattern( this._px, this._w, this._h, x0, y0 + d, x1, y1 + d, c, style )
            }
            d = d + 1
        }
    }

    # 虚线便捷入口（dash/gap 参数保留兼容旧签名；实际走 LTY_DASHED）
    public void dashedLine( Int32 x0, Int32 y0, Int32 x1, Int32 y1, Int32 c, Int32 dash, Int32 gap )
    {
        this.lineEx( x0, y0, x1, y1, c, DrawTypes.LTY_DASHED, 1 )
    }

    # 多段线（坐标 Float32，内部取整；不闭合）
    public void polyline( List<Float32> xs, List<Float32> ys, Int32 c )
    {
        Int32 n = xs.length
        if n < 2 { ret }
        if this._bd != null
        {
            this._bd.polyline( xs, ys, DrawCanvas.col( c ) )
            this._pxDirty = true
            ret
        }
        Int32 i = 0
        while i < n - 1
        {
            DrawRaster.line( this._px, this._w, this._h, xs._getItem_( i ) as Int32, ys._getItem_( i ) as Int32, xs._getItem_( i + 1 ) as Int32, ys._getItem_( i + 1 ) as Int32, c )
            i = i + 1
        }
    }

    # ── 矩形（x/y/w/h → bbox 端点适配）────────────────────
    public void rect( Int32 x, Int32 y, Int32 w, Int32 h, Int32 c )
    {
        if w <= 0 || h <= 0 { ret }
        if this._bd != null
        {
            this._bd.rect( x, y, x + w - 1, y + h - 1, DrawCanvas.col( c ) )
            this._pxDirty = true
            ret
        }
        DrawRaster.rect( this._px, this._w, this._h, x, y, w, h, c )
    }

    public void fillRect( Int32 x, Int32 y, Int32 w, Int32 h, Int32 c )
    {
        if w <= 0 || h <= 0 { ret }
        if this._bd != null
        {
            this._bd.fillRect( x, y, x + w - 1, y + h - 1, DrawCanvas.col( c ) )
            this._pxDirty = true
            ret
        }
        DrawRaster.fillRect( this._px, this._w, this._h, x, y, w, h, c )
    }

    # ── 圆 / 椭圆（cx/cy/r → bbox 端点适配）───────────────
    public void circle( Int32 cx, Int32 cy, Int32 r, Int32 c )
    {
        if r <= 0 { ret }
        if this._bd != null
        {
            this._bd.circle( cx, cy, r, DrawCanvas.col( c ) )
            this._pxDirty = true
            ret
        }
        DrawRaster.circle( this._px, this._w, this._h, cx, cy, r, c )
    }

    public void fillCircle( Int32 cx, Int32 cy, Int32 r, Int32 c )
    {
        if r <= 0 { ret }
        if this._bd != null
        {
            this._bd.fillCircle( cx, cy, r, DrawCanvas.col( c ) )
            this._pxDirty = true
            ret
        }
        DrawRaster.fillCircle( this._px, this._w, this._h, cx, cy, r, c )
    }

    public void ellipse( Int32 cx, Int32 cy, Int32 rx, Int32 ry, Int32 c )
    {
        if rx <= 0 || ry <= 0 { ret }
        if this._bd != null
        {
            this._bd.ellipse( cx - rx, cy - ry, cx + rx, cy + ry, DrawCanvas.col( c ) )
            this._pxDirty = true
            ret
        }
        DrawRaster.ellipse( this._px, this._w, this._h, cx, cy, rx, ry, c )
    }

    public void fillEllipse( Int32 cx, Int32 cy, Int32 rx, Int32 ry, Int32 c )
    {
        if rx <= 0 || ry <= 0 { ret }
        if this._bd != null
        {
            this._bd.fillEllipse( cx - rx, cy - ry, cx + rx, cy + ry, DrawCanvas.col( c ) )
            this._pxDirty = true
            ret
        }
        DrawRaster.fillEllipse( this._px, this._w, this._h, cx, cy, rx, ry, c )
    }

    # 圆弧（起止角为弧度；a1<a0 时归一为 a1→a0 递增扫描，覆盖同一角域）
    public void arc( Int32 cx, Int32 cy, Int32 r, Float32 a0, Float32 a1, Int32 c )
    {
        if r <= 0 { ret }
        Float32 s = a0
        Float32 e = a1
        if e < s
        {
            s = a1
            e = a0
        }
        if this._bd != null
        {
            Float32 rf = SystemConvertFloat32( r )
            Float32 cxf = SystemConvertFloat32( cx )
            Float32 cyf = SystemConvertFloat32( cy )
            List<Float32> coords = List<Float32>()
            coords.add( cxf - rf )
            coords.add( cyf - rf )
            coords.add( cxf + rf )
            coords.add( cyf + rf )
            coords.add( cxf + rf * DrawTypes.cos( s ) )
            coords.add( cyf + rf * DrawTypes.sin( s ) )
            coords.add( cxf + rf * DrawTypes.cos( e ) )
            coords.add( cyf + rf * DrawTypes.sin( e ) )
            this._bd.arc( coords, DrawCanvas.col( c ) )
            this._pxDirty = true
            ret
        }
        DrawRaster.arc( this._px, this._w, this._h, cx, cy, r, s, e, c )
    }

    # 饼图扇形（起止角为弧度，自圆心扇形闭合；顶点采样后走 fillPolygon）
    public void pieSlice( Int32 cx, Int32 cy, Int32 r, Float32 a0, Float32 a1, Int32 c )
    {
        if r <= 0 { ret }
        Float32 step = 2.0f / SystemConvertFloat32( r )
        if step > 0.10f { step = 0.10f }
        List<Float32> xs = List<Float32>()
        List<Float32> ys = List<Float32>()
        DrawMath.pieVertices( cx, cy, r, a0, a1, step, xs, ys )
        this.fillPolygon( xs, ys, c )
    }

    # ── 多边形 ─────────────────────────────────────────────
    # 多边形描边（顶点 Float32，内部取整；自动闭合）
    public void polygon( List<Float32> xs, List<Float32> ys, Int32 c )
    {
        if this._bd != null
        {
            this._bd.polygon( xs, ys, DrawCanvas.col( c ) )
            this._pxDirty = true
            ret
        }
        DrawRaster.polygon( this._px, this._w, this._h, xs, ys, c )
    }

    # 填充（BasicDraw.fillPolygon：GDI 原生填充 / RHI 自首顶点扇形三角化；软光栅扫描线）
    public void fillPolygon( List<Float32> xs, List<Float32> ys, Int32 c )
    {
        if this._bd != null
        {
            this._bd.fillPolygon( xs, ys, DrawCanvas.col( c ) )
            this._pxDirty = true
            ret
        }
        DrawRaster.fillPolygon( this._px, this._w, this._h, xs, ys, c )
    }

    # ── 文本（3x5 位图字体栅格化走公共 DrawFont；画布只点亮像素）──
    public void text( Int32 x, Int32 y, string s, Int32 c )
    {
        if !this.isReady() { ret }
        List<Int32> xs = List<Int32>()
        List<Int32> ys = List<Int32>()
        DrawFont.rasterize( s, x, y, xs, ys )
        Int32 i = 0
        while i < xs.length
        {
            this.setPixel( xs._getItem_( i ), ys._getItem_( i ), c )
            i = i + 1
        }
    }
}
