/* =========================================================================
 * sl_rhi_gl.c —— RHI 后端：Windows WGL + OpenGL 3.3 core
 *
 * 原 sl_render.c 的全部 GL/WGL 逻辑迁入本文件：
 *   - opengl32.dll 双通道运行期解析（wglGetProcAddress / GetProcAddress，
 *     零 SDK 头与 .lib 依赖）；
 *   - 隐藏窗口 + WGL 3.3 core 上下文（离屏渲染，仅借用窗口做上下文锚点）；
 *   - 6 组 GLSL 着色器程序 / 4 张静态网格 / PerDraw UBO（进程级共享）；
 *   - FBO 渲染目标、纹理、管线 pass、v1 直连 pass、回读行翻。
 *
 * 上层经 sl_rhi.h 的 vtable 调用；错误经 sl_render.c 的
 * set_error / set_error_detail 上抛（共享 s_ready / s_perdraw）。
 * ========================================================================= */
#include "sl_render_internal.h"   /* vm_sl_render.h + RHI/sl_rhi.h + 共享结构 */
#include "sl_rhi_shaders_gen.h"   /* v3.5 固化着色器（GLSL330 + ESSL300 + DXBC blob）*/

/* 固化头槽位一致性编译期检查：枚举 gen 段长度必须正好覆盖 SLR_GEN_SETS
 * 全表（不匹配 = 枚举与固化头版本脱节，编译期即爆）*/
typedef char slr_gen_slot_check[
    (SLR_GEN_EFFECT_COUNT * 2 == SLR_PROG_COUNT - SLR_PROG_GEN_BASE) ? 1 : -1];

/* ===================================================================== */
/* GL 类型 / 常量（手写，不依赖 SDK 头）                                  */
/* ===================================================================== */
typedef int         GLint;
typedef int         GLsizei;
typedef unsigned int GLuint;
typedef unsigned int GLenum;
typedef unsigned int GLbitfield;
typedef unsigned char GLboolean;
typedef float       GLfloat;
typedef double      GLdouble;
typedef char        GLchar;
typedef ptrdiff_t   GLintptr;
typedef ptrdiff_t   GLsizeiptr;

#define GL_NO_ERROR               0
#define GL_FALSE                  0
#define GL_TRUE                   1
#define GL_TRIANGLES              0x0004
#define GL_UNSIGNED_BYTE          0x1401
#define GL_FLOAT                  0x1406
#define GL_RGBA                   0x1908
#define GL_RGBA8                  0x8058
#define GL_DEPTH_COMPONENT24      0x81A6
#define GL_COLOR_BUFFER_BIT        0x00004000
#define GL_DEPTH_BUFFER_BIT       0x00000100
#define GL_BLEND                  0x0BE2
#define GL_SRC_ALPHA              0x0302
#define GL_ONE_MINUS_SRC_ALPHA    0x0303
#define GL_DEPTH_TEST             0x0B71
#define GL_DEPTH_FUNC             0x0B74
#define GL_SCISSOR_TEST           0x0C11
#define GL_LESS                   0x0201
#define GL_LEQUAL                 0x0203
#define GL_ARRAY_BUFFER           0x8892
#define GL_STATIC_DRAW            0x88E4
#define GL_DYNAMIC_DRAW           0x88E8
#define GL_UNIFORM_BUFFER         0x8A11
#define GL_TEXTURE_2D             0x0DE1
#define GL_TEXTURE_CUBE_MAP             0x8513
#define GL_TEXTURE_CUBE_MAP_POSITIVE_X  0x8515
#define GL_TEXTURE_WRAP_R               0x8072
#define GL_TEXTURE0               0x84C0
#define GL_TEXTURE1               0x84C1
#define GL_TEXTURE2               0x84C2   /* N2a：shadow depth 采样单元 */
#define GL_TEXTURE_MIN_FILTER     0x2801
#define GL_TEXTURE_MAG_FILTER     0x2800
#define GL_TEXTURE_WRAP_S         0x2802
#define GL_TEXTURE_WRAP_T         0x2803
#define GL_LINEAR                 0x2601
#define GL_NEAREST                0x2600  /* N2a：深度纹理 NEAREST（shader 手动 PCF）*/
#define GL_CLAMP_TO_EDGE          0x812F
#define GL_NONE                   0
#define GL_DEPTH_COMPONENT        0x1902
#define GL_UNSIGNED_INT           0x1405  /* depth texture 像素类型（TexImage data=NULL 仅占位）*/
#define GL_FRAMEBUFFER            0x8D40
#define GL_RENDERBUFFER           0x8D41
#define GL_COLOR_ATTACHMENT0      0x8CE0
#define GL_DEPTH_ATTACHMENT       0x8D00
#define GL_FRAMEBUFFER_COMPLETE   0x8CD5
#define GL_VERTEX_SHADER          0x8B31
#define GL_FRAGMENT_SHADER        0x8B30
#define GL_COMPILE_STATUS         0x8B81
#define GL_LINK_STATUS            0x8B82
#define GL_INFO_LOG_LENGTH        0x8B84
#define GL_PACK_ALIGNMENT         0x0D05
#define GL_UNPACK_ALIGNMENT       0x0CF5
#define GL_VENDOR                 0x1F00
#define GL_RENDERER               0x1F01
#define GL_VERSION                0x1F02
/* v3.6 MSAA（GL 3.2/3.0 core）*/
#define GL_TEXTURE_2D_MULTISAMPLE 0x9100
#define GL_READ_FRAMEBUFFER       0x8CA8
#define GL_DRAW_FRAMEBUFFER       0x8CA9

#ifndef APIENTRY
#define APIENTRY
#endif

/* ---- GL 函数指针：两遍展开（先 typedef 后定义）---- */
#define GLDECL(name, ret, params) typedef ret (APIENTRY *PFN_##name) params;
#include "RHI/sl_gl_procs.h"
#undef GLDECL
#define GLDECL(name, ret, params) PFN_##name p_##name = NULL;
#include "RHI/sl_gl_procs.h"
#undef GLDECL

/* ===================================================================== */
/* 后端私有状态                                                           */
/* ===================================================================== */
struct SlrRhiTarget            /* GL 渲染目标 = FBO + 颜色纹理 + 可选深度 RB */
{
    int w, h;
    GLuint fbo, tex, rb;
    GLuint depth_tex;   /* N2a shadow：可采样深度纹理（仅 shadow 目标非 0）*/
    int samples;        /* v3.6 MSAA：>0 = 多采样目标（颜色多采样纹理）*/
};

typedef struct { int mvp, color, tex, shadow_tex; int obj_index; int src, bright, sat, vig; int contrast, vigsm, hue, grain, seed, tmap, filt; int sky_top, sky_bottom; int fxaa_on, fxaa_span; } GlProgUni;
typedef struct { GLuint vao, vbo; int count; } GlMesh;

static GLuint       s_progs[SLR_PROG_COUNT];
static GlProgUni  s_uni[SLR_PROG_COUNT];
/* v3.7 TAA：独立程序（不占 s_progs 枚举槽，避免 gen 槽校验平移）*/
static GLuint       s_prog_taa = 0;
static struct { int cur, vel, hist, blend, reset, texel; } s_uni_taa;
/* v3.8 Motion Blur：独立程序（VS_FULL 复用，uSrc=0 uVel=1）*/
static GLuint       s_prog_mb = 0;
static struct { int src, vel, scale, samples; } s_uni_mb;
static GLuint       s_ubo = 0;
static GLuint       s_ubo_light = 0;   /* LightBlock UBO（绑定点 1）*/
static GLuint       s_ubo_prev = 0;    /* v3.6 PerDrawPrev UBO（绑定点 2）*/
static GlMesh      s_meshes[4];
static GlMesh      s_custom[SLR_CUSTOM_MESHES];   /* 动态网格（mesh id = 4+slot）*/
static GLuint       s_desc_tex[SLR_DESC_TEX_SLOTS];   /* 描述符槽表（free_shared 前向引用）*/
/* N2a shadow 深度 pass 窗口标志：shadow_begin 置 1，主渲染写色入口
 * （begin_scene/camera_begin）清 0——gl_set_state(0) 在窗口内须保留
 * 深度写入（stage_shadow_pass 在 shadow_begin 后逐级联调 set_state(0)，
 * 否则画宗算法根修的关深度会把 shadow map 写空；Windows GL 同样受益）*/
static int          s_shadow_pass = 0;

/* doc/13 §2.1 诊断：draw_sky_cube 的 glGetError / prog 句柄编码
 *（printf 跨 VM 不可靠，状态通道 slr_sky_draw_diag 读取）*/
int g_sky_draw_diag = -1;

/* SKY_CUBE 程序（懒创建，见 gl_draw_sky_cube）+ 相机 uniforms 位置 */
static GLuint g_sky_cube_prog = 0;
static GLint  g_sky_uni_fwd = -1;
static GLint  g_sky_uni_right = -1;
static GLint  g_sky_uni_up = -1;
static GLint  g_sky_uni_tan = -1;

SLR_API int slr_sky_draw_diag(int64_t pipe)
{
    (void)pipe;
    return g_sky_draw_diag;
}

/* 诊断：SKY_CUBE 程序句柄（0 = 未懒创建） */
SLR_API int slr_sky_prog_handle(int64_t pipe)
{
    (void)pipe;
    return (int)g_sky_cube_prog;
}

#if defined(_WIN32)
static HMODULE  s_hgl = NULL;
static HWND     s_hwnd = NULL;
static HDC      s_hdc = NULL;
static HGLRC    s_hrc = NULL;

/* ---- WGL 符号（opengl32.dll 直导出）---- */
typedef HGLRC (WINAPI *PFN_wglCreateContext)(HDC);
typedef BOOL  (WINAPI *PFN_wglMakeCurrent)(HDC, HGLRC);
typedef BOOL  (WINAPI *PFN_wglDeleteContext)(HGLRC);
typedef HGLRC (WINAPI *PFN_wglCreateContextAttribsARB)(HDC, HGLRC, const int*);
typedef PROC  (WINAPI *PFN_wglGetProcAddress)(LPCSTR);

static PFN_wglCreateContext           pwglCreateContext;
static PFN_wglMakeCurrent             pwglMakeCurrent;
static PFN_wglDeleteContext           pwglDeleteContext;
static PFN_wglCreateContextAttribsARB pwglCreateContextAttribsARB;
static PFN_wglGetProcAddress          pwglGetProcAddress;
#elif defined(__APPLE__)
/* ---- macOS CGL 离屏上下文（OpenGL 4.1 core 上限；FBO 渲染无需 drawable）---- */
#include <dlfcn.h>
#include <OpenGL/OpenGL.h>
static CGLContextObj s_cgl = NULL;
#endif

static CRITICAL_SECTION s_lock;
static int      s_lock_init = 0;

/* ===================================================================== */
/* 着色器（GLSL 330 core，与 D3D11/VK 后端逐组对应）                       */
/* ===================================================================== */
static const char* VS_SCENE =
    "#version 330 core\n"
    "layout(location=0) in vec2 aPos;\n"
    "layout(location=1) in vec2 aUv;\n"
    "uniform mat4 uMVP;\n"
    "out vec2 vUv;\n"
    "void main(){ vUv = aUv; gl_Position = uMVP * vec4(aPos, 0.0, 1.0); }\n";

static const char* FS_FLAT =
    "#version 330 core\n"
    "out vec4 oCol;\n"
    "uniform vec4 uColor;\n"
    "void main(){ oCol = uColor; }\n";

static const char* FS_TEX =
    "#version 330 core\n"
    "in vec2 vUv;\n"
    "out vec4 oCol;\n"
    "uniform vec4 uColor;\n"
    "uniform sampler2D uTex;\n"
    "void main(){ oCol = uColor * texture(uTex, vUv); }\n";

static const char* VS_PSCENE =
    "#version 330 core\n"
    "layout(location=0) in vec2 aPos;\n"
    "layout(location=1) in vec2 aUv;\n"
    "layout(std140) uniform PerDraw { mat4 uMVP[64]; vec4 uColor[64]; vec4 uWMat[128]; vec4 uSpec[64]; };\n"
    "uniform int uObjIndex;\n"
    "out vec2 vUv;\n"
    "out vec2 vWorld;\n"
    "out vec2 vNrm;\n"
    "flat out int vObj;\n"
    "void main(){\n"
    "  vUv = aUv;\n"
    "  int obj = uObjIndex + gl_InstanceID;\n"
    "  int k = obj * 2;\n"
    "  vWorld = vec2(dot(aPos, uWMat[k].xy), dot(aPos, uWMat[k].zw)) + uWMat[k + 1].xy;\n"
    "  vNrm = uWMat[k + 1].zw;\n"
    "  vObj = obj;\n"
    "  gl_Position = uMVP[obj] * vec4(aPos, 0.0, 1.0); }\n";

/* 管线片元光照（GL/GLES/D3D11 三方公式逐字一致，跨后端同效果）：
 * 光 = 环境光 + 平行光(ndl 按物体朝向) + 聚光(锥角平滑 + 距离平方衰减)。
 * 默认态（无光源 + ambient=1）输出 = albedo * 1.0，与旧版逐字节一致。 */
static const char* FS_PFLAT =
    "#version 330 core\n"
    "layout(std140) uniform PerDraw { mat4 uMVP[64]; vec4 uColor[64]; vec4 uWMat[128]; vec4 uSpec[64]; };\n"
    "layout(std140) uniform LightBlock {\n"
    "  vec4 uAmbient; vec4 uDirColor; vec4 uDirDir;\n"
    "  vec4 uSpotColor; vec4 uSpotPosRange; vec4 uSpotDirCos; };\n"
    "flat in int vObj;\n"
    "in vec2 vWorld;\n"
    "in vec2 vNrm;\n"
    "out vec4 oCol;\n"
    "void main(){\n"
    "  vec4 base = uColor[vObj];\n"
    "  vec3 light = vec3(uAmbient.x);\n"
    "  if (uDirColor.a > 0.5) light += uDirColor.rgb * max(dot(vNrm, uDirDir.xy), 0.0);\n"
    "  if (uSpotColor.a > 0.5) {\n"
    "    vec2 toF = vWorld - uSpotPosRange.xy;\n"
    "    float d = length(toF);\n"
    "    float att = clamp(1.0 - d / max(uSpotPosRange.z, 1e-4), 0.0, 1.0);\n"
    "    att *= att;\n"
    "    float ca = dot(toF, uSpotDirCos.xy) / max(d, 1e-4);\n"
    "    float ce = uSpotDirCos.z;\n"
    "    light += uSpotColor.rgb * att * smoothstep(ce, ce + (1.0 - ce) * 0.5, ca);\n"
    "  }\n"
    "  oCol = vec4(base.rgb * light, base.a); }\n";

static const char* FS_PTEX =
    "#version 330 core\n"
    "layout(std140) uniform PerDraw { mat4 uMVP[64]; vec4 uColor[64]; vec4 uWMat[128]; vec4 uSpec[64]; };\n"
    "layout(std140) uniform LightBlock {\n"
    "  vec4 uAmbient; vec4 uDirColor; vec4 uDirDir;\n"
    "  vec4 uSpotColor; vec4 uSpotPosRange; vec4 uSpotDirCos; };\n"
    "flat in int vObj;\n"
    "uniform sampler2D uTex;\n"
    "in vec2 vUv;\n"
    "in vec2 vWorld;\n"
    "in vec2 vNrm;\n"
    "out vec4 oCol;\n"
    "void main(){\n"
    "  vec4 base = uColor[vObj] * texture(uTex, vUv);\n"
    "  vec3 light = vec3(uAmbient.x);\n"
    "  if (uDirColor.a > 0.5) light += uDirColor.rgb * max(dot(vNrm, uDirDir.xy), 0.0);\n"
    "  if (uSpotColor.a > 0.5) {\n"
    "    vec2 toF = vWorld - uSpotPosRange.xy;\n"
    "    float d = length(toF);\n"
    "    float att = clamp(1.0 - d / max(uSpotPosRange.z, 1e-4), 0.0, 1.0);\n"
    "    att *= att;\n"
    "    float ca = dot(toF, uSpotDirCos.xy) / max(d, 1e-4);\n"
    "    float ce = uSpotDirCos.z;\n"
    "    light += uSpotColor.rgb * att * smoothstep(ce, ce + (1.0 - ce) * 0.5, ca);\n"
    "  }\n"
    "  oCol = vec4(base.rgb * light, base.a); }\n";

/* v3.4 Phong 光照模型（GL/GLES/D3D11 三方公式逐字一致）：
 * v3.3 光照 + 伪 3D 高光 —— N = normalize(vec3(vNrm, 0.75))，
 * V = (0,0,1)，R = reflect(-L, N)，spec = pow(max(dot(R,V),0), shin) * strength。
 * 直射光 L = normalize(vec3(uDirDir.xy, 0.6))；聚光 L 沿 -toF + 0.6 高度分量，
 * 高光随锥角/距离衰减。sp = uSpec[vObj].xy（x=强度 y=光泽度）。 */
static const char* FS_PHONG_FLAT =
    "#version 330 core\n"
    "layout(std140) uniform PerDraw { mat4 uMVP[64]; vec4 uColor[64]; vec4 uWMat[128]; vec4 uSpec[64]; };\n"
    "layout(std140) uniform LightBlock {\n"
    "  vec4 uAmbient; vec4 uDirColor; vec4 uDirDir;\n"
    "  vec4 uSpotColor; vec4 uSpotPosRange; vec4 uSpotDirCos; };\n"
    "flat in int vObj;\n"
    "in vec2 vWorld;\n"
    "in vec2 vNrm;\n"
    "out vec4 oCol;\n"
    "void main(){\n"
    "  vec4 base = uColor[vObj];\n"
    "  vec3 light = vec3(uAmbient.x);\n"
    "  vec3 N = normalize(vec3(vNrm, 0.75));\n"
    "  vec3 V = vec3(0.0, 0.0, 1.0);\n"
    "  vec2 sp = uSpec[vObj].xy;\n"
    "  float shin = max(sp.y, 0.001);\n"
    "  if (uDirColor.a > 0.5) {\n"
    "    light += uDirColor.rgb * max(dot(vNrm, uDirDir.xy), 0.0);\n"
    "    vec3 L = normalize(vec3(uDirDir.xy, 0.6));\n"
    "    vec3 R = reflect(-L, N);\n"
    "    light += uDirColor.rgb * pow(max(dot(R, V), 0.0), shin) * sp.x;\n"
    "  }\n"
    "  if (uSpotColor.a > 0.5) {\n"
    "    vec2 toF = vWorld - uSpotPosRange.xy;\n"
    "    float d = length(toF);\n"
    "    float att = clamp(1.0 - d / max(uSpotPosRange.z, 1e-4), 0.0, 1.0);\n"
    "    att *= att;\n"
    "    float ca = dot(toF, uSpotDirCos.xy) / max(d, 1e-4);\n"
    "    float ce = uSpotDirCos.z;\n"
    "    float cone = smoothstep(ce, ce + (1.0 - ce) * 0.5, ca);\n"
    "    light += uSpotColor.rgb * att * cone;\n"
    "    vec3 L2 = normalize(vec3(-toF / max(d, 1e-4), 0.6));\n"
    "    vec3 R2 = reflect(-L2, N);\n"
    "    light += uSpotColor.rgb * att * cone * pow(max(dot(R2, V), 0.0), shin) * sp.x;\n"
    "  }\n"
    "  oCol = vec4(base.rgb * light, base.a); }\n";

static const char* FS_PHONG_TEX =
    "#version 330 core\n"
    "layout(std140) uniform PerDraw { mat4 uMVP[64]; vec4 uColor[64]; vec4 uWMat[128]; vec4 uSpec[64]; };\n"
    "layout(std140) uniform LightBlock {\n"
    "  vec4 uAmbient; vec4 uDirColor; vec4 uDirDir;\n"
    "  vec4 uSpotColor; vec4 uSpotPosRange; vec4 uSpotDirCos; };\n"
    "flat in int vObj;\n"
    "uniform sampler2D uTex;\n"
    "in vec2 vUv;\n"
    "in vec2 vWorld;\n"
    "in vec2 vNrm;\n"
    "out vec4 oCol;\n"
    "void main(){\n"
    "  vec4 base = uColor[vObj] * texture(uTex, vUv);\n"
    "  vec3 light = vec3(uAmbient.x);\n"
    "  vec3 N = normalize(vec3(vNrm, 0.75));\n"
    "  vec3 V = vec3(0.0, 0.0, 1.0);\n"
    "  vec2 sp = uSpec[vObj].xy;\n"
    "  float shin = max(sp.y, 0.001);\n"
    "  if (uDirColor.a > 0.5) {\n"
    "    light += uDirColor.rgb * max(dot(vNrm, uDirDir.xy), 0.0);\n"
    "    vec3 L = normalize(vec3(uDirDir.xy, 0.6));\n"
    "    vec3 R = reflect(-L, N);\n"
    "    light += uDirColor.rgb * pow(max(dot(R, V), 0.0), shin) * sp.x;\n"
    "  }\n"
    "  if (uSpotColor.a > 0.5) {\n"
    "    vec2 toF = vWorld - uSpotPosRange.xy;\n"
    "    float d = length(toF);\n"
    "    float att = clamp(1.0 - d / max(uSpotPosRange.z, 1e-4), 0.0, 1.0);\n"
    "    att *= att;\n"
    "    float ca = dot(toF, uSpotDirCos.xy) / max(d, 1e-4);\n"
    "    float ce = uSpotDirCos.z;\n"
    "    float cone = smoothstep(ce, ce + (1.0 - ce) * 0.5, ca);\n"
    "    light += uSpotColor.rgb * att * cone;\n"
    "    vec3 L2 = normalize(vec3(-toF / max(d, 1e-4), 0.6));\n"
    "    vec3 R2 = reflect(-L2, N);\n"
    "    light += uSpotColor.rgb * att * cone * pow(max(dot(R2, V), 0.0), shin) * sp.x;\n"
    "  }\n"
    "  oCol = vec4(base.rgb * light, base.a); }\n";

static const char* VS_FULL =
    "#version 330 core\n"
    "layout(location=0) in vec2 aPos;\n"
    "layout(location=1) in vec2 aUv;\n"
    "out vec2 vUv;\n"
    "void main(){ vUv = aUv; gl_Position = vec4(aPos, 0.0, 1.0); }\n";

static const char* FS_BLIT =
    "#version 330 core\n"
    "in vec2 vUv;\n"
    "out vec4 oCol;\n"
    "uniform sampler2D uSrc;\n"
    "void main(){ oCol = texture(uSrc, vUv); }\n";

static const char* FS_POST =
    "#version 330 core\n"
    "in vec2 vUv;\n"
    "out vec4 oCol;\n"
    "uniform sampler2D uSrc;\n"
    "uniform float uBrightness;\n"
    "uniform float uContrast;\n"
    "uniform float uSaturation;\n"
    "uniform float uVignette;\n"
    "uniform float uVigSmooth;\n"
    "uniform float uHueShift;\n"
    "uniform float uGrain;\n"
    "uniform float uGrainSeed;\n"
    "uniform int   uTonemap;\n"
    "uniform vec3  uColorFilter;\n"
    "uniform int   uFxaaOn;\n"
    "uniform float uFxaaSpanMax;\n"
    "float hashg(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }\n"
    "vec3 hueRot(vec3 c, float a){\n"
    "  vec3 k = vec3(0.57735);\n"
    "  float cs = cos(a), sn = sin(a);\n"
    "  return c*cs + cross(k, c)*sn + k*dot(k, c)*(1.0-cs);\n"
    "}\n"
    "vec3 fxaa(vec3 rgbM, vec2 uv, vec2 ts){\n"
    "  vec3 L = vec3(0.299, 0.587, 0.114);\n"
    "  vec3 rgbNW = texture(uSrc, uv + vec2(-1.0,-1.0)*ts).rgb;\n"
    "  vec3 rgbNE = texture(uSrc, uv + vec2( 1.0,-1.0)*ts).rgb;\n"
    "  vec3 rgbSW = texture(uSrc, uv + vec2(-1.0, 1.0)*ts).rgb;\n"
    "  vec3 rgbSE = texture(uSrc, uv + vec2( 1.0, 1.0)*ts).rgb;\n"
    "  float lNW = dot(rgbNW, L), lNE = dot(rgbNE, L);\n"
    "  float lSW = dot(rgbSW, L), lSE = dot(rgbSE, L), lM = dot(rgbM, L);\n"
    "  float lMin = min(lM, min(min(lNW, lNE), min(lSW, lSE)));\n"
    "  float lMax = max(lM, max(max(lNW, lNE), max(lSW, lSE)));\n"
    "  vec2 dir = vec2(-((lNW + lNE) - (lSW + lSE)), ((lNW + lSW) - (lNE + lSE)));\n"
    "  float dirReduce = max((lNW + lNE + lSW + lSE) * 0.03125, 0.0078125);\n"
    "  float rcpMin = 1.0 / (min(abs(dir.x), abs(dir.y)) + dirReduce);\n"
    "  dir = clamp(dir * rcpMin, vec2(-uFxaaSpanMax), vec2(uFxaaSpanMax)) * ts;\n"
    "  vec3 rgbA = 0.5 * (texture(uSrc, uv + dir * (-0.166667)).rgb\n"
    "                   + texture(uSrc, uv + dir * ( 0.166667)).rgb);\n"
    "  vec3 rgbB = rgbA * 0.5 + 0.25 * (texture(uSrc, uv + dir * (-0.5)).rgb\n"
    "                                 + texture(uSrc, uv + dir * ( 0.5)).rgb);\n"
    "  float lB = dot(rgbB, L);\n"
    "  if (lB < lMin || lB > lMax) return rgbA;\n"
    "  return rgbB;\n"
    "}\n"
    "void main(){\n"
    "  vec3 c = texture(uSrc, vUv).rgb;\n"
    "  if (uFxaaOn == 1) {\n"
    "    vec2 ts = 1.0 / vec2(textureSize(uSrc, 0));\n"
    "    c = fxaa(c, vUv, ts);\n"
    "  }\n"
    "  c *= uBrightness;\n"
    "  c *= uColorFilter;\n"
    "  c = mix(vec3(0.5), c, uContrast);\n"
    "  c = hueRot(c, radians(uHueShift));\n"
    "  float l = dot(c, vec3(0.299, 0.587, 0.114));\n"
    "  c = mix(vec3(l), c, uSaturation);\n"
    "  if (uTonemap == 1) { c = c / (1.0 + c); }\n"
    "  vec2 d = vUv - vec2(0.5);\n"
    "  float r2 = d.x*d.x + d.y*d.y;\n"
    "  float sExp = mix(0.6, 1.0, clamp(uVigSmooth, 0.0, 1.0));\n"
    "  c *= 1.0 - uVignette * pow(r2, sExp) * 2.67;\n"
    "  if (uGrain > 0.0) {\n"
    "    float g = hashg(vUv * vec2(1280.0, 720.0) + uGrainSeed) - 0.5;\n"
    "    c += g * uGrain;\n"
    "  }\n"
    "  oCol = vec4(clamp(c, vec3(0.0), vec3(1.0)), 1.0);\n"
    "}\n";

/* P6 渐变天空：uv.y 0(底)->1(顶) 线性插值（vUv 原点在左下）*/
static const char* FS_SKY =
    "#version 330 core\n"
    "in vec2 vUv;\n"
    "out vec4 oCol;\n"
    "uniform vec3 uTop;\n"
    "uniform vec3 uBottom;\n"
    "void main(){ oCol = vec4(mix(uBottom, uTop, vUv.y), 1.0); }\n";

/* v3.7 TAA：时域累积全屏 pass。uCur=当前帧（已 resolve），uVel=速度图
 * （RG=速度*0.5+0.5，NDC 空间），uHist=上帧累积；重投影 prevUv =
 * uv - decodedVel*0.5（NDC→UV 半幅）；3x3 邻域 clamp 历史防鬼影；
 * uReset=1 首帧直接输出当前帧；uBlend=当前帧权重（默认 0.1）。 */
static const char* FS_TAA =
    "#version 330 core\n"
    "in vec2 vUv;\n"
    "out vec4 oCol;\n"
    "uniform sampler2D uCur;\n"
    "uniform sampler2D uVel;\n"
    "uniform sampler2D uHist;\n"
    "uniform float uBlend;\n"
    "uniform int uReset;\n"
    "uniform vec2 uTexel;\n"
    "void main(){\n"
    "  vec3 c = texture(uCur, vUv).rgb;\n"
    "  if (uReset == 1) { oCol = vec4(c, 1.0); return; }\n"
    "  vec2 v = texture(uVel, vUv).rg * 2.0 - 1.0;\n"
    "  vec2 p = vUv - v * 0.5;\n"
    "  vec3 mn = c, mx = c;\n"
    "  for (int y = -1; y <= 1; y++)\n"
    "  { for (int x = -1; x <= 1; x++)\n"
    "    { vec3 t = texture(uCur, vUv + vec2(x, y) * uTexel).rgb;\n"
    "      mn = min(mn, t); mx = max(mx, t); } }\n"
    "  vec3 h = texture(uHist, clamp(p, vec2(0.0), vec2(1.0))).rgb;\n"
    "  h = clamp(h, mn, mx);\n"
    "  oCol = vec4(mix(h, c, uBlend), 1.0);\n"
    "}\n";

/* v3.8 Motion Blur：沿速度方向的对称快门采样（velocity RG=NDC 速度
 * *0.5+0.5）；采样数 4..16 运行期 uniform 控制（GLSL 固定上界 16），
 * 速度 ≈ 0 时全 tap 重合 = 原色（静止像素零模糊）。 */
static const char* FS_MB =
    "#version 330 core\n"
    "in vec2 vUv;\n"
    "out vec4 oCol;\n"
    "uniform sampler2D uSrc;\n"
    "uniform sampler2D uVel;\n"
    "uniform float uScale;\n"
    "uniform int uSamples;\n"
    "void main(){\n"
    "  vec2 v = texture(uVel, vUv).rg * 2.0 - 1.0;\n"
    "  vec3 c0 = texture(uSrc, vUv).rgb;\n"
    "  if (abs(v.x) < 0.0001 && abs(v.y) < 0.0001) { oCol = vec4(c0, 1.0); return; }\n"
    "  vec2 off = v * 0.5 * uScale;\n"
    "  float invN = 1.0 / float(uSamples);\n"
    "  vec3 acc = vec3(0.0);\n"
    "  for (int i = 0; i < 16; ++i)\n"
    "  {\n"
    "    if (i >= uSamples) break;\n"
    "    float t = (float(i) / float(uSamples - 1)) - 0.5;\n"
    "    acc += texture(uSrc, vUv + off * t).rgb;\n"
    "  }\n"
    "  oCol = vec4(acc * invN, 1.0);\n"
    "}\n";

/* doc/13 §2.1 第二步：cubemap 天空——全屏 quad 视线方向采样。
 * 正交相机朝 -Z：dir = normalize(x, y, -1)（vUv -> [-1,1] NDC），
 * 中心命中 -Z 面、边缘带 +X/-X/+Y/-Y 分量。透视相机旋转向量随相机专项。 */
static const char* FS_SKY_CUBE =
    "#version 330 core\n"
    "in vec2 vUv;\n"
    "out vec4 oCol;\n"
    "uniform samplerCube uCube;\n"
    "uniform vec3 uCamFwd;\n"
    "uniform vec3 uCamRight;\n"
    "uniform vec3 uCamUp;\n"
    "uniform vec2 uCamTan;\n"
    "void main(){\n"
    "  vec3 dir = normalize(uCamFwd + uCamRight * (vUv.x * 2.0 - 1.0) * uCamTan.x\n"
    "                          + uCamUp * (vUv.y * 2.0 - 1.0) * uCamTan.y);\n"
    "  oCol = vec4(texture(uCube, dir).rgb, 1.0);\n"
    "}\n";

/* v3.6 MotionVectors：速度 pass 双着色器。VS 同时取当前帧 MVP（PerDraw
 * 绑定点 0）与上帧 MVP（PerDrawPrev 绑定点 2），输出两套 NDC；FS 编码
 * RG = 速度*0.5+0.5（0.5 = 静止），B=0 A=1。正交投影 w=1（除法保守保留，
 * 兼容未来透视投影）。 */
static const char* VS_MOTION =
    "#version 330 core\n"
    "layout(location=0) in vec2 aPos;\n"
    "layout(location=1) in vec2 aUv;\n"
    "layout(std140) uniform PerDraw { mat4 uMVP[64]; vec4 uColor[64]; vec4 uWMat[128]; vec4 uSpec[64]; };\n"
    "layout(std140) uniform PerDrawPrev { mat4 uPrevMVP[64]; };\n"
    "uniform int uObjIndex;\n"
    "out vec2 vCur;\n"
    "out vec2 vPrev;\n"
    "void main(){\n"
    "  int obj = uObjIndex + gl_InstanceID;\n"
    "  vec4 c = uMVP[obj] * vec4(aPos, 0.0, 1.0);\n"
    "  vec4 p = uPrevMVP[obj] * vec4(aPos, 0.0, 1.0);\n"
    "  vCur = c.xy / max(c.w, 1e-5);\n"
    "  vPrev = p.xy / max(p.w, 1e-5);\n"
    "  gl_Position = c; }\n";

static const char* FS_MOTION =
    "#version 330 core\n"
    "in vec2 vCur;\n"
    "in vec2 vPrev;\n"
    "out vec4 oCol;\n"
    "void main(){\n"
    "  vec2 vel = (vCur - vPrev) * 0.5;\n"
    "  oCol = vec4(vel + 0.5, 0.0, 1.0); }\n";

static int compile_stage(GLuint prog, GLenum kind, const char* src)
{
    GLuint sh = p_glCreateShader(kind);
    GLint ok = 0, len = 0;
    char log[512];
    p_glShaderSource(sh, 1, &src, NULL);
    p_glCompileShader(sh);
    p_glGetShaderiv(sh, GL_COMPILE_STATUS, &ok);
    if (!ok)
    {
        log[0] = 0;
        p_glGetShaderiv(sh, GL_INFO_LOG_LENGTH, &len);
        if (len > 0) p_glGetShaderInfoLog(sh, sizeof(log) - 1, NULL, log);
        set_error_detail(SLR_E_SHADER, log);
        p_glDeleteShader(sh);
        return 0;
    }
    p_glAttachShader(prog, sh);
    p_glDeleteShader(sh);
    return 1;
}

static int link_program(GLuint prog)
{
    GLint ok = 0, len = 0;
    char log[512];
    p_glLinkProgram(prog);
    p_glGetProgramiv(prog, GL_LINK_STATUS, &ok);
    if (!ok)
    {
        log[0] = 0;
        p_glGetProgramiv(prog, GL_INFO_LOG_LENGTH, &len);
        if (len > 0) p_glGetProgramInfoLog(prog, sizeof(log) - 1, NULL, log);
        set_error_detail(SLR_E_SHADER, log);
        return 0;
    }
    return 1;
}

static int make_program(int slot, const char* vs, const char* fs)
{
    GLuint prog = p_glCreateProgram();
    if (!compile_stage(prog, GL_VERTEX_SHADER, vs)) return 0;
    if (!compile_stage(prog, GL_FRAGMENT_SHADER, fs)) return 0;
    if (!link_program(prog)) { p_glDeleteProgram(prog); return 0; }
    s_progs[slot] = prog;
    return 1;
}

/* ---- 共享资源构建（程序 + 网格 + PerDraw UBO）---- */
static int gl_make_shared(void)
{
    int i;
    for (i = 0; i < SLR_PROG_COUNT; i++) s_progs[i] = 0;

    if (!make_program(SLR_PROG_FLAT, VS_SCENE, FS_FLAT)) return 0;
    if (!make_program(SLR_PROG_TEX,  VS_SCENE, FS_TEX))  return 0;
    if (!make_program(SLR_PROG_PFLAT, VS_PSCENE, FS_PFLAT)) return 0;
    if (!make_program(SLR_PROG_PTEX,  VS_PSCENE, FS_PTEX))  return 0;
    if (!make_program(SLR_PROG_PHONG_FLAT, VS_PSCENE, FS_PHONG_FLAT)) return 0;
    if (!make_program(SLR_PROG_PHONG_TEX,  VS_PSCENE, FS_PHONG_TEX))  return 0;
    if (!make_program(SLR_PROG_BLIT, VS_FULL,  FS_BLIT))  return 0;
    if (!make_program(SLR_PROG_POST, VS_FULL,  FS_POST))  return 0;
    if (!make_program(SLR_PROG_SKY,  VS_FULL,  FS_SKY))   return 0;
    if (!make_program(SLR_PROG_MOTION, VS_MOTION, FS_MOTION)) return 0;
    /* v3.7 TAA：独立程序 + uniform 查询（VS 复用 VS_FULL）*/
    {
        GLuint p = p_glCreateProgram();
        if (!compile_stage(p, GL_VERTEX_SHADER, VS_FULL) ||
            !compile_stage(p, GL_FRAGMENT_SHADER, FS_TAA) ||
            !link_program(p)) return 0;
        s_prog_taa = p;
        s_uni_taa.cur   = p_glGetUniformLocation(s_prog_taa, "uCur");
        s_uni_taa.vel   = p_glGetUniformLocation(s_prog_taa, "uVel");
        s_uni_taa.hist  = p_glGetUniformLocation(s_prog_taa, "uHist");
        s_uni_taa.blend = p_glGetUniformLocation(s_prog_taa, "uBlend");
        s_uni_taa.reset = p_glGetUniformLocation(s_prog_taa, "uReset");
        s_uni_taa.texel = p_glGetUniformLocation(s_prog_taa, "uTexel");
        /* 采样单元固定：uCur=0 uVel=1 uHist=2（全屏 pass 无描述符表）*/
        p_glUseProgram(s_prog_taa);
        p_glUniform1i(s_uni_taa.cur, 0);
        p_glUniform1i(s_uni_taa.vel, 1);
        p_glUniform1i(s_uni_taa.hist, 2);
        p_glUseProgram(0);
    }
    /* v3.8 Motion Blur：独立程序（uSrc=0 uVel=1）*/
    {
        GLuint p = p_glCreateProgram();
        if (!compile_stage(p, GL_VERTEX_SHADER, VS_FULL) ||
            !compile_stage(p, GL_FRAGMENT_SHADER, FS_MB) ||
            !link_program(p)) return 0;
        s_prog_mb = p;
        s_uni_mb.src = p_glGetUniformLocation(s_prog_mb, "uSrc");
        s_uni_mb.vel = p_glGetUniformLocation(s_prog_mb, "uVel");
        s_uni_mb.scale = p_glGetUniformLocation(s_prog_mb, "uScale");
        s_uni_mb.samples = p_glGetUniformLocation(s_prog_mb, "uSamples");
        p_glUseProgram(s_prog_mb);
        p_glUniform1i(s_uni_mb.src, 0);
        p_glUniform1i(s_uni_mb.vel, 1);
        p_glUseProgram(0);
    }
    /* SKY_CUBE 不在此创建：init 期创建的该程序在渲染期不产出片段
     *（2026-11-17 差分实证——同上下文现场重建同源码程序即可出图），
     * 改为 draw_sky_cube 懒创建（g_sky_cube_prog），根因登记 doc/13 §2.1 */

    /* v3.5 固化效果槽：5 效果 × 2 变体（固化 GLSL 3.3 源运行期编译，
     * 与内建程序同一 make_program 路径——编译/链接失败同样致命）*/
    for (i = 0; i < SLR_GEN_EFFECT_COUNT * 2; i++)
    {
        const SlrGenShaderSet* gs = &SLR_GEN_SETS[i];
        if (!make_program(SLR_PROG_GEN_BASE + i, gs->glsl_vs, gs->glsl_fs)) return 0;
    }

    s_uni[SLR_PROG_FLAT].mvp   = p_glGetUniformLocation(s_progs[SLR_PROG_FLAT], "uMVP");
    s_uni[SLR_PROG_FLAT].color = p_glGetUniformLocation(s_progs[SLR_PROG_FLAT], "uColor");

    s_uni[SLR_PROG_TEX].mvp   = p_glGetUniformLocation(s_progs[SLR_PROG_TEX], "uMVP");
    s_uni[SLR_PROG_TEX].color = p_glGetUniformLocation(s_progs[SLR_PROG_TEX], "uColor");
    s_uni[SLR_PROG_TEX].tex   = p_glGetUniformLocation(s_progs[SLR_PROG_TEX], "uTex");

    s_uni[SLR_PROG_PFLAT].obj_index = p_glGetUniformLocation(s_progs[SLR_PROG_PFLAT], "uObjIndex");
    s_uni[SLR_PROG_PTEX].obj_index  = p_glGetUniformLocation(s_progs[SLR_PROG_PTEX], "uObjIndex");
    s_uni[SLR_PROG_PTEX].tex        = p_glGetUniformLocation(s_progs[SLR_PROG_PTEX], "uTex");
    s_uni[SLR_PROG_PHONG_FLAT].obj_index = p_glGetUniformLocation(s_progs[SLR_PROG_PHONG_FLAT], "uObjIndex");
    s_uni[SLR_PROG_PHONG_TEX].obj_index  = p_glGetUniformLocation(s_progs[SLR_PROG_PHONG_TEX], "uObjIndex");
    s_uni[SLR_PROG_PHONG_TEX].tex        = p_glGetUniformLocation(s_progs[SLR_PROG_PHONG_TEX], "uTex");

    /* v3.5 gen：全槽位取 uObjIndex；TEX 变体（偶数下标）取 uTex；
     * N2a：全 gen 槽取 uShadowTex 绑 TEXTURE2（flat/tex 变体都有 shadow 采样）*/
    for (i = 0; i < SLR_GEN_EFFECT_COUNT * 2; i++)
    {
        int gslot = SLR_PROG_GEN_BASE + i;
        s_uni[gslot].obj_index = p_glGetUniformLocation(s_progs[gslot], "uObjIndex");
        s_uni[gslot].shadow_tex = p_glGetUniformLocation(s_progs[gslot], "uShadowTex");
        if (!(i & 1))
            s_uni[gslot].tex = p_glGetUniformLocation(s_progs[gslot], "uTex");
    }

    s_uni[SLR_PROG_BLIT].src  = p_glGetUniformLocation(s_progs[SLR_PROG_BLIT], "uSrc");
    s_uni[SLR_PROG_POST].src  = p_glGetUniformLocation(s_progs[SLR_PROG_POST], "uSrc");
    s_uni[SLR_PROG_POST].bright = p_glGetUniformLocation(s_progs[SLR_PROG_POST], "uBrightness");
    s_uni[SLR_PROG_POST].sat    = p_glGetUniformLocation(s_progs[SLR_PROG_POST], "uSaturation");
    s_uni[SLR_PROG_POST].vig     = p_glGetUniformLocation(s_progs[SLR_PROG_POST], "uVignette");
    s_uni[SLR_PROG_POST].contrast = p_glGetUniformLocation(s_progs[SLR_PROG_POST], "uContrast");
    s_uni[SLR_PROG_POST].vigsm   = p_glGetUniformLocation(s_progs[SLR_PROG_POST], "uVigSmooth");
    s_uni[SLR_PROG_POST].hue     = p_glGetUniformLocation(s_progs[SLR_PROG_POST], "uHueShift");
    s_uni[SLR_PROG_POST].grain   = p_glGetUniformLocation(s_progs[SLR_PROG_POST], "uGrain");
    s_uni[SLR_PROG_POST].seed    = p_glGetUniformLocation(s_progs[SLR_PROG_POST], "uGrainSeed");
    s_uni[SLR_PROG_POST].tmap    = p_glGetUniformLocation(s_progs[SLR_PROG_POST], "uTonemap");
    s_uni[SLR_PROG_POST].filt    = p_glGetUniformLocation(s_progs[SLR_PROG_POST], "uColorFilter");
    s_uni[SLR_PROG_POST].fxaa_on   = p_glGetUniformLocation(s_progs[SLR_PROG_POST], "uFxaaOn");
    s_uni[SLR_PROG_POST].fxaa_span = p_glGetUniformLocation(s_progs[SLR_PROG_POST], "uFxaaSpanMax");
    s_uni[SLR_PROG_SKY].sky_top    = p_glGetUniformLocation(s_progs[SLR_PROG_SKY], "uTop");
    s_uni[SLR_PROG_SKY].sky_bottom = p_glGetUniformLocation(s_progs[SLR_PROG_SKY], "uBottom");
    s_uni[SLR_PROG_MOTION].obj_index = p_glGetUniformLocation(s_progs[SLR_PROG_MOTION], "uObjIndex");

    /* 采样器常量：管线纹理走 unit 1，全屏拷贝走 unit 0；
     * N2a：uShadowTex 走 unit 2——glUniform1i 只作用于当前绑定 program，
     * 必须逐槽 useProgram 后设置（gen 全槽含 shadow 采样）*/
    p_glUseProgram(s_progs[SLR_PROG_TEX]);
    p_glUniform1i(s_uni[SLR_PROG_TEX].tex, 1);
    p_glUseProgram(s_progs[SLR_PROG_PTEX]);
    p_glUniform1i(s_uni[SLR_PROG_PTEX].tex, 1);
    p_glUseProgram(s_progs[SLR_PROG_PHONG_TEX]);
    p_glUniform1i(s_uni[SLR_PROG_PHONG_TEX].tex, 1);
    for (i = 0; i < SLR_GEN_EFFECT_COUNT * 2; i++)
    {
        int gslot = SLR_PROG_GEN_BASE + i;
        p_glUseProgram(s_progs[gslot]);
        if (!(i & 1))
            p_glUniform1i(s_uni[gslot].tex, 1);
        if (s_uni[gslot].shadow_tex >= 0)
            p_glUniform1i(s_uni[gslot].shadow_tex, 2);
    }
    p_glUseProgram(s_progs[SLR_PROG_BLIT]);
    p_glUniform1i(s_uni[SLR_PROG_BLIT].src, 0);
    p_glUseProgram(s_progs[SLR_PROG_POST]);
    p_glUniform1i(s_uni[SLR_PROG_POST].src, 0);
    p_glUseProgram(0);

    /* PerDraw UBO：块绑定 0，全局一次 */
    {
        GLuint blk;
        blk = p_glGetUniformBlockIndex(s_progs[SLR_PROG_PFLAT], "PerDraw");
        if (blk != 0xFFFFFFFFu) p_glUniformBlockBinding(s_progs[SLR_PROG_PFLAT], blk, 0);
        blk = p_glGetUniformBlockIndex(s_progs[SLR_PROG_PTEX], "PerDraw");
        if (blk != 0xFFFFFFFFu) p_glUniformBlockBinding(s_progs[SLR_PROG_PTEX], blk, 0);
        blk = p_glGetUniformBlockIndex(s_progs[SLR_PROG_MOTION], "PerDraw");
        if (blk != 0xFFFFFFFFu) p_glUniformBlockBinding(s_progs[SLR_PROG_MOTION], blk, 0);
        for (i = 0; i < SLR_GEN_EFFECT_COUNT * 2; i++)
        {
            blk = p_glGetUniformBlockIndex(s_progs[SLR_PROG_GEN_BASE + i], "PerDraw");
            if (blk != 0xFFFFFFFFu)
                p_glUniformBlockBinding(s_progs[SLR_PROG_GEN_BASE + i], blk, 0);
        }
        p_glGenBuffers(1, &s_ubo);
        p_glBindBuffer(GL_UNIFORM_BUFFER, s_ubo);
        p_glBufferData(GL_UNIFORM_BUFFER, (GLsizeiptr)sizeof(SlrPerDraw), &s_perdraw, GL_DYNAMIC_DRAW);
        p_glBindBufferBase(GL_UNIFORM_BUFFER, 0, s_ubo);
        p_glBindBuffer(GL_UNIFORM_BUFFER, 0);
    }

    /* v3.6 PerDrawPrev UBO：块绑定 2（SLR_PROG_MOTION 消费 uPrevMVP；
     * 帧级 upload_perdraw_prev 更新。全局常驻绑定——motion pass 直接
     * draw_item，无需额外绑定步骤）*/
    {
        GLuint blk;
        blk = p_glGetUniformBlockIndex(s_progs[SLR_PROG_MOTION], "PerDrawPrev");
        if (blk != 0xFFFFFFFFu) p_glUniformBlockBinding(s_progs[SLR_PROG_MOTION], blk, 2);
        p_glGenBuffers(1, &s_ubo_prev);
        p_glBindBuffer(GL_UNIFORM_BUFFER, s_ubo_prev);
        p_glBufferData(GL_UNIFORM_BUFFER, (GLsizeiptr)sizeof(SlrPerDrawPrev), NULL, GL_DYNAMIC_DRAW);
        p_glBindBufferBase(GL_UNIFORM_BUFFER, 2, s_ubo_prev);
        p_glBindBuffer(GL_UNIFORM_BUFFER, 0);
    }

    /* LightBlock UBO：块绑定 1（PFLAT/PTEX/PHONG_* 消费；帧级 upload_lights 更新）*/
    {
        GLuint blk;
        blk = p_glGetUniformBlockIndex(s_progs[SLR_PROG_PFLAT], "LightBlock");
        if (blk != 0xFFFFFFFFu) p_glUniformBlockBinding(s_progs[SLR_PROG_PFLAT], blk, 1);
        blk = p_glGetUniformBlockIndex(s_progs[SLR_PROG_PTEX], "LightBlock");
        if (blk != 0xFFFFFFFFu) p_glUniformBlockBinding(s_progs[SLR_PROG_PTEX], blk, 1);
        blk = p_glGetUniformBlockIndex(s_progs[SLR_PROG_PHONG_FLAT], "LightBlock");
        if (blk != 0xFFFFFFFFu) p_glUniformBlockBinding(s_progs[SLR_PROG_PHONG_FLAT], blk, 1);
        blk = p_glGetUniformBlockIndex(s_progs[SLR_PROG_PHONG_TEX], "LightBlock");
        if (blk != 0xFFFFFFFFu) p_glUniformBlockBinding(s_progs[SLR_PROG_PHONG_TEX], blk, 1);
        for (i = 0; i < SLR_GEN_EFFECT_COUNT * 2; i++)
        {
            blk = p_glGetUniformBlockIndex(s_progs[SLR_PROG_GEN_BASE + i], "LightBlock");
            if (blk != 0xFFFFFFFFu)
                p_glUniformBlockBinding(s_progs[SLR_PROG_GEN_BASE + i], blk, 1);
        }
        p_glGenBuffers(1, &s_ubo_light);
        p_glBindBuffer(GL_UNIFORM_BUFFER, s_ubo_light);
        p_glBufferData(GL_UNIFORM_BUFFER, (GLsizeiptr)sizeof(SlrLightBlock), NULL, GL_DYNAMIC_DRAW);
        p_glBindBufferBase(GL_UNIFORM_BUFFER, 1, s_ubo_light);
        p_glBindBuffer(GL_UNIFORM_BUFFER, 0);
    }

    /* 静态网格（pos2 + uv2，stride 16B）*/
    {
        static const float tri[] = {
            -0.5f, -0.35f, 0.0f, 0.0f,
             0.5f, -0.35f, 1.0f, 0.0f,
             0.0f,  0.65f, 0.5f, 1.0f,
        };
        static const float quad[] = {
            -0.5f, -0.5f, 0.0f, 0.0f,
             0.5f, -0.5f, 1.0f, 0.0f,
             0.5f,  0.5f, 1.0f, 1.0f,
            -0.5f, -0.5f, 0.0f, 0.0f,
             0.5f,  0.5f, 1.0f, 1.0f,
            -0.5f,  0.5f, 0.0f, 1.0f,
        };
        static const float fs_tri[] = {
            -1.0f, -1.0f, 0.0f, 0.0f,
             3.0f, -1.0f, 2.0f, 0.0f,
            -1.0f,  3.0f, 0.0f, 2.0f,
        };
        static const float ctx_tri[] = {
            -0.8f, -0.6f, 0.0f, 0.0f,
             0.8f, -0.6f, 1.0f, 0.0f,
             0.0f,  0.9f, 0.5f, 1.0f,
        };
        const float* datas[4] = { tri, quad, fs_tri, ctx_tri };
        const int   counts[4] = { 3, 6, 3, 3 };
        for (i = 0; i < 4; i++)
        {
            p_glGenVertexArrays(1, &s_meshes[i].vao);
            p_glGenBuffers(1, &s_meshes[i].vbo);
            p_glBindVertexArray(s_meshes[i].vao);
            p_glBindBuffer(GL_ARRAY_BUFFER, s_meshes[i].vbo);
            p_glBufferData(GL_ARRAY_BUFFER, (GLsizeiptr)(counts[i] * 16), datas[i], GL_STATIC_DRAW);
            p_glEnableVertexAttribArray(0);
            p_glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 16, (const void*)0);
            p_glEnableVertexAttribArray(1);
            p_glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, 16, (const void*)8);
            p_glBindVertexArray(0);
            s_meshes[i].count = counts[i];
        }
    }
    return 1;
}

static void gl_free_shared(void)
{
    int i;
    for (i = 0; i < SLR_PROG_COUNT; i++)
        if (s_progs[i]) p_glDeleteProgram(s_progs[i]);
    memset(s_progs, 0, sizeof(s_progs));
    if (s_prog_taa) p_glDeleteProgram(s_prog_taa);
    s_prog_taa = 0;
    if (s_prog_mb) p_glDeleteProgram(s_prog_mb);
    s_prog_mb = 0;
    for (i = 0; i < 4; i++)
    {
        if (s_meshes[i].vao) p_glDeleteVertexArrays(1, &s_meshes[i].vao);
        if (s_meshes[i].vbo) p_glDeleteBuffers(1, &s_meshes[i].vbo);
    }
    memset(s_meshes, 0, sizeof(s_meshes));
    for (i = 0; i < SLR_CUSTOM_MESHES; i++)
    {
        if (s_custom[i].vao) p_glDeleteVertexArrays(1, &s_custom[i].vao);
        if (s_custom[i].vbo) p_glDeleteBuffers(1, &s_custom[i].vbo);
    }
    memset(s_custom, 0, sizeof(s_custom));
    /* 描述符槽表清空（纹理已先销毁，防悬空纹理名）*/
    memset(s_desc_tex, 0, sizeof(s_desc_tex));
    if (s_ubo) p_glDeleteBuffers(1, &s_ubo);
    s_ubo = 0;
    if (s_ubo_light) p_glDeleteBuffers(1, &s_ubo_light);
    s_ubo_light = 0;
    if (s_ubo_prev) p_glDeleteBuffers(1, &s_ubo_prev);
    s_ubo_prev = 0;
}

/* ===================================================================== */
/* 渲染目标 / 纹理                                                         */
/* ===================================================================== */
static SlrRhiTarget* gl_target_create(int w, int h, int with_depth)
{
    SlrRhiTarget* t = (SlrRhiTarget*)malloc(sizeof(SlrRhiTarget));
    GLenum st;
    if (!t) { set_error(SLR_E_MEMORY); return NULL; }
    t->w = w; t->h = h; t->fbo = 0; t->tex = 0; t->rb = 0; t->depth_tex = 0;
    p_glGenFramebuffers(1, &t->fbo);
    p_glGenTextures(1, &t->tex);
    p_glBindTexture(GL_TEXTURE_2D, t->tex);
    p_glTexImage2D(GL_TEXTURE_2D, 0, (GLint)GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    p_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, (GLint)GL_LINEAR);
    p_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, (GLint)GL_LINEAR);
    p_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, (GLint)GL_CLAMP_TO_EDGE);
    p_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, (GLint)GL_CLAMP_TO_EDGE);
    p_glBindFramebuffer(GL_FRAMEBUFFER, t->fbo);
    p_glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, t->tex, 0);
    if (with_depth)
    {
        p_glGenRenderbuffers(1, &t->rb);
        p_glBindRenderbuffer(GL_RENDERBUFFER, t->rb);
        p_glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH_COMPONENT24, w, h);
        p_glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, t->rb);
    }
    st = p_glCheckFramebufferStatus(GL_FRAMEBUFFER);
    p_glBindFramebuffer(GL_FRAMEBUFFER, 0);
    if (st != GL_FRAMEBUFFER_COMPLETE)
    {
        p_glDeleteFramebuffers(1, &t->fbo);
        p_glDeleteTextures(1, &t->tex);
        if (t->rb) p_glDeleteRenderbuffers(1, &t->rb);
        free(t);
        set_error(SLR_E_FBO);
        return NULL;
    }
    return t;
}

static void gl_target_destroy(SlrRhiTarget* t)
{
    if (!t) return;
    p_glDeleteFramebuffers(1, &t->fbo);
    p_glDeleteTextures(1, &t->tex);
    if (t->rb) p_glDeleteRenderbuffers(1, &t->rb);
    if (t->depth_tex) p_glDeleteTextures(1, &t->depth_tex);
    free(t);
}

/* v3.6 MSAA 多采样目标：颜色 = 多采样纹理（GL_TEXTURE_2D_MULTISAMPLE，
 * fixed-sample），深度 = 多采样 renderbuffer。多采样纹理不能配采样器
 * 参数（无 MIN/MAG filter）——采样消费一律走 resolve 后的单采样目标。 */
static SlrRhiTarget* gl_target_create_ms(int w, int h, int samples)
{
    SlrRhiTarget* t = (SlrRhiTarget*)malloc(sizeof(SlrRhiTarget));
    GLenum st;
    if (!t) { set_error(SLR_E_MEMORY); return NULL; }
    t->w = w; t->h = h; t->fbo = 0; t->tex = 0; t->rb = 0; t->depth_tex = 0;
    t->samples = samples;
    p_glGenFramebuffers(1, &t->fbo);
    p_glGenTextures(1, &t->tex);
    p_glBindTexture(GL_TEXTURE_2D_MULTISAMPLE, t->tex);
    p_glTexImage2DMultisample(GL_TEXTURE_2D_MULTISAMPLE, samples, (GLint)GL_RGBA8,
                              w, h, GL_TRUE);
    p_glBindFramebuffer(GL_FRAMEBUFFER, t->fbo);
    p_glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
                             GL_TEXTURE_2D_MULTISAMPLE, t->tex, 0);
    p_glGenRenderbuffers(1, &t->rb);
    p_glBindRenderbuffer(GL_RENDERBUFFER, t->rb);
    p_glRenderbufferStorageMultisample(GL_RENDERBUFFER, samples,
                                       GL_DEPTH_COMPONENT24, w, h);
    p_glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, t->rb);
    st = p_glCheckFramebufferStatus(GL_FRAMEBUFFER);
    p_glBindFramebuffer(GL_FRAMEBUFFER, 0);
    p_glBindTexture(GL_TEXTURE_2D_MULTISAMPLE, 0);
    if (st != GL_FRAMEBUFFER_COMPLETE)
    {
        p_glDeleteFramebuffers(1, &t->fbo);
        p_glDeleteTextures(1, &t->tex);
        p_glDeleteRenderbuffers(1, &t->rb);
        free(t);
        set_error(SLR_E_FBO);
        return NULL;
    }
    return t;
}

/* v3.6 MSAA resolve：src（多采样 FBO）-> dst（单采样 FBO）颜色 blit。
 * 深度不 resolve（2D 管线深度只用于序约定，后处理消费单采样颜色）。 */
static void gl_target_resolve(SlrRhiTarget* dst, SlrRhiTarget* src, int w, int h)
{
    (void)w; (void)h;
    p_glBindFramebuffer(GL_READ_FRAMEBUFFER, src->fbo);
    p_glBindFramebuffer(GL_DRAW_FRAMEBUFFER, dst->fbo);
    p_glDisable(GL_SCISSOR_TEST);
    p_glBlitFramebuffer(0, 0, src->w, src->h, 0, 0, dst->w, dst->h,
                        GL_COLOR_BUFFER_BIT, GL_NEAREST);
    p_glBindFramebuffer(GL_READ_FRAMEBUFFER, 0);
    p_glBindFramebuffer(GL_DRAW_FRAMEBUFFER, 0);
}

/* v3.6 MotionVectors：PerDrawPrev 帧级块整块上传（UBO 绑定点 2 常驻）*/
static void gl_upload_perdraw_prev(const void* data, int bytes)
{
    p_glBindBufferBase(GL_UNIFORM_BUFFER, 2, s_ubo_prev);
    p_glBufferSubData(GL_UNIFORM_BUFFER, 0, (GLsizeiptr)bytes, data);
    p_glBindBuffer(GL_UNIFORM_BUFFER, 0);
}

/* ---- N2a shadow map：depth-only FBO + 可采样深度纹理 ----------------
 * 无颜色 attachment（glDrawBuffers(GL_NONE)）；深度 = GL_DEPTH_COMPONENT24
 * 纹理（NEAREST，无 compare mode —— shader 手动 PCF 2x2）。GL 3.3 core
 * depth texture 采样合法（r 分量 = 深度值 [0,1]）。 */
static SlrRhiTarget* gl_shadow_target_create(int w, int h)
{
    SlrRhiTarget* t = (SlrRhiTarget*)malloc(sizeof(SlrRhiTarget));
    GLenum st, none = (GLenum)GL_NONE;
    if (!t) { set_error(SLR_E_MEMORY); return NULL; }
    t->w = w; t->h = h; t->fbo = 0; t->tex = 0; t->rb = 0; t->depth_tex = 0;
    p_glGenFramebuffers(1, &t->fbo);
    p_glGenTextures(1, &t->depth_tex);
    p_glBindTexture(GL_TEXTURE_2D, t->depth_tex);
    p_glTexImage2D(GL_TEXTURE_2D, 0, (GLint)GL_DEPTH_COMPONENT24, w, h, 0,
                   GL_DEPTH_COMPONENT, GL_UNSIGNED_INT, NULL);
    p_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, (GLint)GL_NEAREST);
    p_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, (GLint)GL_NEAREST);
    p_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, (GLint)GL_CLAMP_TO_EDGE);
    p_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, (GLint)GL_CLAMP_TO_EDGE);
    p_glBindFramebuffer(GL_FRAMEBUFFER, t->fbo);
    p_glFramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D,
                             t->depth_tex, 0);
    p_glDrawBuffers(1, &none);   /* 无颜色输出：片元只写深度 */
    st = p_glCheckFramebufferStatus(GL_FRAMEBUFFER);
    p_glBindFramebuffer(GL_FRAMEBUFFER, 0);
    if (st != GL_FRAMEBUFFER_COMPLETE)
    {
        p_glDeleteFramebuffers(1, &t->fbo);
        p_glDeleteTextures(1, &t->depth_tex);
        free(t);
        set_error(SLR_E_FBO);
        return NULL;
    }
    return t;
}

static void gl_shadow_target_destroy(SlrRhiTarget* t)
{
    gl_target_destroy(t);   /* depth_tex 走同一条销毁路径 */
}

/* shadow pass 开始：绑深度 FBO + 清深度 + 关颜色写 + 不透明深度态。
 * begin_scene 会重置颜色掩码/深度态（主渲染恢复点）。 */
static void gl_shadow_begin(SlrRhiTarget* t, int w, int h)
{
    (void)t;
    s_shadow_pass = 1;   /* N2a：set_state(0) 窗口内保持深度写入（见声明处注释）*/
    p_glBindFramebuffer(GL_FRAMEBUFFER, t->fbo);
    p_glViewport(0, 0, w, h);
    p_glDepthMask(GL_TRUE);
    p_glColorMask(GL_FALSE, GL_FALSE, GL_FALSE, GL_FALSE);
    p_glClearDepth(1.0);
    p_glClear(GL_DEPTH_BUFFER_BIT);
    p_glDisable(GL_BLEND);
    p_glEnable(GL_DEPTH_TEST);
    p_glDepthFunc(GL_LESS);
    p_glDisable(GL_SCISSOR_TEST);
}

/* 深度纹理绑 TEXTURE2（gen 着色器 uShadowTex 单元 2；与 desc_bind_tex
 * 的 TEXTURE1 不冲突），帧一次；shadow 目标为 NULL 时解绑。 */
static void gl_shadow_bind_depth(SlrRhiTarget* t)
{
    p_glActiveTexture(GL_TEXTURE2);
    p_glBindTexture(GL_TEXTURE_2D, t ? t->depth_tex : 0);
}

/* rgba 首行 = 图像底部（sl_texture.c 已统一翻转），GL 原样入显存 */
static void* gl_texture_create(int w, int h, const unsigned char* rgba)
{
    GLuint t = 0;
    p_glGenTextures(1, &t);
    p_glBindTexture(GL_TEXTURE_2D, t);
    p_glTexImage2D(GL_TEXTURE_2D, 0, (GLint)GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, rgba);
    p_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, (GLint)GL_LINEAR);
    p_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, (GLint)GL_LINEAR);
    p_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, (GLint)GL_CLAMP_TO_EDGE);
    p_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, (GLint)GL_CLAMP_TO_EDGE);
    p_glBindTexture(GL_TEXTURE_2D, 0);
    return (void*)(intptr_t)t;
}

static void gl_texture_destroy(void* tex)
{
    GLuint t = (GLuint)(intptr_t)tex;
    if (t) p_glDeleteTextures(1, &t);
}

/* cubemap：faces6 = 6 面 RGBA8 bottom-up 连续块（注册表层已逐面翻行；
 * 本层按 GL 面序 +X,-X,+Y,-Y,+Z,-Z 原样上传）。SEAMLESS 关（GLES 无），
 * FILTER LINEAR + CLAMP_TO_EDGE（cube 必须集束 wrap） */
static void* gl_texture_create_cube(int w, int h, const unsigned char* faces6)
{
    GLuint t = 0;
    int face;
    p_glGenTextures(1, &t);
    p_glBindTexture(GL_TEXTURE_CUBE_MAP, t);
    for (face = 0; face < 6; ++face)
    {
        const unsigned char* f = faces6 + (size_t)face * (size_t)w * (size_t)h * 4;
        p_glTexImage2D(GL_TEXTURE_CUBE_MAP_POSITIVE_X + face, 0, (GLint)GL_RGBA8,
                       w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, f);
    }
    p_glTexParameteri(GL_TEXTURE_CUBE_MAP, GL_TEXTURE_MIN_FILTER, (GLint)GL_LINEAR);
    p_glTexParameteri(GL_TEXTURE_CUBE_MAP, GL_TEXTURE_MAG_FILTER, (GLint)GL_LINEAR);
    p_glTexParameteri(GL_TEXTURE_CUBE_MAP, GL_TEXTURE_WRAP_S, (GLint)GL_CLAMP_TO_EDGE);
    p_glTexParameteri(GL_TEXTURE_CUBE_MAP, GL_TEXTURE_WRAP_T, (GLint)GL_CLAMP_TO_EDGE);
    p_glTexParameteri(GL_TEXTURE_CUBE_MAP, GL_TEXTURE_WRAP_R, (GLint)GL_CLAMP_TO_EDGE);
    p_glBindTexture(GL_TEXTURE_2D, 0);
    return (void*)(intptr_t)t;
}

/* ===================================================================== */
/* 管线 pass                                                              */
/* ===================================================================== */
static void gl_begin_scene(SlrRhiTarget* t, int w, int h, const float* clear)
{
    s_shadow_pass = 0;   /* N2a：离开 shadow 窗口，主渲染恢复画宗算法状态 */
    p_glBindFramebuffer(GL_FRAMEBUFFER, t->fbo);
    p_glViewport(0, 0, w, h);
    /* DepthMask 必须先于清屏打开：glClear(DEPTH) 受深度写掩码限制，
     * 上一帧透明段（DepthMask=FALSE）会屏蔽本帧的深度清屏 */
    p_glDepthMask(GL_TRUE);
    /* N2a：shadow pass 关掉的 ColorMask 在此恢复（主渲染入口统一重置）*/
    p_glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
    p_glClearColor(clear[0], clear[1], clear[2], clear[3]);
    p_glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
    p_glDisable(GL_BLEND);
    p_glEnable(GL_DEPTH_TEST);
    p_glDepthFunc(GL_LESS);
    p_glDisable(GL_SCISSOR_TEST);
}

static void gl_camera_begin(SlrRhiTarget* t, int x, int y, int w, int h,
                            int target_h, int clear_flags, const float* clear)
{
    (void)target_h;   /* GL 视口原点即左下，无需换算 */
    s_shadow_pass = 0;   /* N2a：shadow pass 之后最先的写色入口，离开窗口 */
    p_glBindFramebuffer(GL_FRAMEBUFFER, t->fbo);
    /* N2a：shadow pass（阶段 4.5）关掉的 ColorMask 在此恢复——
     * camera_begin 每相机必调，是 shadow pass 之后最先的写色入口 */
    p_glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
    p_glViewport(x, y, w, h);
    /* scissor box = 相机矩形，整段保持开启：
     *   1) 局部清屏靠它（glClear 只受 scissor 限制）；
     *   2) 相机段绘制也裁剪到相机视口——与 D3D11 的 viewport 裁剪
     *      语义对齐（跨后端同效果的必要条件）。 */
    p_glEnable(GL_SCISSOR_TEST);
    p_glScissor(x, y, w, h);
    if (clear_flags & SLR_CLEAR_COLOR)
    {
        p_glClearColor(clear[0], clear[1], clear[2], clear[3]);
        p_glClear(GL_COLOR_BUFFER_BIT);
    }
    if (clear_flags & SLR_CLEAR_DEPTH)
    {
        p_glDepthMask(GL_TRUE);
        p_glClear(GL_DEPTH_BUFFER_BIT);
    }
}

static void gl_set_state(int transparent)
{
    if (transparent)
    {
        p_glEnable(GL_BLEND);
        p_glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
        p_glEnable(GL_DEPTH_TEST);
        p_glDepthFunc(GL_LESS);
        p_glDepthMask(GL_FALSE);
    }
    else
    {
        p_glDisable(GL_BLEND);
        if (s_shadow_pass)
        {
            /* N2a shadow 深度 pass：深度必须写（D3D11/GLES 的 opaque
             * 深度态语义对齐）；画宗算法关深度只作用于主渲染窗口 */
            p_glEnable(GL_DEPTH_TEST);
            p_glDepthFunc(GL_LESS);
            p_glDepthMask(GL_TRUE);
        }
        else
        {
        /* 2026-11-19 根修：本引擎 ortho 管线的投影 z 行为 (0,0,-1,0) 且
         * 顶点 z 恒为 0（bake 顶点无 z 分量、物体 z 在模型平移里但被顶
         * 点 z=0 归零）→ 所有物体 gl_Position.z=0、深度全同（0.5），
         * 深度测试下「先画者赢」其余全被 GL_LESS 剔除（蛇/食物/暗格消
         * 失的根因）。2D 画家算法设计下层级 = 绘制序，关闭深度测试。 */
        p_glDisable(GL_DEPTH_TEST);
        p_glDepthMask(GL_FALSE);
        }
    }
}

static void gl_upload_perdraw(const void* data, int bytes)
{
    p_glBindBufferBase(GL_UNIFORM_BUFFER, 0, s_ubo);
    p_glBufferSubData(GL_UNIFORM_BUFFER, 0, (GLsizeiptr)bytes, data);
    p_glBindBuffer(GL_UNIFORM_BUFFER, 0);
}

/* 帧级光照块上传（LightBlock，绑定点 1；PFLAT/PTEX 消费）*/
static void gl_upload_lights(const void* data, int bytes)
{
    p_glBindBufferBase(GL_UNIFORM_BUFFER, 1, s_ubo_light);
    p_glBufferSubData(GL_UNIFORM_BUFFER, 0, (GLsizeiptr)bytes, data);
    p_glBindBuffer(GL_UNIFORM_BUFFER, 0);
}

/* ── 描述符表（纹理名槽表；GL 采样单元 t1 固定的镜像形态）─────────────
 * desc_write_tex 写槽（管线层帧级填充），desc_bind_tex 绑定到采样单元
 * t1——绑定与绘制分离，与 DX11 PSSetShaderResources / VK
 * vkCmdBindDescriptorSets 的描述符机制语义对齐。
 * 槽表声明于静态状态区（free_shared 前向引用）。 */
static int gl_desc_write_tex(int slot, void* tex)
{
    if (slot < 0 || slot >= SLR_DESC_TEX_SLOTS) return 0;
    s_desc_tex[slot] = (GLuint)(intptr_t)tex;
    return 1;
}

static void gl_desc_bind_tex(int slot)
{
    GLuint name = (slot >= 0 && slot < SLR_DESC_TEX_SLOTS) ? s_desc_tex[slot] : 0;
    p_glActiveTexture(GL_TEXTURE1);
    p_glBindTexture(GL_TEXTURE_2D, name);
}

static void gl_draw_item(int prog, int slot, int mesh, int instance_count)
{
    /* 程序绑定是本 pass 的职责（管线层只发 prog 槽位；
     * uniform 设置作用于当前绑定的程序，必须先 UseProgram）*/
    GlMesh* m;
    if (mesh >= 4 + SLR_CUSTOM_MESHES)
    {
        set_error(SLR_E_BAD_PARAM);
        return;
    }
    m = (mesh >= 4) ? &s_custom[mesh - 4] : &s_meshes[mesh];
    if (!m->vao || m->count <= 0)
    {
        set_error_detail(SLR_E_BAD_PARAM, "mesh not uploaded");
        return;
    }
    if (instance_count < 1) instance_count = 1;
    /* TEMP-DIAG: 每次绘制调用（棋盘排查；确认后移除） */
    if (slot < 0 || slot + instance_count > 64)
    {
        set_error_detail(SLR_E_BAD_PARAM, "instance slots exceed PerDraw bounds");
        return;
    }
    p_glUseProgram(s_progs[prog]);
    if (prog == SLR_PROG_PFLAT || prog == SLR_PROG_PTEX ||
        prog == SLR_PROG_PHONG_FLAT || prog == SLR_PROG_PHONG_TEX ||
        prog == SLR_PROG_MOTION ||
        prog >= SLR_PROG_GEN_BASE)
        p_glUniform1i(s_uni[prog].obj_index, slot);
    /* 纹理已由 desc_bind_tex 绑定到 t1（描述符槽），此处不碰资源。
     * 注意：不得在此重设采样器 uniform——FLAT 变体的 s_uni[].tex 未
     * 查询（=-1 语义但静态初始 0），误设会把 location 0（恰为
     * uObjIndex）覆盖成 1，所有物体颜色全变成 slot 1 的颜色
     * （2026-11-19 SnakeGame 棋盘变亮绿的根因）。 */
    p_glBindVertexArray(m->vao);
    if (instance_count > 1)
        p_glDrawArraysInstanced(GL_TRIANGLES, 0, m->count, instance_count);
    else
        p_glDrawArrays(GL_TRIANGLES, 0, m->count);
    p_glBindVertexArray(0);
}

/* 动态网格上传（三角形列表 pos2+uv2，stride 16B）：首传建 VAO/VBO，
 * 之后 glBufferData 整块重传（DYNAMIC_DRAW） */
static int gl_mesh_upload(int slot, const float* verts, int vert_count)
{
    GlMesh* m;
    if (slot < 0 || slot >= SLR_CUSTOM_MESHES || !verts ||
        vert_count <= 0 || vert_count > SLR_CUSTOM_MAX_VERTS)
    {
        set_error(SLR_E_BAD_PARAM);
        return 0;
    }
    m = &s_custom[slot];
    if (!m->vao)
    {
        p_glGenVertexArrays(1, &m->vao);
        p_glGenBuffers(1, &m->vbo);
        p_glBindVertexArray(m->vao);
        p_glBindBuffer(GL_ARRAY_BUFFER, m->vbo);
        p_glEnableVertexAttribArray(0);
        p_glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 16, (const void*)0);
        p_glEnableVertexAttribArray(1);
        p_glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, 16, (const void*)8);
        p_glBindVertexArray(0);
    }
    p_glBindBuffer(GL_ARRAY_BUFFER, m->vbo);
    p_glBufferData(GL_ARRAY_BUFFER, (GLsizeiptr)(vert_count * 16), verts, GL_DYNAMIC_DRAW);
    p_glBindBuffer(GL_ARRAY_BUFFER, 0);
    m->count = vert_count;
    return 1;
}

static void gl_post_process(SlrRhiTarget* dst, SlrRhiTarget* src, int w, int h,
                            const float* prm)
{
    int enabled = prm[0] > 0.5f ? 1 : 0;
    int fxaa = prm[13] > 0.5f ? 1 : 0;   /* v3.6：FXAA 独立于 color-adjustments */
    p_glDisable(GL_SCISSOR_TEST);   /* 全屏 pass 不受相机 scissor 限制 */
    p_glDisable(GL_DEPTH_TEST);
    p_glDisable(GL_BLEND);
    p_glBindFramebuffer(GL_FRAMEBUFFER, dst->fbo);
    p_glViewport(0, 0, w, h);
    if (enabled || fxaa)
    {
        p_glUseProgram(s_progs[SLR_PROG_POST]);
        /* prm 布局见 vm_sl_render.h set_post_params：[1]b [2]c [3]s [4]v
         * [5]vigSmooth [6]hue [7]grain [8]seed [9]tonemap [10..12]filter。
         * 仅 FXAA（enabled=0）时颜色链取中性值（b=1 c=1 s=1 v=0 ...
         * 恒等变换逐位不动像素，输出 = FXAA(src)）。 */
        if (enabled)
        {
            p_glUniform1f(s_uni[SLR_PROG_POST].bright, prm[1]);
            p_glUniform1f(s_uni[SLR_PROG_POST].contrast, prm[2]);
            p_glUniform1f(s_uni[SLR_PROG_POST].sat, prm[3]);
            p_glUniform1f(s_uni[SLR_PROG_POST].vig, prm[4]);
            p_glUniform1f(s_uni[SLR_PROG_POST].vigsm, prm[5]);
            p_glUniform1f(s_uni[SLR_PROG_POST].hue, prm[6]);
            p_glUniform1f(s_uni[SLR_PROG_POST].grain, prm[7]);
            p_glUniform1f(s_uni[SLR_PROG_POST].seed, prm[8]);
            p_glUniform1i(s_uni[SLR_PROG_POST].tmap, prm[9] > 0.5f ? 1 : 0);
            p_glUniform3f(s_uni[SLR_PROG_POST].filt, prm[10], prm[11], prm[12]);
        }
        else
        {
            p_glUniform1f(s_uni[SLR_PROG_POST].bright, 1.0f);
            p_glUniform1f(s_uni[SLR_PROG_POST].contrast, 1.0f);
            p_glUniform1f(s_uni[SLR_PROG_POST].sat, 1.0f);
            p_glUniform1f(s_uni[SLR_PROG_POST].vig, 0.0f);
            p_glUniform1f(s_uni[SLR_PROG_POST].vigsm, 1.0f);
            p_glUniform1f(s_uni[SLR_PROG_POST].hue, 0.0f);
            p_glUniform1f(s_uni[SLR_PROG_POST].grain, 0.0f);
            p_glUniform1f(s_uni[SLR_PROG_POST].seed, 0.0f);
            p_glUniform1i(s_uni[SLR_PROG_POST].tmap, 0);
            p_glUniform3f(s_uni[SLR_PROG_POST].filt, 1.0f, 1.0f, 1.0f);
        }
        /* v3.6 FXAA（prm 16 float 尾部追加）*/
        p_glUniform1i(s_uni[SLR_PROG_POST].fxaa_on, fxaa);
        p_glUniform1f(s_uni[SLR_PROG_POST].fxaa_span, prm[14]);
    }
    else
    {
        p_glUseProgram(s_progs[SLR_PROG_BLIT]);
    }
    p_glActiveTexture(GL_TEXTURE0);
    p_glBindTexture(GL_TEXTURE_2D, src->tex);
    p_glBindVertexArray(s_meshes[2].vao);
    p_glDrawArrays(GL_TRIANGLES, 0, s_meshes[2].count);
    p_glBindVertexArray(0);
    p_glUseProgram(0);
}

static void gl_blit(SlrRhiTarget* dst, SlrRhiTarget* src, int w, int h)
{
    p_glDisable(GL_SCISSOR_TEST);   /* 全屏 pass 不受相机 scissor 限制 */
    p_glDisable(GL_DEPTH_TEST);
    p_glDisable(GL_BLEND);
    p_glBindFramebuffer(GL_FRAMEBUFFER, dst->fbo);
    p_glViewport(0, 0, w, h);
    p_glUseProgram(s_progs[SLR_PROG_BLIT]);
    p_glActiveTexture(GL_TEXTURE0);
    p_glBindTexture(GL_TEXTURE_2D, src->tex);
    p_glBindVertexArray(s_meshes[2].vao);
    p_glDrawArrays(GL_TRIANGLES, 0, s_meshes[2].count);
    p_glBindVertexArray(0);
    p_glUseProgram(0);
}

/* v3.7 TAA resolve：cur/vel/hist 三纹理 -> dst（全屏三角）。
 * 纹理单元 0=cur 1=vel 2=hist；blend = 当前帧权重；reset 首帧跳过历史。 */
static void gl_taa_resolve(SlrRhiTarget* dst, SlrRhiTarget* cur,
                           SlrRhiTarget* vel, SlrRhiTarget* hist,
                           int w, int h, float blend, int reset)
{
    p_glDisable(GL_SCISSOR_TEST);
    p_glDisable(GL_DEPTH_TEST);
    p_glDisable(GL_BLEND);
    p_glBindFramebuffer(GL_FRAMEBUFFER, dst->fbo);
    p_glViewport(0, 0, w, h);
    p_glUseProgram(s_prog_taa);
    p_glUniform1f(s_uni_taa.blend, blend);
    p_glUniform1i(s_uni_taa.reset, reset ? 1 : 0);
    p_glUniform2f(s_uni_taa.texel, w > 0 ? 1.0f / (float)w : 0.0f,
                                   h > 0 ? 1.0f / (float)h : 0.0f);
    p_glActiveTexture(GL_TEXTURE0);
    p_glBindTexture(GL_TEXTURE_2D, cur->tex);
    p_glActiveTexture(GL_TEXTURE1);
    p_glBindTexture(GL_TEXTURE_2D, vel->tex);
    p_glActiveTexture(GL_TEXTURE2);
    p_glBindTexture(GL_TEXTURE_2D, reset ? cur->tex : hist->tex);
    p_glBindVertexArray(s_meshes[2].vao);
    p_glDrawArrays(GL_TRIANGLES, 0, s_meshes[2].count);
    p_glBindVertexArray(0);
    p_glUseProgram(0);
    p_glActiveTexture(GL_TEXTURE0);
}

/* v3.8 Motion Blur：src/vel -> dst（全屏三角），单元 0=src 1=vel */
static void gl_motion_blur(SlrRhiTarget* dst, SlrRhiTarget* src,
                           SlrRhiTarget* vel, int w, int h,
                           float scale, int samples)
{
    p_glDisable(GL_SCISSOR_TEST);
    p_glDisable(GL_DEPTH_TEST);
    p_glDisable(GL_BLEND);
    p_glBindFramebuffer(GL_FRAMEBUFFER, dst->fbo);
    p_glViewport(0, 0, w, h);
    p_glUseProgram(s_prog_mb);
    p_glUniform1f(s_uni_mb.scale, scale);
    p_glUniform1i(s_uni_mb.samples, samples < 4 ? 8 : (samples > 16 ? 16 : samples));
    p_glActiveTexture(GL_TEXTURE0);
    p_glBindTexture(GL_TEXTURE_2D, src->tex);
    p_glActiveTexture(GL_TEXTURE1);
    p_glBindTexture(GL_TEXTURE_2D, vel->tex);
    p_glBindVertexArray(s_meshes[2].vao);
    p_glDrawArrays(GL_TRIANGLES, 0, s_meshes[2].count);
    p_glBindVertexArray(0);
    p_glUseProgram(0);
    p_glActiveTexture(GL_TEXTURE0);
}

/* P6 渐变天空：在 camera_begin 之后调用——FBO/视口/scissor 已就位，
 * 只切状态 + program + draw；无深度写入（物体随后正常覆盖）。状态由
 * 调用点紧随的 set_state(0) 重置兜底 */
static void gl_draw_sky(const float* tb)
{
    p_glDisable(GL_DEPTH_TEST);
    p_glDepthMask(GL_FALSE);
    p_glDisable(GL_BLEND);
    p_glUseProgram(s_progs[SLR_PROG_SKY]);
    p_glUniform3f(s_uni[SLR_PROG_SKY].sky_top, tb[0], tb[1], tb[2]);
    p_glUniform3f(s_uni[SLR_PROG_SKY].sky_bottom, tb[3], tb[4], tb[5]);
    p_glBindVertexArray(s_meshes[2].vao);
    p_glDrawArrays(GL_TRIANGLES, 0, s_meshes[2].count);
    p_glBindVertexArray(0);
    p_glUseProgram(0);
    p_glDepthMask(GL_TRUE);
    p_glEnable(GL_DEPTH_TEST);
}

/* cubemap 天空（doc/13 §2.1 第二步）：tex = 后端 cube 纹理句柄
 * （slr_texture_create_cube 产物）。状态处理与渐变天空一致
 * （关深度/关混合，画完恢复）。cube 纹理走纹理单元 0。 */
static void gl_draw_sky_cube(void* tex, const float* cam11)
{
    p_glDisable(GL_DEPTH_TEST);
    p_glDepthMask(GL_FALSE);
    p_glDisable(GL_BLEND);
    p_glActiveTexture(GL_TEXTURE0);
    p_glBindTexture(GL_TEXTURE_CUBE_MAP, (GLuint)(intptr_t)tex);
    /* SKY_CUBE 程序懒创建（首次 draw 时在渲染上下文内编译链接——init 期
     * 创建的同源码程序不产出片段，差分实证 2026-11-17，根因登记
     * doc/13 §2.1）。sampler uCube → unit0；相机基向量 uniforms。 */
    if (g_sky_cube_prog == 0)
    {
        GLuint vs = p_glCreateShader(GL_VERTEX_SHADER);
        GLuint fs = p_glCreateShader(GL_FRAGMENT_SHADER);
        g_sky_cube_prog = p_glCreateProgram();
        p_glShaderSource(vs, 1, &VS_FULL, NULL);
        p_glCompileShader(vs);
        p_glShaderSource(fs, 1, &FS_SKY_CUBE, NULL);
        p_glCompileShader(fs);
        p_glAttachShader(g_sky_cube_prog, vs);
        p_glAttachShader(g_sky_cube_prog, fs);
        p_glLinkProgram(g_sky_cube_prog);
        p_glDeleteShader(vs);
        p_glDeleteShader(fs);
        p_glUseProgram(g_sky_cube_prog);
        p_glUniform1i(p_glGetUniformLocation(g_sky_cube_prog, "uCube"), 0);
        g_sky_uni_fwd   = p_glGetUniformLocation(g_sky_cube_prog, "uCamFwd");
        g_sky_uni_right = p_glGetUniformLocation(g_sky_cube_prog, "uCamRight");
        g_sky_uni_up    = p_glGetUniformLocation(g_sky_cube_prog, "uCamUp");
        g_sky_uni_tan   = p_glGetUniformLocation(g_sky_cube_prog, "uCamTan");
        p_glUniform3f(g_sky_uni_fwd, 0.0f, 0.0f, -1.0f);
        p_glUniform3f(g_sky_uni_right, 1.0f, 0.0f, 0.0f);
        p_glUniform3f(g_sky_uni_up, 0.0f, 1.0f, 0.0f);
        p_glUniform2f(g_sky_uni_tan, 1.0f, 1.0f);
        p_glUseProgram(0);
    }
    p_glUseProgram(g_sky_cube_prog);
    p_glUniform3f(g_sky_uni_fwd, cam11[0], cam11[1], cam11[2]);
    p_glUniform3f(g_sky_uni_right, cam11[3], cam11[4], cam11[5]);
    p_glUniform3f(g_sky_uni_up, cam11[6], cam11[7], cam11[8]);
    p_glUniform2f(g_sky_uni_tan, cam11[9], cam11[10]);
    p_glBindVertexArray(s_meshes[2].vao);
    p_glDrawArrays(GL_TRIANGLES, 0, s_meshes[2].count);
    p_glBindVertexArray(0);
    p_glBindTexture(GL_TEXTURE_CUBE_MAP, 0);
    p_glUseProgram(0);
    {
        unsigned char px[4];
        p_glReadPixels(10, 10, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, px);
        /* 诊断编码：20000 + r（画完立即读，绕开 printf 不可靠） */
        g_sky_draw_diag = 20000 + (int)px[0] + (int)p_glGetError();
    }
    p_glDepthMask(GL_TRUE);
    p_glEnable(GL_DEPTH_TEST);
}

/* 回读 + 行翻 top-down（glReadPixels 产出 bottom-up，原地交换行序）*/
static void gl_readback(SlrRhiTarget* t, int w, int h, int64_t dst_ptr)
{
    unsigned char* buf = (unsigned char*)(intptr_t)dst_ptr;
    int stride = w * 4, rows = h / 2, y;
    unsigned char* tmp;
    p_glBindFramebuffer(GL_FRAMEBUFFER, t->fbo);
    p_glViewport(0, 0, w, h);
    p_glReadPixels(0, 0, w, h, GL_RGBA, GL_UNSIGNED_BYTE, buf);
    tmp = (unsigned char*)malloc((size_t)stride);
    if (!tmp) return;
    for (y = 0; y < rows; y++)
    {
        int y2 = h - 1 - y;
        memcpy(tmp, buf + (size_t)y * stride, (size_t)stride);
        memcpy(buf + (size_t)y * stride, buf + (size_t)y2 * stride, (size_t)stride);
        memcpy(buf + (size_t)y2 * stride, tmp, (size_t)stride);
    }
    free(tmp);
    p_glBindFramebuffer(GL_FRAMEBUFFER, 0);
}

/* ===================================================================== */
/* v1 直连 pass                                                           */
/* ===================================================================== */
static void gl_v1_clear(SlrRhiTarget* t, int w, int h, const float* clear)
{
    p_glDisable(GL_SCISSOR_TEST);
    p_glBindFramebuffer(GL_FRAMEBUFFER, t->fbo);
    p_glViewport(0, 0, w, h);
    p_glClearColor(clear[0], clear[1], clear[2], clear[3]);
    p_glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
}

static void gl_v1_draw(SlrRhiTarget* t, int w, int h,
                       int prog, const float* mvp, const float* color, void* tex)
{
    p_glDisable(GL_SCISSOR_TEST);
    p_glBindFramebuffer(GL_FRAMEBUFFER, t->fbo);
    p_glViewport(0, 0, w, h);
    /* v1 直连为确定性行为：显式关混合/深度（与 D3D11 默认状态一致）*/
    p_glDisable(GL_BLEND);
    p_glDisable(GL_DEPTH_TEST);
    p_glDepthMask(GL_TRUE);
    p_glUseProgram(s_progs[prog]);
    if (prog == SLR_PROG_FLAT || prog == SLR_PROG_TEX)
    {
        p_glUniformMatrix4fv(s_uni[prog].mvp, 1, GL_FALSE, mvp);
        p_glUniform4f(s_uni[prog].color, color[0], color[1], color[2], color[3]);
    }
    if (tex)
    {
        p_glActiveTexture(GL_TEXTURE1);
        p_glBindTexture(GL_TEXTURE_2D, (GLuint)(intptr_t)tex);
    }
    p_glBindVertexArray(s_meshes[3].vao);
    p_glDrawArrays(GL_TRIANGLES, 0, s_meshes[3].count);
    p_glBindVertexArray(0);
    p_glUseProgram(0);
}

/* ===================================================================== */
/* WGL 初始化 / 符号解析                                                   */
/* ===================================================================== */
#if defined(_WIN32)
static FARPROC resolve_gl(const char* name)
{
    FARPROC f = pwglGetProcAddress(name);
    if (!f || f == (FARPROC)1 || f == (FARPROC)2 || f == (FARPROC)3 || f == (FARPROC)(intptr_t)-1)
        f = GetProcAddress(s_hgl, name);
    return f;
}
#elif defined(__APPLE__)
/* OpenGL.framework 直导出 GL 1.x..4.1 全部入口；RTLD_DEFAULT 按名解析，
 * 无需 wglGetProcAddress 式扩展通道。 */
static FARPROC resolve_gl(const char* name)
{
    return (FARPROC)dlsym(RTLD_DEFAULT, name);
}
#else
static FARPROC resolve_gl(const char* name)
{
    (void)name;
    return (FARPROC)0;
}
#endif

static int load_all_gl_procs(void)
{
    int missing = 0;
#define LOAD_GL(name) \
    do { \
        p_##name = (PFN_##name)resolve_gl(#name); \
        if (!p_##name) missing = 1; \
    } while (0)

    LOAD_GL(glGetError);
    LOAD_GL(glEnable);
    LOAD_GL(glDisable);
    LOAD_GL(glClearColor);
    LOAD_GL(glClear);
    LOAD_GL(glViewport);
    LOAD_GL(glScissor);
    LOAD_GL(glDepthMask);
    LOAD_GL(glDepthFunc);
    LOAD_GL(glBlendFunc);
    LOAD_GL(glGenVertexArrays);
    LOAD_GL(glBindVertexArray);
    LOAD_GL(glDeleteVertexArrays);
    LOAD_GL(glGenBuffers);
    LOAD_GL(glBindBuffer);
    LOAD_GL(glBufferData);
    LOAD_GL(glBufferSubData);
    LOAD_GL(glDeleteBuffers);
    LOAD_GL(glBindBufferBase);
    LOAD_GL(glEnableVertexAttribArray);
    LOAD_GL(glVertexAttribPointer);
    LOAD_GL(glCreateShader);
    LOAD_GL(glShaderSource);
    LOAD_GL(glCompileShader);
    LOAD_GL(glGetShaderiv);
    LOAD_GL(glGetShaderInfoLog);
    LOAD_GL(glDeleteShader);
    LOAD_GL(glCreateProgram);
    LOAD_GL(glAttachShader);
    LOAD_GL(glLinkProgram);
    LOAD_GL(glGetProgramiv);
    LOAD_GL(glGetProgramInfoLog);
    LOAD_GL(glGetUniformiv);
    LOAD_GL(glDeleteProgram);
    LOAD_GL(glUseProgram);
    LOAD_GL(glGetUniformLocation);
    LOAD_GL(glUniform1f);
    LOAD_GL(glUniform2f);
    LOAD_GL(glUniform3f);
    LOAD_GL(glUniform1i);
    LOAD_GL(glUniform4f);
    LOAD_GL(glUniformMatrix4fv);
    LOAD_GL(glGetUniformBlockIndex);
    LOAD_GL(glUniformBlockBinding);
    LOAD_GL(glGenTextures);
    LOAD_GL(glDeleteTextures);
    LOAD_GL(glBindTexture);
    LOAD_GL(glTexImage2D);
    LOAD_GL(glTexParameteri);
    LOAD_GL(glActiveTexture);
    LOAD_GL(glGenFramebuffers);
    LOAD_GL(glDeleteFramebuffers);
    LOAD_GL(glBindFramebuffer);
    LOAD_GL(glFramebufferTexture2D);
    LOAD_GL(glCheckFramebufferStatus);
    LOAD_GL(glGenRenderbuffers);
    LOAD_GL(glDeleteRenderbuffers);
    LOAD_GL(glBindRenderbuffer);
    LOAD_GL(glRenderbufferStorage);
    LOAD_GL(glFramebufferRenderbuffer);
    LOAD_GL(glReadPixels);
    LOAD_GL(glPixelStorei);
    LOAD_GL(glGetString);
    LOAD_GL(glDrawArrays);
    LOAD_GL(glDrawArraysInstanced);
    /* N2a shadow map */
    LOAD_GL(glColorMask);
    LOAD_GL(glClearDepth);
    LOAD_GL(glDrawBuffers);
    /* v3.6 MSAA（GL 桌面版；GLES 走多采样 renderbuffer 路径不加载
     * glTexImage2DMultisample——ES 3.0 无此符号，缺载不致命）*/
    LOAD_GL(glTexImage2DMultisample);
    LOAD_GL(glRenderbufferStorageMultisample);
    LOAD_GL(glBlitFramebuffer);
#undef LOAD_GL
    if (missing)
    {
        set_error_detail(SLR_E_GL_SYMBOL, "GL 3.3 core symbol missing");
        return 0;
    }
    return 1;
}

#if defined(_WIN32)
#define WGL_CONTEXT_MAJOR_VERSION_ARB  0x2091
#define WGL_CONTEXT_MINOR_VERSION_ARB  0x2092
#define WGL_CONTEXT_PROFILE_MASK_ARB   0x9126
#define WGL_CONTEXT_CORE_PROFILE_BIT_ARB 0x00000001
#define PFD_DRAW_TO_WINDOW 0x00000004
#define PFD_SUPPORT_OPENGL 0x00000020
#define PFD_DOUBLEBUFFER    0x00000001

static int gl_init(void)
{
    WNDCLASSA wc;
    PIXELFORMATDESCRIPTOR pfd;
    int pf;
    HGLRC dummy;
    int attribs[9];
    int guard;

    /* 1) opengl32.dll */
    s_hgl = LoadLibraryA("opengl32.dll");
    if (!s_hgl) { set_error(SLR_E_OPENGL_MISSING); return 0; }
    pwglCreateContext    = (PFN_wglCreateContext)GetProcAddress(s_hgl, "wglCreateContext");
    pwglMakeCurrent      = (PFN_wglMakeCurrent)GetProcAddress(s_hgl, "wglMakeCurrent");
    pwglDeleteContext    = (PFN_wglDeleteContext)GetProcAddress(s_hgl, "wglDeleteContext");
    pwglGetProcAddress   = (PFN_wglGetProcAddress)GetProcAddress(s_hgl, "wglGetProcAddress");
    if (!pwglCreateContext || !pwglMakeCurrent || !pwglDeleteContext || !pwglGetProcAddress)
    {
        set_error(SLR_E_OPENGL_MISSING);
        return 0;
    }

    /* 上次 init 半途失败的残留清理（保证可重入）*/
    if (s_hrc)
    {
        pwglMakeCurrent(NULL, NULL);
        pwglDeleteContext(s_hrc);
        s_hrc = NULL;
    }
    if (s_hwnd)
    {
        if (s_hdc) ReleaseDC(s_hwnd, s_hdc);
        DestroyWindow(s_hwnd);
        s_hwnd = NULL;
        s_hdc = NULL;
    }

    /* 2) 隐藏窗口 */
    memset(&wc, 0, sizeof(wc));
    wc.style = CS_OWNDC;
    wc.lpfnWndProc = DefWindowProcA;
    wc.hInstance = GetModuleHandleA(NULL);
    wc.lpszClassName = "SLR_HIDDEN_WND";
    if (!RegisterClassA(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS)
    {
        set_error(SLR_E_WINDOW);
        return 0;
    }
    s_hwnd = CreateWindowExA(0, "SLR_HIDDEN_WND", "sl_render", WS_OVERLAPPEDWINDOW,
                              CW_USEDEFAULT, CW_USEDEFAULT, 100, 100,
                              NULL, NULL, wc.hInstance, NULL);
    if (!s_hwnd) { set_error(SLR_E_WINDOW); return 0; }
    s_hdc = GetDC(s_hwnd);
    if (!s_hdc) { set_error(SLR_E_WINDOW); return 0; }

    /* 3) 像素格式 */
    memset(&pfd, 0, sizeof(pfd));
    pfd.nSize = sizeof(pfd);
    pfd.nVersion = 1;
    pfd.dwFlags = PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER;
    pfd.cColorBits = 32;
    pfd.cDepthBits = 24;
    pfd.cStencilBits = 8;
    pf = ChoosePixelFormat(s_hdc, &pfd);
    if (pf == 0 || !SetPixelFormat(s_hdc, pf, &pfd))
    {
        set_error(SLR_E_PIXEL_FORMAT);
        return 0;
    }

    /* 4) 传统上下文 → 取 ARB 扩展符号 → 3.3 core */
    dummy = pwglCreateContext(s_hdc);
    if (!dummy || !pwglMakeCurrent(s_hdc, dummy))
    {
        set_error(SLR_E_CONTEXT);
        return 0;
    }
    pwglCreateContextAttribsARB =
        (PFN_wglCreateContextAttribsARB)pwglGetProcAddress("wglCreateContextAttribsARB");
    if (!pwglCreateContextAttribsARB ||
        pwglCreateContextAttribsARB == (void*)1 || pwglCreateContextAttribsARB == (void*)2 ||
        pwglCreateContextAttribsARB == (void*)3 || pwglCreateContextAttribsARB == (void*)(intptr_t)-1)
    {
        pwglCreateContextAttribsARB = NULL;
    }
    if (pwglCreateContextAttribsARB)
    {
        attribs[0] = WGL_CONTEXT_MAJOR_VERSION_ARB; attribs[1] = 3;
        attribs[2] = WGL_CONTEXT_MINOR_VERSION_ARB; attribs[3] = 3;
        attribs[4] = WGL_CONTEXT_PROFILE_MASK_ARB;
        attribs[5] = WGL_CONTEXT_CORE_PROFILE_BIT_ARB;
        attribs[6] = 0;
        s_hrc = pwglCreateContextAttribsARB(s_hdc, NULL, attribs);
    }
    if (!s_hrc)
    {
        /* 回退：使用传统上下文（老 ICD 也常暴露所需符号）*/
        s_hrc = dummy;
        dummy = NULL;
    }
    if (!pwglMakeCurrent(s_hdc, s_hrc))
    {
        set_error(SLR_E_CONTEXT);
        return 0;
    }
    if (dummy) { pwglDeleteContext(dummy); dummy = NULL; }

    /* 5) GL 符号解析 */
    if (!load_all_gl_procs()) return 0;

    /* 6) 冲刷粘性 GL 错误 + 像素对齐 */
    guard = 0;
    while (p_glGetError() != GL_NO_ERROR && guard++ < 32) {}
    p_glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    p_glPixelStorei(GL_PACK_ALIGNMENT, 1);

    if (!s_lock_init)
    {
        InitializeCriticalSection(&s_lock);
        s_lock_init = 1;
    }
    return 1;
}

static void gl_shutdown(void)
{
    if (pwglMakeCurrent && s_hdc) pwglMakeCurrent(NULL, NULL);
    if (s_hrc && pwglDeleteContext) { pwglDeleteContext(s_hrc); s_hrc = NULL; }
    if (s_hwnd)
    {
        if (s_hdc) { ReleaseDC(s_hwnd, s_hdc); s_hdc = NULL; }
        DestroyWindow(s_hwnd);
        s_hwnd = NULL;
    }
    if (s_hgl) { FreeLibrary(s_hgl); s_hgl = NULL; }
    pwglCreateContext = NULL;
    pwglMakeCurrent = NULL;
    pwglDeleteContext = NULL;
    pwglCreateContextAttribsARB = NULL;
    pwglGetProcAddress = NULL;
    if (s_lock_init) { DeleteCriticalSection(&s_lock); s_lock_init = 0; }
}
#elif defined(__APPLE__)
/* ---- macOS CGL 离屏上下文（等价于 Win 隐藏窗口 + WGL core）---- */
static int gl_init(void)
{
    CGLPixelFormatAttribute attrs[] =
    {
        kCGLPFAOpenGLProfile,
        (CGLPixelFormatAttribute)kCGLOGLPVersion_GL4_Core,
        kCGLPFAColorSize,    (CGLPixelFormatAttribute)32,
        kCGLPFADepthSize,    (CGLPixelFormatAttribute)24,
        kCGLPFAStencilSize,  (CGLPixelFormatAttribute)8,
        (CGLPixelFormatAttribute)0
    };
    CGLPixelFormatObj pf = NULL;
    GLint npix = 0;
    CGLError err;
    int guard;

    if (s_cgl)
    {
        CGLSetCurrentContext(NULL);
        CGLDestroyContext(s_cgl);
        s_cgl = NULL;
    }
    err = CGLChoosePixelFormat(attrs, &pf, &npix);
    if (err != kCGLNoError || pf == NULL || npix == 0)
    {
        set_error_detail(SLR_E_PIXEL_FORMAT, "CGL choose pixel format failed");
        return 0;
    }
    err = CGLCreateContext(pf, NULL, &s_cgl);
    CGLReleasePixelFormat(pf);
    if (err != kCGLNoError || s_cgl == NULL)
    {
        s_cgl = NULL;
        set_error_detail(SLR_E_CONTEXT, "CGL create context failed");
        return 0;
    }
    if (CGLSetCurrentContext(s_cgl) != kCGLNoError)
    {
        CGLDestroyContext(s_cgl);
        s_cgl = NULL;
        set_error(SLR_E_CONTEXT_CURRENT);
        return 0;
    }

    /* GL 4.1 core 全部入口经 dlsym(RTLD_DEFAULT) 解析 */
    if (!load_all_gl_procs()) return 0;

    guard = 0;
    while (p_glGetError() != GL_NO_ERROR && guard++ < 32) {}
    p_glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    p_glPixelStorei(GL_PACK_ALIGNMENT, 1);

    if (!s_lock_init)
    {
        InitializeCriticalSection(&s_lock);
        s_lock_init = 1;
    }
    return 1;
}

static void gl_shutdown(void)
{
    if (s_cgl)
    {
        CGLSetCurrentContext(NULL);
        CGLDestroyContext(s_cgl);
        s_cgl = NULL;
    }
    if (s_lock_init) { DeleteCriticalSection(&s_lock); s_lock_init = 0; }
}
#else
static int gl_init(void)
{
    set_error(SLR_E_OPENGL_MISSING);
    return 0;
}
static void gl_shutdown(void) {}
#endif

static void gl_info(char* renderer, int rcap, char* version, int vcap)
{
    const char* s = (const char*)p_glGetString(GL_RENDERER);
    _snprintf(renderer, (size_t)rcap - 1, "%s", (s && s[0]) ? s : "unknown");
    renderer[rcap - 1] = 0;
    s = (const char*)p_glGetString(GL_VERSION);
    _snprintf(version, (size_t)vcap - 1, "%s", (s && s[0]) ? s : "unknown");
    version[vcap - 1] = 0;
}

#if defined(_WIN32)
static int gl_enter(void)
{
    EnterCriticalSection(&s_lock);
    if (!pwglMakeCurrent(s_hdc, s_hrc))
    {
        LeaveCriticalSection(&s_lock);
        set_error(SLR_E_CONTEXT_CURRENT);
        return 0;
    }
    return 1;
}

static void gl_exit(void) { LeaveCriticalSection(&s_lock); }

/* N3 线程亲和切换：async 启停窗口整体移交 context（无并发渲染；
 * enter 每次 MakeCurrent 幂等绑定当前线程，故主线程持绑常态成立）*/
static int gl_thread_acquire(void)
{
    return pwglMakeCurrent(s_hdc, s_hrc) ? 1 : 0;
}

static int gl_thread_release(void)
{
    return pwglMakeCurrent(NULL, NULL) ? 1 : 0;
}
#elif defined(__APPLE__)
/* CGL 上下文进程内单例；SL VM 单线程驱动，锁为 no-op 垫片。
 * 每次 enter 幂等重绑当前线程，语义与 Win 版一致。 */
static int gl_enter(void)
{
    if (!s_cgl || CGLSetCurrentContext(s_cgl) != kCGLNoError)
    {
        set_error(SLR_E_CONTEXT_CURRENT);
        return 0;
    }
    return 1;
}

static void gl_exit(void) {}

static int gl_thread_acquire(void)
{
    return (s_cgl && CGLSetCurrentContext(s_cgl) == kCGLNoError) ? 1 : 0;
}

static int gl_thread_release(void)
{
    return CGLSetCurrentContext(NULL) == kCGLNoError ? 1 : 0;
}
#else
static int gl_enter(void) { return 0; }
static void gl_exit(void) {}
static int gl_thread_acquire(void) { return 0; }
static int gl_thread_release(void) { return 0; }
#endif

/* ===================================================================== */
/* vtable                                                                 */
/* ===================================================================== */
static const SlrRhi s_rhi_gl =
{
    "gl",
    gl_init,
    gl_shutdown,
    gl_info,
    gl_enter,
    gl_exit,
    gl_make_shared,
    gl_free_shared,
    gl_target_create,
    gl_target_destroy,
    gl_texture_create,
    gl_texture_destroy,
    gl_mesh_upload,
    gl_begin_scene,
    gl_camera_begin,
    gl_set_state,
    gl_upload_perdraw,
    gl_draw_item,
    gl_post_process,
    gl_blit,
    gl_draw_sky,
    gl_readback,
    gl_v1_clear,
    gl_v1_draw,
    gl_desc_write_tex,
    gl_desc_bind_tex,
    gl_upload_lights,
    /* N2a shadow map（深度专用目标）*/
    gl_shadow_target_create,
    gl_shadow_target_destroy,
    gl_shadow_begin,
    gl_shadow_bind_depth,
    /* N3 线程亲和（context 移交）*/
    gl_thread_acquire,
    gl_thread_release,
    /* doc/13 §2.1 cubemap（GL 后端）*/
    gl_texture_create_cube,
    gl_draw_sky_cube,
    /* v3.6 AA + MotionVectors（GL：多采样纹理 + glBlitFramebuffer resolve
     * + PerDrawPrev UBO；FXAA 在 FS_POST 运行期字符串）*/
    gl_target_create_ms,
    gl_target_resolve,
    gl_upload_perdraw_prev,
    /* v3.7 TAA：独立 FS_TAA 程序 + history ping-pong 消费 */
    gl_taa_resolve,
    /* v3.8 Motion Blur：独立 FS_MB 程序 + 速度图消费 */
    gl_motion_blur,
};

const SlrRhi* slr_rhi_gl(void) { return &s_rhi_gl; }
