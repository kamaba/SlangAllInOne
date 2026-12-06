import Core;
import Std;
import SLangRender;

# GLPipeProbe —— SLangRender v2 管线 renderFrame 静默失败隔离探针
#（doc/27 P4 构建修复诊断：Test.slb 内 renderFrame 恒 false + err=ok +
#  lastStage=0，但同库 clear/readPixels/stat/setSky 绑定正常）
GLPipeProbe
{
    static run()
    {
        SystemPrintln( "=== GLPipeProbe begin ===" )

        bool init = SLang.Render.initialize()
        SystemPrintln( "[P] init=" + init.toString() + " err=" + SLang.Render.errorString() )

        SLang.RenderPipeline p = SLang.RenderPipeline.create( 160, 160 )
        SystemPrintln( "[P] pipe create ok=" + ( p != null ).toString() )
        if p == null
        {
            SystemPrintln( "[P] pipe create err=" + SLang.Render.errorString() )
            ret
        }

        # beginFrame 单步（sig i64,f32->bool，无 ptr）——阶段 1 直达
        bool bf = p.beginFrame( 0.0f )
        SystemPrintln( "[P] beginFrame=" + bf.toString() + " err=" + SLang.Render.errorString() + " lastStage=" + p.stat( 7 ).toString() )

        # renderFrame 全流程（sig i64,f32,ptr->bool）
        Int64 px = Memory.alloc( 160 * 160 * 4 )
        bool rf = p.renderFrame( 0.0f, px )
        SystemPrintln( "[P] renderFrame=" + rf.toString() + " err=" + SLang.Render.errorString() + " lastStage=" + p.stat( 7 ).toString() )

        # v1 直连对照（sig i64,f32,f32,f32,ptr->bool）
        SLang.RenderContext c = SLang.RenderContext.create( 160, 160 )
        bool v1 = c.renderFrame( 1.0f, 0.0f, 0.0f, px )
        SystemPrintln( "[P] v1 renderFrame=" + v1.toString() + " err=" + SLang.Render.errorString() )

        # 中心像素（v1 红三角应让中心偏红）
        Int32 cx = 80 * 4 + 80 * 160 * 4
        SystemPrintln( "[P] v1 center px r=" + Memory.readUInt8( px, cx ).toString() + " g=" + Memory.readUInt8( px, cx + 1 ).toString() )

        SystemPrintln( "=== GLPipeProbe end ===" )
    }
}
