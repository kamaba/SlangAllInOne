import SimGameEngine;
import SLangQT;
import Std;

# =========================================================================
# DrawingQtTest —— 绘图层 → RenderTexture/RGBA8 块 → QT QImage 区域 端到端测试
#
# 渲染规则（2026-12-02 定稿）：
#   1. drawing/ 各工厂产出 DrawCanvas / StatsPlot.PlotCanvas；
#   2. 画布既可经 toTexture() 导出 SLang.RenderTexture（GPU 纹理句柄），也可读
#      出 RGBA8 top-down 原生像素块（pixelPtr()，与 RenderTexture.createRgba
#      同一布局）；
#   3. QT 侧 QLabel.setPixmapRgba(ptr, w, h) 由原生层把该 RGBA8 块 wrap 成
#      QImage(Format_RGBA8888) -> QPixmap::fromImage 深拷贝 -> 填充标签区域；
#   4. 一个界面（单窗口 2x4 网格）把 8 张图全部显示出来。
#
# 双后端协议（仿 ImageQtTest / RenderTestQt）：
#   stub 后端：离屏断言照常跑（画布/尺寸/像素块/着墨/纹理导出路径），窗口部分
#     backendKind() != "qt" -> [SKIP]，不计 PASS/FAIL；
#   qt 后端：单窗口 2x4 网格，8 格各上载一次，pixOk 必须等于 8，60s 自动退出。
#
# 覆盖面板：
#   [0] DrawChart.plot      [1] DrawChart.scatter
#   [2] DrawChart.hist      [3] DrawChart.barplot
#   [4] StatsPlot.lineplot  [5] StatsPlot.scatter
#   [6] StatsPlot.histogram [7] StatsPlot.pie
# =========================================================================

public class DrawingQtTest
{
    # ── 测试行协议（[PASS]/[FAIL] 行 + 尾行汇总）─────────────────
    static Int32 s_pass = 0
    static Int32 s_fail = 0

    # 0-3: DrawChart 工厂（DrawCanvas）；4-7: StatsPlot 工厂（PlotCanvas extends DrawCanvas）
    static DrawCanvas _d0 = null
    static DrawCanvas _d1 = null
    static DrawCanvas _d2 = null
    static DrawCanvas _d3 = null
    static StatsPlot.PlotCanvas _s0 = null
    static StatsPlot.PlotCanvas _s1 = null
    static StatsPlot.PlotCanvas _s2 = null
    static StatsPlot.PlotCanvas _s3 = null

    # 每格上屏缓存：原生 RGBA8 块地址 + 尺寸（块归画布所有，画布 free 时释放）
    static Int64 _p0 = 0
    static Int64 _p1 = 0
    static Int64 _p2 = 0
    static Int64 _p3 = 0
    static Int64 _p4 = 0
    static Int64 _p5 = 0
    static Int64 _p6 = 0
    static Int64 _p7 = 0
    static Int32 _w0 = 0
    static Int32 _w1 = 0
    static Int32 _w2 = 0
    static Int32 _w3 = 0
    static Int32 _w4 = 0
    static Int32 _w5 = 0
    static Int32 _w6 = 0
    static Int32 _w7 = 0
    static Int32 _h0 = 0
    static Int32 _h1 = 0
    static Int32 _h2 = 0
    static Int32 _h3 = 0
    static Int32 _h4 = 0
    static Int32 _h5 = 0
    static Int32 _h6 = 0
    static Int32 _h7 = 0

    static Int32 _texAvail = 0        # toTexture() 返回非空张数（软光栅后端可能为 null，仅报告）
    public static Int32 _pixOk = 0   # setPixmapRgba 成功格数

    # ── QT 窗口控件（固定 8 格，规避带点跨模块类型进泛型容器）─────
    static SLang.QApplication _app = null
    static SLang.QLabel _cap0 = null
    static SLang.QLabel _cap1 = null
    static SLang.QLabel _cap2 = null
    static SLang.QLabel _cap3 = null
    static SLang.QLabel _cap4 = null
    static SLang.QLabel _cap5 = null
    static SLang.QLabel _cap6 = null
    static SLang.QLabel _cap7 = null
    static SLang.QLabel _cell0 = null
    static SLang.QLabel _cell1 = null
    static SLang.QLabel _cell2 = null
    static SLang.QLabel _cell3 = null
    static SLang.QLabel _cell4 = null
    static SLang.QLabel _cell5 = null
    static SLang.QLabel _cell6 = null
    static SLang.QLabel _cell7 = null

    static void check( string name, bool ok )
    {
        if ok
        {
            Console.println( "[PASS] " + name )
            s_pass = s_pass + 1
        }
        else
        {
            Console.println( "[FAIL] " + name )
            s_fail = s_fail + 1
        }
    }

    # ── 测试数据 ─────────────────────────────────────────────

    static List<Float32> seqX()
    {
        List<Float32> x = List<Float32>()
        Int32 i = 0
        while i < 8
        {
            x.add( SystemConvertFloat32( i ) )
            i = i + 1
        }
        ret x
    }

    static List<Float32> seqY()
    {
        List<Float32> y = List<Float32>()
        y.add( 2.0f )
        y.add( 5.0f )
        y.add( 3.0f )
        y.add( 8.0f )
        y.add( 6.0f )
        y.add( 9.0f )
        y.add( 4.0f )
        y.add( 7.0f )
        ret y
    }

    static List<Float32> values()
    {
        List<Float32> v = List<Float32>()
        v.add( 3.0f )
        v.add( 7.0f )
        v.add( 5.0f )
        v.add( 9.0f )
        v.add( 4.0f )
        ret v
    }

    static List<string> labels()
    {
        List<string> l = List<string>()
        l.add( "A" )
        l.add( "B" )
        l.add( "C" )
        l.add( "D" )
        l.add( "E" )
        ret l
    }

    static List<string> captions()
    {
        List<string> c = List<string>()
        c.add( "[0] DrawChart plot" )
        c.add( "[1] DrawChart scatter" )
        c.add( "[2] DrawChart hist" )
        c.add( "[3] DrawChart barplot" )
        c.add( "[4] StatsPlot lineplot" )
        c.add( "[5] StatsPlot scatter" )
        c.add( "[6] StatsPlot histogram" )
        c.add( "[7] StatsPlot pie" )
        ret c
    }

    # ── 槽位存取（if 链直存固定字段）──────────────────────────

    static void setSlot( Int32 idx, Int64 ptr, Int32 w, Int32 h )
    {
        if idx == 0 { _p0 = ptr; _w0 = w; _h0 = h }
        if idx == 1 { _p1 = ptr; _w1 = w; _h1 = h }
        if idx == 2 { _p2 = ptr; _w2 = w; _h2 = h }
        if idx == 3 { _p3 = ptr; _w3 = w; _h3 = h }
        if idx == 4 { _p4 = ptr; _w4 = w; _h4 = h }
        if idx == 5 { _p5 = ptr; _w5 = w; _h5 = h }
        if idx == 6 { _p6 = ptr; _w6 = w; _h6 = h }
        if idx == 7 { _p7 = ptr; _w7 = w; _h7 = h }
    }

    static Int64 slotPtr( Int32 idx )
    {
        if idx == 0 { ret _p0 }
        if idx == 1 { ret _p1 }
        if idx == 2 { ret _p2 }
        if idx == 3 { ret _p3 }
        if idx == 4 { ret _p4 }
        if idx == 5 { ret _p5 }
        if idx == 6 { ret _p6 }
        ret _p7
    }

    static Int32 slotW( Int32 idx )
    {
        if idx == 0 { ret _w0 }
        if idx == 1 { ret _w1 }
        if idx == 2 { ret _w2 }
        if idx == 3 { ret _w3 }
        if idx == 4 { ret _w4 }
        if idx == 5 { ret _w5 }
        if idx == 6 { ret _w6 }
        ret _w7
    }

    static Int32 slotH( Int32 idx )
    {
        if idx == 0 { ret _h0 }
        if idx == 1 { ret _h1 }
        if idx == 2 { ret _h2 }
        if idx == 3 { ret _h3 }
        if idx == 4 { ret _h4 }
        if idx == 5 { ret _h5 }
        if idx == 6 { ret _h6 }
        ret _h7
    }

    # ── 离屏断言：画布非空 / 尺寸 / RGBA 块 / 着墨 / RenderTexture 导出路径 ──
    static void verify( Int32 idx, DrawCanvas c, string caption )
    {
        if c == null
        {
            DrawingQtTest.check( caption + " non-null", false )
            DrawingQtTest.setSlot( idx, 0, 0, 0 )
            ret
        }
        Int32 w = c.width()
        Int32 h = c.height()
        DrawingQtTest.check( caption + " size " + w.toString() + "x" + h.toString(), w > 0 && h > 0 )

        Int64 ptr = c.pixelPtr()
        DrawingQtTest.check( caption + " rgba block", ptr != 0 )

        Int32 ink = c.nonWhiteCount( 0, 0, w, h )
        DrawingQtTest.check( caption + " painted ink=" + ink.toString(), ink > 0 )

        # RenderTexture 导出路径（软光栅后端无纹理句柄时返回 null，仅报告不判失败）
        var tex = c.toTexture()
        if tex != null
        {
            _texAvail = _texAvail + 1
        }

        DrawingQtTest.setSlot( idx, ptr, w, h )
    }

    # ── 构造 8 张图并跑离屏断言 ─────────────────────────────────

    static void buildCharts()
    {
        List<Float32> xs = DrawingQtTest.seqX()
        List<Float32> ys = DrawingQtTest.seqY()
        List<Float32> vals = DrawingQtTest.values()
        List<string> labs = DrawingQtTest.labels()
        List<string> caps = DrawingQtTest.captions()

        PlotParams p = DrawChart.par()
        p.setSize( 300, 200 )
        p.setGrid( true, 4 )

        _d0 = DrawChart.plot( xs, ys, p )
        _d1 = DrawChart.scatter( xs, ys, p )
        _d2 = DrawChart.hist( ys, 4, p )
        _d3 = DrawChart.barplot( vals, labs, p )
        _s0 = StatsPlot.Plot.lineplot( ys, "R line" )
        _s1 = StatsPlot.Plot.scatter( xs, ys, "R scatter" )
        _s2 = StatsPlot.Plot.histogram( ys, 4, "R hist" )
        _s3 = StatsPlot.Plot.pie( vals, labs, "R pie" )

        DrawingQtTest.verify( 0, _d0, caps._getItem_( 0 ) )
        DrawingQtTest.verify( 1, _d1, caps._getItem_( 1 ) )
        DrawingQtTest.verify( 2, _d2, caps._getItem_( 2 ) )
        DrawingQtTest.verify( 3, _d3, caps._getItem_( 3 ) )
        DrawingQtTest.verify( 4, _s0, caps._getItem_( 4 ) )
        DrawingQtTest.verify( 5, _s1, caps._getItem_( 5 ) )
        DrawingQtTest.verify( 6, _s2, caps._getItem_( 6 ) )
        DrawingQtTest.verify( 7, _s3, caps._getItem_( 7 ) )

        Console.println( "[info] RenderTexture available on " + _texAvail.toString() + "/8 charts (software backend may return null)" )
    }

    static void freeAll()
    {
        if _d0 != null { _d0.free(); _d0 = null }
        if _d1 != null { _d1.free(); _d1 = null }
        if _d2 != null { _d2.free(); _d2 = null }
        if _d3 != null { _d3.free(); _d3 = null }
        if _s0 != null { _s0.free(); _s0 = null }
        if _s1 != null { _s1.free(); _s1 = null }
        if _s2 != null { _s2.free(); _s2 = null }
        if _s3 != null { _s3.free(); _s3 = null }
    }

    # ── QT 单窗口网格：8 张图同一界面全部上屏 ───────────────────

    static SLang.QLabel makeLabel( Int64 parent, string text, Int32 x, Int32 y, Int32 w, Int32 hh )
    {
        SLang.QLabel l = SLang.QT.newLabel( parent, text )
        l.setGeometry( x, y, w, hh )
        ret l
    }

    static void blit( Int32 idx, SLang.QLabel cell )
    {
        Int64 ptr = DrawingQtTest.slotPtr( idx )
        if ptr == 0
        {
            Console.println( "[qt] slot " + idx.toString() + ": missing rgba block" )
            ret
        }
        bool ok = cell.setPixmapRgba( ptr, DrawingQtTest.slotW( idx ), DrawingQtTest.slotH( idx ) )
        if ok
        {
            _pixOk = _pixOk + 1
        }
    }

    public static void onQuit()
    {
        if _app != null
        {
            _app.quit()
        }
    }

    # 返回协议：2 = PASS / 1 = SKIP（stub）/ 0 = FAIL
    static Int32 runQtWindow()
    {
        string kind = SLang.QT.backendKind()
        Console.println( "[qt] backend=" + kind )
        if kind != "qt"
        {
            ret 1
        }

        _app = SLang.QT.newApp()
        if _app == null
        {
            Console.println( "[qt] FAIL: newApp" )
            ret 0
        }

        SLang.QWidget host = SLang.QT.newWidget( 0 )
        if host == null
        {
            Console.println( "[qt] FAIL: newWidget" )
            ret 0
        }
        host.setTitle( "Drawing -> RenderTexture/RGBA -> QImage grid (8 charts)" )
        host.resize( 1260, 470 )

        List<string> caps = DrawingQtTest.captions()
        Int32 idx = 0
        while idx < 8
        {
            Int32 col = idx % 4
            Int32 row = idx / 4
            Int32 x = 12 + col * 308
            Int32 yCap = 40 + row * 216
            Int32 yCell = 60 + row * 216

            SLang.QLabel cap = DrawingQtTest.makeLabel( host.handle, caps._getItem_( idx ), x, yCap, 300, 18 )
            SLang.QLabel cell = DrawingQtTest.makeLabel( host.handle, "", x, yCell, 300, 200 )

            if idx == 0 { _cap0 = cap; _cell0 = cell }
            if idx == 1 { _cap1 = cap; _cell1 = cell }
            if idx == 2 { _cap2 = cap; _cell2 = cell }
            if idx == 3 { _cap3 = cap; _cell3 = cell }
            if idx == 4 { _cap4 = cap; _cell4 = cell }
            if idx == 5 { _cap5 = cap; _cell5 = cell }
            if idx == 6 { _cap6 = cap; _cell6 = cell }
            if idx == 7 { _cap7 = cap; _cell7 = cell }

            DrawingQtTest.blit( idx, cell )
            idx = idx + 1
        }

        host.show()
        Int32 pump = 0
        while pump < 10
        {
            _app.processEvents()
            pump = pump + 1
        }

        Console.println( "[qt] grid window up: 8 charts, 60s auto-quit" )
        SLang.QTimer quitter = SLang.QT.newTimer( 60000, true, DrawingQtTest.onQuit )
        _app.exec()
        quitter.delete()
        host.delete()

        if _pixOk != 8
        {
            Console.println( "[qt] FAIL: pixOk=" + _pixOk.toString() + " / 8" )
            ret 0
        }
        Console.println( "[qt] pixOk=" + _pixOk.toString() + " / 8 charts blitted to QLabel regions" )
        ret 2
    }

    # ── 入口 ─────────────────────────────────────────────────

    public static void fun()
    {
        Console.println( "===== DrawingQtTest start =====" )
        DrawingQtTest.buildCharts()

        Int32 r = DrawingQtTest.runQtWindow()
        if r == 2
        {
            DrawingQtTest.check( "qt grid window blit all 8 charts (pixOk=" + _pixOk.toString() + ")", true )
        }
        if r == 1
        {
            Console.println( "-- [SKIP] qt grid window: backend=" + SLang.QT.backendKind() + " --" )
        }
        if r == 0
        {
            DrawingQtTest.check( "qt grid window blit all 8 charts", false )
        }

        DrawingQtTest.freeAll()
        Console.println( "===== DrawingQtTest end PASS=" + s_pass.toString() + " FAIL=" + s_fail.toString() + " =====" )
    }
}
