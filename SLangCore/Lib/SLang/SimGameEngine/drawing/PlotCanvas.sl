# =========================================================================
# Stats/PlotCanvas.sl —— StatsPlot 命名空间下的软光栅画布（渲染层兼容壳）
#
# v2.24 起不再自带任何光栅：extends DrawCanvas，以 SOFTWARE 后端创建，
# 像素 / 图元 / 文本 / 回读全部继承自 DrawCanvas（软光栅实现见 DrawRaster）。
# 保留本类的目的只有一个——StatsPlot 对外 API（PlotIo / 样例 / 测试）里
# `StatsPlot.PlotCanvas` 这个类型名与旧方法名不变：
#   rectBorder → rect   circleFilled → fillCircle   polygonFilled → fillPolygon
# 像素契约：RGBA8 top-down、alpha 恒 255，原生缓冲（Memory.alloc）。
#   pixelPtr() 直接对喂 slQT QLabel.setPixmapRgba(ptr, w, h)。
# 注意：SLang 子类构造不自动调父类 _init_，本类 _init_ 显式复位父类字段。
# =========================================================================

import Core;
import Std;

namespace StatsPlot
{
    public class PlotCanvas extends DrawCanvas
    {
        public void _init_()
        {
            # 父类字段（SLang 子类构造不自动触发父类 _init_）
            this._bd = null
            this._w = 0
            this._h = 0
            this._px = 0
            this._pxDirty = true
            this._frame = null
        }

        # ── 创建（软光栅；w/h<=0 时返回未就绪画布）────────────
        public static PlotCanvas create( Int32 w, Int32 h )
        {
            PlotCanvas c = PlotCanvas()
            DrawCanvas._initSoftware( c, w, h )
            ret c
        }

        # ── 颜色：与 drawing/DrawTypes 同一打包契约与 R 调色板（静态别名）──
        public static Int32 rgb( Int32 r, Int32 g, Int32 b )
        {
            ret DrawTypes.rgb( r, g, b )
        }

        public static Int32 redOf( Int32 c )
        {
            ret DrawTypes.redOf( c )
        }

        public static Int32 greenOf( Int32 c )
        {
            ret DrawTypes.greenOf( c )
        }

        public static Int32 blueOf( Int32 c )
        {
            ret DrawTypes.blueOf( c )
        }

        public static Int32 palette( Int32 i )
        {
            ret DrawTypes.palette( i )
        }

        # ── 旧方法名兼容（语义同父类）──────────────────────────
        public void rectBorder( Int32 x, Int32 y, Int32 w, Int32 h, Int32 c )
        {
            this.rect( x, y, w, h, c )
        }

        public void circleFilled( Int32 cx, Int32 cy, Int32 r, Int32 c )
        {
            this.fillCircle( cx, cy, r, c )
        }

        public void polygonFilled( List<Float32> xs, List<Float32> ys, Int32 c )
        {
            this.fillPolygon( xs, ys, c )
        }
    }
}
