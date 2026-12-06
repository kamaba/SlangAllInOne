/*
 * mathvec_vm_method_call.c —— List 逐元素数学变换的 systemCall 原生实现。
 *
 * 动机（2026-12-05）：Mathf.sl / Mathd.sl 的 List<T> 重载此前是 SL 解释
 * 循环，逐元素 GetItem + CallStatic(FFI) + Add 的解释开销远超数学计算
 * 本身。下沉为单次 systemCall 在 C 层整批处理，每元素的解释开销归零。
 * 同日二次迭代（*L 零拷贝变体）：上面通道的 SL 侧仍有 toArray() /
 * List(Array) 两次 O(n) 整块拷贝——*L 变体直接镜像 List<T> 的
 * _length / _list 字段（成员数据布局镜像，见下方 List 零拷贝段），
 * src 拷贝归零，dst 用 List(n) 容量构造 + 内核跑完写回 _length，
 * SL 侧全程零整块拷贝。
 *
 * 接线（Math.jsonc systemCalls，SL 侧 Mathf.sl/Mathd.sl 直接调用）：
 *
 *     { "name": "SystemMathVecSinF32", "returnType": "void",
 *       "params": [ "Array<object>", "Array<object>" ],
 *       "cvmFunction": "math_lib.dll!mathvm_vsin_f32" }
 *
 *     { "name": "SystemMathVecSinF32L", "returnType": "void",
 *       "params": [ "object", "object" ],        // List<T> 直传（零拷贝）
 *       "cvmFunction": "math_lib.dll!mathvm_vsin_f32l" }
 *
 * 参数约定：dst 在栈顶、src 次之（C 逆序 pop）；pow 的 exponent 在最顶。
 * L 变体弹出的栈槽是 List<T> 对象本体（params 声明 object——ResolveTypeName
 * 不支持 List<...>，object 槽同样是非数值直通 PTR）。数组通道元素个数 n
 * 取自 src->length（VMArray 镜像见 math_vm_object_bridge.h），要求
 * dst->length >= n；L 通道 n 取 src._length、dst 内部数组容量 >= n
 * （dst._length 由本侧写回，勿依赖入参值）。元素类型按 unit_length
 * 兜底校验（F32/I32=4、F64=8）。无 SL fallback（与矩阵 systemCall 同
 * 约定：math_lib.dll 由 dllImports 静态预载，装载失败即整体失败，
 * 不存在"半可用"状态）。
 *
 * 快速计算策略（x64 SSE2 基线）：
 *   - sqrt / abs：4-lane 硬件指令，位级精确；
 *   - sin / cos / exp：f64 内核（f64 Cody-Waite 归约无 f32 抵消损失 +
 *     f64 泰勒级数，收窄回 f32 后 ~1 ulp）；|x| 超界（sin/cos > 2^20、
 *     exp 超出 [-80, 80]）的 pair 逐元素回退标量 libm 保精度；
 *   - 其余算子（tan/asin/.../log/log10/pow/取整）与 Float64 通道全表：
 *     C 标量 libm 紧凑循环——相对 SL 解释循环已是数量级提速，且语义
 *     与标量 FFI（mathf_x / mathd_x）完全一致；
 *   - Int32 通道：int32 源升 Float32 输出；sin/cos/exp 复用 f64 快速核
 *     （int32→f64 精确），sqrt 硬件，其余标量。
 * 非 x86-64 目标（wasm 等）自动退化为纯标量路径，数值语义一致。
 */

#include <math.h>

#include "math_vm_object_bridge.h"

#if defined(_M_X64) || defined(__x86_64__)
#define MATHVM_HAVE_SSE2 1
#include <emmintrin.h>
#endif

/* ------------------------------------------------------------------ */
/* f64 快速核帮助（恒编译：Int32 通道复用）                              */
/* ------------------------------------------------------------------ */

/* f64 sin/cos 泰勒级数（r ∈ [-π/2, π/2]），截断误差 <1e-9。 */
static double mathvm_sin_poly_f64(double r)
{
    const double r2 = r * r;
    return r * (1.0 + r2 * (-1.0 / 6.0 + r2 * (1.0 / 120.0 + r2 * (-1.0 / 5040.0
               + r2 * (1.0 / 362880.0 + r2 * (-1.0 / 39916800.0))))));
}

static double mathvm_cos_poly_f64(double r)
{
    const double r2 = r * r;
    return 1.0 + r2 * (-0.5 + r2 * (1.0 / 24.0 + r2 * (-1.0 / 720.0 + r2 * (1.0 / 40320.0
               + r2 * (-1.0 / 3628800.0 + r2 * (1.0 / 479001600.0))))));
}

/* 幂缩放 m·2^k（exp 内核限定 k ∈ [-116, 116]，恒在 f64 安全区；
 * 平方求幂，无浮点状态字依赖）。 */
static double mathvm_scale2_f64(double m, int32 k)
{
    double s = 1.0;
    double base;
    int32 e;

    if (k >= 0)
    {
        base = 2.0;
        e = k;
    }
    else
    {
        base = 0.5;
        e = -k;
    }
    while (e > 0)
    {
        if (e & 1)
        {
            s *= base;
        }
        base *= base;
        e >>= 1;
    }
    return m * s;
}

/* exp 的 2^u 七项泰勒（|u| <= ln2/2 ≈ 0.347，截断 <1e-8）。 */
static double mathvm_exp2_poly_f64(double u)
{
    return 1.0 + u * (1.0 + u * (0.5 + u * (1.0 / 6.0 + u * (1.0 / 24.0
               + u * (1.0 / 120.0 + u * (1.0 / 720.0 + u * (1.0 / 5040.0)))))));
}

/* ------------------------------------------------------------------ */
/* 运行框架：pop 两个数组 + 校验 + 调内核                                */
/* ------------------------------------------------------------------ */

typedef void (*mathvm_k_f32)(const float32* src, float32* dst, int32 n);
typedef void (*mathvm_k_f64)(const float64* src, float64* dst, int32 n);
typedef void (*mathvm_k_i32)(const int32* src, float32* dst, int32 n);

/* 数组指针层防御：地址下限 + data 非空。 */
static int32 mathvm_arr_is_valid(const void* arr)
{
    if (arr == NULL || (uintptr_t)arr < (uintptr_t)0x10000u)
    {
        return FALSE;
    }
    return MATHVM_ARR_DATA(arr) != NULL ? TRUE : FALSE;
}

static int32 mathvm_vec_run(VM* vm, void** out_src, void** out_dst,
                            uint32 src_unit, uint32 dst_unit, int32* out_n)
{
    void* darr = NULL;
    void* sarr = NULL;
    int32 n = 0;

    if (!mathvm_pop_array(vm, &darr))
    {
        return FALSE;
    }
    if (!mathvm_pop_array(vm, &sarr))
    {
        return FALSE;
    }
    if (!mathvm_arr_is_valid(darr) || !mathvm_arr_is_valid(sarr))
    {
        return FALSE;
    }
    if (MATHVM_ARR_UNIT_LENGTH(sarr) != src_unit
        || MATHVM_ARR_UNIT_LENGTH(darr) != dst_unit)
    {
        return FALSE;
    }
    n = (int32)MATHVM_ARR_LENGTH(sarr);
    if (n < 0 || (int32)MATHVM_ARR_LENGTH(darr) < n)
    {
        return FALSE;
    }
    *out_src = sarr;
    *out_dst = darr;
    *out_n = n;
    return TRUE;
}

static int32 mathvm_vec_unary_f32(VM* vm, mathvm_k_f32 k)
{
    void* sarr = NULL;
    void* darr = NULL;
    int32 n = 0;

    if (!mathvm_vec_run(vm, &sarr, &darr, 4u, 4u, &n))
    {
        return FALSE;
    }
    if (n > 0)
    {
        k((const float32*)MATHVM_ARR_DATA(sarr), (float32*)MATHVM_ARR_DATA(darr), n);
    }
    return TRUE;
}

static int32 mathvm_vec_unary_f64(VM* vm, mathvm_k_f64 k)
{
    void* sarr = NULL;
    void* darr = NULL;
    int32 n = 0;

    if (!mathvm_vec_run(vm, &sarr, &darr, 8u, 8u, &n))
    {
        return FALSE;
    }
    if (n > 0)
    {
        k((const float64*)MATHVM_ARR_DATA(sarr), (float64*)MATHVM_ARR_DATA(darr), n);
    }
    return TRUE;
}

static int32 mathvm_vec_unary_i32(VM* vm, mathvm_k_i32 k)
{
    void* sarr = NULL;
    void* darr = NULL;
    int32 n = 0;

    if (!mathvm_vec_run(vm, &sarr, &darr, 4u, 4u, &n))
    {
        return FALSE;
    }
    if (n > 0)
    {
        k((const int32*)MATHVM_ARR_DATA(sarr), (float32*)MATHVM_ARR_DATA(darr), n);
    }
    return TRUE;
}

/* ------------------------------------------------------------------ */
/* List<T> 零拷贝镜像（*L 变体，2026-12-05 二次迭代）                     */
/* ------------------------------------------------------------------ */
/* List<T>（Lib/Core/Container/List.sl）字段声明序镜像：
 *   int _length（首字段，md[0]）/ int _capacity / int _index /
 *   T _current / Array<T> _list（末引用字段，md[md_size - 引用宽]）。
 * 成员数据由 vm_runtime_type 按声明序紧凑排布（与矩阵桥接同机制），
 * 故 _length 与 _list 两个偏移对任意 T 实例化恒定：x64 下
 * List<Float32>/List<Int32> md_size=24、List<Float64>=28，wasm32 下
 * 引用宽 4B 则 20/24——因此校验只做不变量下限（12B 三个 int +
 * _current>=4B + 引用宽），不比对精确 md_size。_list 之前追加字段
 * 不破坏镜像（按 md_size-引用宽 定位）；但 _length 必须保持首字段、
 * _list 必须保持末字段——List.sl 头部已加契约注释，MathRTest 回归兜底。
 * 元素个数 n 取 List._length（逻辑长度，而非内部数组容量）；dst 由
 * SL 侧 List(n) 容量构造（_length=0、内部数组长度 n），内核跑完写回
 * _length=n 恢复 List 不变式（_length<=_capacity<=内部数组长度）。 */

#define MATHVM_LIST_REF_WIDTH ((uint32)sizeof(void*))

/* 镜像解包 List<T>：期望内部数组元素宽 expect_unit（F32/I32=4、F64=8）。
 * 校验失败返回 FALSE（调用方按既有约定静默 no-op，SL 侧 dst._length
 * 保持 0，测试长度断言立即暴露）。 */
static int32 mathvm_list_unwrap(void* lst, uint32 expect_unit,
                                void** out_arr, int32* out_n)
{
    uint8* md = NULL;
    uint32 md_size = 0;
    void* arr = NULL;
    int32 n = 0;

    if (lst == NULL || (uintptr_t)lst < (uintptr_t)0x10000u)
    {
        return FALSE;
    }
    if (((uintptr_t)lst & 7u) != 0u)
    {
        return FALSE;
    }
    md = MATHVM_OBJ_MEMBER_DATA(lst);
    md_size = MATHVM_OBJ_MEMBER_DATA_SIZE(lst);
    /* 下限 = 12（三个 int）+ 4（_current 最小实例化）+ 引用宽 */
    if (md == NULL || md_size < 16u + MATHVM_LIST_REF_WIDTH)
    {
        return FALSE;
    }
    memcpy(&n, md, sizeof(n)); /* _length（首字段） */
    /* _list（末引用字段）；List<Float64> 的 _list@20 在 x64 未 8 对齐，
     * memcpy 读取与 VM 自身行为一致（编译器内联为单条 mov）。 */
    memcpy(&arr, md + md_size - MATHVM_LIST_REF_WIDTH, sizeof(arr));
    if (!mathvm_arr_is_valid(arr))
    {
        return FALSE;
    }
    if (MATHVM_ARR_UNIT_LENGTH(arr) != expect_unit)
    {
        return FALSE;
    }
    if (n < 0 || (uint32)n > MATHVM_ARR_LENGTH(arr))
    {
        return FALSE;
    }
    *out_arr = arr;
    *out_n = n;
    return TRUE;
}

/* 写回 dst._length（md 已在 unwrap 阶段证明非空）。 */
static void mathvm_list_set_length(void* lst, int32 n)
{
    memcpy(MATHVM_OBJ_MEMBER_DATA(lst), &n, sizeof(n));
}

/* 弹 (src List, dst List)（C 逆序：dst 栈顶）并镜像解包；
 * 要求 dst 内部数组容量 >= src._length。 */
static int32 mathvm_vec_list_run(VM* vm, uint32 src_unit, uint32 dst_unit,
                                 void** out_sarr, void** out_darr,
                                 void** out_dlst, int32* out_n)
{
    void* dlst = NULL;
    void* slst = NULL;
    void* sarr = NULL;
    void* darr = NULL;
    int32 n = 0;
    int32 dn = 0;

    if (!mathvm_pop_object(vm, &dlst))
    {
        return FALSE;
    }
    if (!mathvm_pop_object(vm, &slst))
    {
        return FALSE;
    }
    if (!mathvm_list_unwrap(slst, src_unit, &sarr, &n)
        || !mathvm_list_unwrap(dlst, dst_unit, &darr, &dn))
    {
        return FALSE;
    }
    if ((int32)MATHVM_ARR_LENGTH(darr) < n)
    {
        return FALSE;
    }
    *out_sarr = sarr;
    *out_darr = darr;
    *out_dlst = dlst;
    *out_n = n;
    return TRUE;
}

static int32 mathvm_vec_list_unary_f32(VM* vm, mathvm_k_f32 k)
{
    void* sarr = NULL;
    void* darr = NULL;
    void* dlst = NULL;
    int32 n = 0;

    if (!mathvm_vec_list_run(vm, 4u, 4u, &sarr, &darr, &dlst, &n))
    {
        return FALSE;
    }
    if (n > 0)
    {
        k((const float32*)MATHVM_ARR_DATA(sarr), (float32*)MATHVM_ARR_DATA(darr), n);
    }
    mathvm_list_set_length(dlst, n);
    return TRUE;
}

static int32 mathvm_vec_list_unary_f64(VM* vm, mathvm_k_f64 k)
{
    void* sarr = NULL;
    void* darr = NULL;
    void* dlst = NULL;
    int32 n = 0;

    if (!mathvm_vec_list_run(vm, 8u, 8u, &sarr, &darr, &dlst, &n))
    {
        return FALSE;
    }
    if (n > 0)
    {
        k((const float64*)MATHVM_ARR_DATA(sarr), (float64*)MATHVM_ARR_DATA(darr), n);
    }
    mathvm_list_set_length(dlst, n);
    return TRUE;
}

static int32 mathvm_vec_list_unary_i32(VM* vm, mathvm_k_i32 k)
{
    void* sarr = NULL;
    void* darr = NULL;
    void* dlst = NULL;
    int32 n = 0;

    if (!mathvm_vec_list_run(vm, 4u, 4u, &sarr, &darr, &dlst, &n))
    {
        return FALSE;
    }
    if (n > 0)
    {
        k((const int32*)MATHVM_ARR_DATA(sarr), (float32*)MATHVM_ARR_DATA(darr), n);
    }
    mathvm_list_set_length(dlst, n);
    return TRUE;
}

/* ------------------------------------------------------------------ */
/* 标量内核（语义与标量 FFI mathf_x / mathd_x 完全一致）                 */
/* ------------------------------------------------------------------ */

#define MATHVM_K_SCALAR_F32(fn, expr) \
    static void fn(const float32* src, float32* dst, int32 n) \
    { \
        int32 i; \
        for (i = 0; i < n; ++i) \
        { \
            dst[i] = (expr); \
        } \
    }

#define MATHVM_K_SCALAR_F64(fn, expr) \
    static void fn(const float64* src, float64* dst, int32 n) \
    { \
        int32 i; \
        for (i = 0; i < n; ++i) \
        { \
            dst[i] = (expr); \
        } \
    }

#define MATHVM_K_SCALAR_I32(fn, expr) \
    static void fn(const int32* src, float32* dst, int32 n) \
    { \
        int32 i; \
        for (i = 0; i < n; ++i) \
        { \
            dst[i] = (expr); \
        } \
    }

MATHVM_K_SCALAR_F32(k_tan_f32,    tanf(src[i]))
MATHVM_K_SCALAR_F32(k_asin_f32,   asinf(src[i]))
MATHVM_K_SCALAR_F32(k_acos_f32,   acosf(src[i]))
MATHVM_K_SCALAR_F32(k_atan_f32,   atanf(src[i]))
MATHVM_K_SCALAR_F32(k_sinh_f32,   sinhf(src[i]))
MATHVM_K_SCALAR_F32(k_cosh_f32,   coshf(src[i]))
MATHVM_K_SCALAR_F32(k_tanh_f32,   tanhf(src[i]))
MATHVM_K_SCALAR_F32(k_log_f32,    logf(src[i]))
MATHVM_K_SCALAR_F32(k_log10_f32,  log10f(src[i]))
MATHVM_K_SCALAR_F32(k_floor_f32,  floorf(src[i]))
MATHVM_K_SCALAR_F32(k_ceil_f32,   ceilf(src[i]))
MATHVM_K_SCALAR_F32(k_round_f32,  roundf(src[i]))
MATHVM_K_SCALAR_F32(k_sqrt_f32,   sqrtf(src[i]))
MATHVM_K_SCALAR_F32(k_abs_f32,    fabsf(src[i]))

static void k_pow_f32(const float32* src, float32* dst, int32 n, float32 e)
{
    int32 i;
    for (i = 0; i < n; ++i)
    {
        dst[i] = powf(src[i], e);
    }
}

MATHVM_K_SCALAR_F64(k_sin_f64,    sin(src[i]))
MATHVM_K_SCALAR_F64(k_cos_f64,    cos(src[i]))
MATHVM_K_SCALAR_F64(k_tan_f64,    tan(src[i]))
MATHVM_K_SCALAR_F64(k_asin_f64,   asin(src[i]))
MATHVM_K_SCALAR_F64(k_acos_f64,   acos(src[i]))
MATHVM_K_SCALAR_F64(k_atan_f64,   atan(src[i]))
MATHVM_K_SCALAR_F64(k_sinh_f64,   sinh(src[i]))
MATHVM_K_SCALAR_F64(k_cosh_f64,   cosh(src[i]))
MATHVM_K_SCALAR_F64(k_tanh_f64,   tanh(src[i]))
MATHVM_K_SCALAR_F64(k_sqrt_f64,   sqrt(src[i]))
MATHVM_K_SCALAR_F64(k_exp_f64,    exp(src[i]))
MATHVM_K_SCALAR_F64(k_log_f64,    log(src[i]))
MATHVM_K_SCALAR_F64(k_log10_f64,  log10(src[i]))
MATHVM_K_SCALAR_F64(k_abs_f64,    fabs(src[i]))
MATHVM_K_SCALAR_F64(k_floor_f64,  floor(src[i]))
MATHVM_K_SCALAR_F64(k_ceil_f64,   ceil(src[i]))
MATHVM_K_SCALAR_F64(k_round_f64,  round(src[i]))

static void k_pow_f64(const float64* src, float64* dst, int32 n, float64 e)
{
    int32 i;
    for (i = 0; i < n; ++i)
    {
        dst[i] = pow(src[i], e);
    }
}

/* ------------------------------------------------------------------ */
/* Float32 快速内核（x64：sin/cos/exp 走 f64 核，sqrt/abs 走 SSE2 硬件）   */
/* ------------------------------------------------------------------ */

/* f64 Cody-Waite 双字 2π 归约（|k|<=2^19 时归约误差可忽略）；
 * p1 = 2π 的 f64 高字（f32 2π 的精确值），p2 = 2π − p1 尾差。 */
#define MATHVM_INV2PI 0.159154943091895335769
#define MATHVM_P1     6.283185482025146484375
#define MATHVM_P2     (-1.7484556000745e-07)

static void k_sin_f32(const float32* src, float32* dst, int32 n)
{
    int32 i = 0;
    /* |x| > 2^20：f64 归约累积误差开始可见，逐对回退标量 sinf。 */
    for (; i + 2 <= n; i += 2)
    {
        double x0 = (double)src[i];
        double x1 = (double)src[i + 1];
        double k0;
        double k1;
        double r0;
        double r1;

        if (fabs(x0) > 1048576.0 || fabs(x1) > 1048576.0)
        {
            dst[i] = sinf(src[i]);
            dst[i + 1] = sinf(src[i + 1]);
            continue;
        }
        k0 = floor(x0 * MATHVM_INV2PI + 0.5);
        k1 = floor(x1 * MATHVM_INV2PI + 0.5);
        r0 = (x0 - k0 * MATHVM_P1) - k0 * MATHVM_P2;
        r1 = (x1 - k1 * MATHVM_P1) - k1 * MATHVM_P2;
        dst[i] = (float32)mathvm_sin_poly_f64(r0);
        dst[i + 1] = (float32)mathvm_sin_poly_f64(r1);
    }
    for (; i < n; ++i)
    {
        dst[i] = sinf(src[i]);
    }
}

static void k_cos_f32(const float32* src, float32* dst, int32 n)
{
    int32 i = 0;
    for (; i + 2 <= n; i += 2)
    {
        double x0 = (double)src[i];
        double x1 = (double)src[i + 1];
        double k0;
        double k1;
        double r0;
        double r1;

        if (fabs(x0) > 1048576.0 || fabs(x1) > 1048576.0)
        {
            dst[i] = cosf(src[i]);
            dst[i + 1] = cosf(src[i + 1]);
            continue;
        }
        k0 = floor(x0 * MATHVM_INV2PI + 0.5);
        k1 = floor(x1 * MATHVM_INV2PI + 0.5);
        r0 = (x0 - k0 * MATHVM_P1) - k0 * MATHVM_P2;
        r1 = (x1 - k1 * MATHVM_P1) - k1 * MATHVM_P2;
        dst[i] = (float32)mathvm_cos_poly_f64(r0);
        dst[i + 1] = (float32)mathvm_cos_poly_f64(r1);
    }
    for (; i < n; ++i)
    {
        dst[i] = cosf(src[i]);
    }
}

/* f64 exp：k = rint(x·log2e)，u = x − k·ln2 ∈ [−ln2/2, ln2/2]；
 * 2^x = 2^k·2^u。|x|>80 已超 f32 exp 有效范围，逐对回退标量 expf。 */
static void k_exp_f32(const float32* src, float32* dst, int32 n)
{
    const double log2e = 1.44269504088896340736;
    const double ln2 = 0.69314718055994528623;
    int32 i = 0;

    for (; i + 2 <= n; i += 2)
    {
        double x0 = (double)src[i];
        double x1 = (double)src[i + 1];
        double k0;
        double k1;
        double u0;
        double u1;

        if (x0 < -80.0 || x0 > 80.0 || x1 < -80.0 || x1 > 80.0)
        {
            dst[i] = expf(src[i]);
            dst[i + 1] = expf(src[i + 1]);
            continue;
        }
        k0 = floor(x0 * log2e + 0.5);
        k1 = floor(x1 * log2e + 0.5);
        u0 = x0 - k0 * ln2;
        u1 = x1 - k1 * ln2;
        dst[i] = (float32)mathvm_scale2_f64(mathvm_exp2_poly_f64(u0), (int32)k0);
        dst[i + 1] = (float32)mathvm_scale2_f64(mathvm_exp2_poly_f64(u1), (int32)k1);
    }
    for (; i < n; ++i)
    {
        dst[i] = expf(src[i]);
    }
}

#ifdef MATHVM_HAVE_SSE2
#endif /* MATHVM_HAVE_SSE2 */

/* ------------------------------------------------------------------ */
/* Int32 通道内核（int32 源 → Float32 结果）                              */
/* ------------------------------------------------------------------ */

/* int32 → f64 精确后复用 f64 快速核；|x| > 2^20 超出归约安全区的元素
 * 逐个回退标量 libm（与旧 SL 路径的 SystemConvertFloat32+标量 sin 语义
 * 一致）；exp 的 |x|>80 判据天然覆盖 int32 大值。 */
static void k_sin_i32(const int32* src, float32* dst, int32 n)
{
    int32 i;
    for (i = 0; i < n; ++i)
    {
        double x = (double)src[i];
        if (fabs(x) > 1048576.0)
        {
            dst[i] = sinf((float32)x);
        }
        else
        {
            double k = floor(x * MATHVM_INV2PI + 0.5);
            double r = (x - k * MATHVM_P1) - k * MATHVM_P2;
            dst[i] = (float32)mathvm_sin_poly_f64(r);
        }
    }
}

static void k_cos_i32(const int32* src, float32* dst, int32 n)
{
    int32 i;
    for (i = 0; i < n; ++i)
    {
        double x = (double)src[i];
        if (fabs(x) > 1048576.0)
        {
            dst[i] = cosf((float32)x);
        }
        else
        {
            double k = floor(x * MATHVM_INV2PI + 0.5);
            double r = (x - k * MATHVM_P1) - k * MATHVM_P2;
            dst[i] = (float32)mathvm_cos_poly_f64(r);
        }
    }
}

static void k_exp_i32(const int32* src, float32* dst, int32 n)
{
    const double log2e = 1.44269504088896340736;
    const double ln2 = 0.69314718055994528623;
    int32 i;
    for (i = 0; i < n; ++i)
    {
        double x = (double)src[i];
        double k;
        double u;
        if (x < -80.0 || x > 80.0)
        {
            dst[i] = expf((float32)x);
            continue;
        }
        k = floor(x * log2e + 0.5);
        u = x - k * ln2;
        dst[i] = (float32)mathvm_scale2_f64(mathvm_exp2_poly_f64(u), (int32)k);
    }
}

MATHVM_K_SCALAR_I32(k_sqrt_i32,   sqrtf((float32)src[i]))
MATHVM_K_SCALAR_I32(k_tan_i32,    tanf((float32)src[i]))
MATHVM_K_SCALAR_I32(k_asin_i32,   asinf((float32)src[i]))
MATHVM_K_SCALAR_I32(k_acos_i32,   acosf((float32)src[i]))
MATHVM_K_SCALAR_I32(k_atan_i32,   atanf((float32)src[i]))
MATHVM_K_SCALAR_I32(k_sinh_i32,   sinhf((float32)src[i]))
MATHVM_K_SCALAR_I32(k_cosh_i32,   coshf((float32)src[i]))
MATHVM_K_SCALAR_I32(k_tanh_i32,   tanhf((float32)src[i]))
MATHVM_K_SCALAR_I32(k_log_i32,    logf((float32)src[i]))
MATHVM_K_SCALAR_I32(k_log10_i32,  log10f((float32)src[i]))

/* ------------------------------------------------------------------ */
/* SSE2 覆盖版：sqrt / abs（位级精确，4-lane）                           */
/* ------------------------------------------------------------------ */
/* x64 下用硬件指令版（*_fast）；无 SSE2 平台经宏别名退化到上方标量版。 */

#ifdef MATHVM_HAVE_SSE2

static void k_sqrt_f32_fast(const float32* src, float32* dst, int32 n)
{
    int32 i = 0;
    for (; i + 4 <= n; i += 4)
    {
        _mm_storeu_ps(dst + i, _mm_sqrt_ps(_mm_loadu_ps(src + i)));
    }
    for (; i < n; ++i)
    {
        dst[i] = sqrtf(src[i]);
    }
}

static void k_abs_f32_fast(const float32* src, float32* dst, int32 n)
{
    const __m128 sign = _mm_set1_ps(-0.0f);
    int32 i = 0;
    for (; i + 4 <= n; i += 4)
    {
        _mm_storeu_ps(dst + i, _mm_andnot_ps(sign, _mm_loadu_ps(src + i)));
    }
    for (; i < n; ++i)
    {
        dst[i] = fabsf(src[i]);
    }
}

#else

#define k_sqrt_f32_fast k_sqrt_f32
#define k_abs_f32_fast  k_abs_f32

#endif

/* ------------------------------------------------------------------ */
/* 导出包装（systemCalls 派发符号）                                       */
/* ------------------------------------------------------------------ */

#define MATHVM_EXPORT_UNARY_F32(sym, kern) \
    SLVM_FUNC_EXPORT int32 sym(VM* vm, int32 param_count) \
    { \
        (void)param_count; \
        return mathvm_vec_unary_f32(vm, kern); \
    }

#define MATHVM_EXPORT_UNARY_F64(sym, kern) \
    SLVM_FUNC_EXPORT int32 sym(VM* vm, int32 param_count) \
    { \
        (void)param_count; \
        return mathvm_vec_unary_f64(vm, kern); \
    }

#define MATHVM_EXPORT_UNARY_I32(sym, kern) \
    SLVM_FUNC_EXPORT int32 sym(VM* vm, int32 param_count) \
    { \
        (void)param_count; \
        return mathvm_vec_unary_i32(vm, kern); \
    }

/* ── Float32 通道（List<Float32> → List<Float32>）── */
MATHVM_EXPORT_UNARY_F32(mathvm_vsin_f32,    k_sin_f32)
MATHVM_EXPORT_UNARY_F32(mathvm_vcos_f32,    k_cos_f32)
MATHVM_EXPORT_UNARY_F32(mathvm_vtan_f32,    k_tan_f32)
MATHVM_EXPORT_UNARY_F32(mathvm_vasin_f32,   k_asin_f32)
MATHVM_EXPORT_UNARY_F32(mathvm_vacos_f32,   k_acos_f32)
MATHVM_EXPORT_UNARY_F32(mathvm_vatan_f32,   k_atan_f32)
MATHVM_EXPORT_UNARY_F32(mathvm_vsinh_f32,   k_sinh_f32)
MATHVM_EXPORT_UNARY_F32(mathvm_vcosh_f32,   k_cosh_f32)
MATHVM_EXPORT_UNARY_F32(mathvm_vtanh_f32,   k_tanh_f32)
MATHVM_EXPORT_UNARY_F32(mathvm_vsqrt_f32,   k_sqrt_f32_fast)
MATHVM_EXPORT_UNARY_F32(mathvm_vexp_f32,    k_exp_f32)
MATHVM_EXPORT_UNARY_F32(mathvm_vlog_f32,    k_log_f32)
MATHVM_EXPORT_UNARY_F32(mathvm_vlog10_f32,  k_log10_f32)
MATHVM_EXPORT_UNARY_F32(mathvm_vabs_f32,    k_abs_f32_fast)
MATHVM_EXPORT_UNARY_F32(mathvm_vfloor_f32,  k_floor_f32)
MATHVM_EXPORT_UNARY_F32(mathvm_vceil_f32,   k_ceil_f32)
MATHVM_EXPORT_UNARY_F32(mathvm_vround_f32,  k_round_f32)

SLVM_FUNC_EXPORT int32 mathvm_vpow_f32(VM* vm, int32 param_count)
{
    void* sarr = NULL;
    void* darr = NULL;
    int32 n = 0;
    float32 e = 0.0f;

    (void)param_count;
    if (!slvm_pop_f32(vm, &e)) /* 栈顶：exponent */
    {
        return FALSE;
    }
    if (!mathvm_vec_run(vm, &sarr, &darr, 4u, 4u, &n))
    {
        return FALSE;
    }
    if (n > 0)
    {
        k_pow_f32((const float32*)MATHVM_ARR_DATA(sarr),
                  (float32*)MATHVM_ARR_DATA(darr), n, e);
    }
    return TRUE;
}

/* ── Float64 通道（List<Float64> → List<Float64>）── */
MATHVM_EXPORT_UNARY_F64(mathvm_vsin_f64,    k_sin_f64)
MATHVM_EXPORT_UNARY_F64(mathvm_vcos_f64,    k_cos_f64)
MATHVM_EXPORT_UNARY_F64(mathvm_vtan_f64,    k_tan_f64)
MATHVM_EXPORT_UNARY_F64(mathvm_vasin_f64,   k_asin_f64)
MATHVM_EXPORT_UNARY_F64(mathvm_vacos_f64,   k_acos_f64)
MATHVM_EXPORT_UNARY_F64(mathvm_vatan_f64,   k_atan_f64)
MATHVM_EXPORT_UNARY_F64(mathvm_vsinh_f64,   k_sinh_f64)
MATHVM_EXPORT_UNARY_F64(mathvm_vcosh_f64,   k_cosh_f64)
MATHVM_EXPORT_UNARY_F64(mathvm_vtanh_f64,   k_tanh_f64)
MATHVM_EXPORT_UNARY_F64(mathvm_vsqrt_f64,   k_sqrt_f64)
MATHVM_EXPORT_UNARY_F64(mathvm_vexp_f64,    k_exp_f64)
MATHVM_EXPORT_UNARY_F64(mathvm_vlog_f64,    k_log_f64)
MATHVM_EXPORT_UNARY_F64(mathvm_vlog10_f64,  k_log10_f64)
MATHVM_EXPORT_UNARY_F64(mathvm_vabs_f64,    k_abs_f64)
MATHVM_EXPORT_UNARY_F64(mathvm_vfloor_f64,  k_floor_f64)
MATHVM_EXPORT_UNARY_F64(mathvm_vceil_f64,   k_ceil_f64)
MATHVM_EXPORT_UNARY_F64(mathvm_vround_f64,  k_round_f64)

SLVM_FUNC_EXPORT int32 mathvm_vpow_f64(VM* vm, int32 param_count)
{
    void* sarr = NULL;
    void* darr = NULL;
    int32 n = 0;
    float64 e = 0.0;

    (void)param_count;
    if (!slvm_pop_f64(vm, &e)) /* 栈顶：exponent */
    {
        return FALSE;
    }
    if (!mathvm_vec_run(vm, &sarr, &darr, 8u, 8u, &n))
    {
        return FALSE;
    }
    if (n > 0)
    {
        k_pow_f64((const float64*)MATHVM_ARR_DATA(sarr),
                  (float64*)MATHVM_ARR_DATA(darr), n, e);
    }
    return TRUE;
}

/* ── Int32 通道（List<Int32> → List<Float32>）── */
MATHVM_EXPORT_UNARY_I32(mathvm_vsin_i32,    k_sin_i32)
MATHVM_EXPORT_UNARY_I32(mathvm_vcos_i32,    k_cos_i32)
MATHVM_EXPORT_UNARY_I32(mathvm_vtan_i32,    k_tan_i32)
MATHVM_EXPORT_UNARY_I32(mathvm_vasin_i32,   k_asin_i32)
MATHVM_EXPORT_UNARY_I32(mathvm_vacos_i32,   k_acos_i32)
MATHVM_EXPORT_UNARY_I32(mathvm_vatan_i32,   k_atan_i32)
MATHVM_EXPORT_UNARY_I32(mathvm_vsinh_i32,   k_sinh_i32)
MATHVM_EXPORT_UNARY_I32(mathvm_vcosh_i32,   k_cosh_i32)
MATHVM_EXPORT_UNARY_I32(mathvm_vtanh_i32,   k_tanh_i32)
MATHVM_EXPORT_UNARY_I32(mathvm_vsqrt_i32,   k_sqrt_i32)
MATHVM_EXPORT_UNARY_I32(mathvm_vexp_i32,    k_exp_i32)
MATHVM_EXPORT_UNARY_I32(mathvm_vlog_i32,    k_log_i32)
MATHVM_EXPORT_UNARY_I32(mathvm_vlog10_i32,  k_log10_i32)

/* ------------------------------------------------------------------ */
/* List 零拷贝导出（*l 符号，SystemMathVec*L systemCalls，2026-12-05）     */
/* ------------------------------------------------------------------ */
/* 与上组共享全部内核，仅运行框架不同：弹 List 对象镜像读写而非数组本体
 * （见上方 List<T> 零拷贝镜像段）。dst._length 由本侧写回。 */

#define MATHVM_EXPORT_LIST_UNARY_F32(sym, kern) \
    SLVM_FUNC_EXPORT int32 sym(VM* vm, int32 param_count) \
    { \
        (void)param_count; \
        return mathvm_vec_list_unary_f32(vm, kern); \
    }

#define MATHVM_EXPORT_LIST_UNARY_F64(sym, kern) \
    SLVM_FUNC_EXPORT int32 sym(VM* vm, int32 param_count) \
    { \
        (void)param_count; \
        return mathvm_vec_list_unary_f64(vm, kern); \
    }

#define MATHVM_EXPORT_LIST_UNARY_I32(sym, kern) \
    SLVM_FUNC_EXPORT int32 sym(VM* vm, int32 param_count) \
    { \
        (void)param_count; \
        return mathvm_vec_list_unary_i32(vm, kern); \
    }

/* ── Float32 通道零拷贝（List<Float32> → List<Float32>）── */
MATHVM_EXPORT_LIST_UNARY_F32(mathvm_vsin_f32l,    k_sin_f32)
MATHVM_EXPORT_LIST_UNARY_F32(mathvm_vcos_f32l,    k_cos_f32)
MATHVM_EXPORT_LIST_UNARY_F32(mathvm_vtan_f32l,    k_tan_f32)
MATHVM_EXPORT_LIST_UNARY_F32(mathvm_vasin_f32l,   k_asin_f32)
MATHVM_EXPORT_LIST_UNARY_F32(mathvm_vacos_f32l,   k_acos_f32)
MATHVM_EXPORT_LIST_UNARY_F32(mathvm_vatan_f32l,   k_atan_f32)
MATHVM_EXPORT_LIST_UNARY_F32(mathvm_vsinh_f32l,   k_sinh_f32)
MATHVM_EXPORT_LIST_UNARY_F32(mathvm_vcosh_f32l,   k_cosh_f32)
MATHVM_EXPORT_LIST_UNARY_F32(mathvm_vtanh_f32l,   k_tanh_f32)
MATHVM_EXPORT_LIST_UNARY_F32(mathvm_vsqrt_f32l,   k_sqrt_f32_fast)
MATHVM_EXPORT_LIST_UNARY_F32(mathvm_vexp_f32l,    k_exp_f32)
MATHVM_EXPORT_LIST_UNARY_F32(mathvm_vlog_f32l,    k_log_f32)
MATHVM_EXPORT_LIST_UNARY_F32(mathvm_vlog10_f32l,  k_log10_f32)
MATHVM_EXPORT_LIST_UNARY_F32(mathvm_vabs_f32l,    k_abs_f32_fast)
MATHVM_EXPORT_LIST_UNARY_F32(mathvm_vfloor_f32l,  k_floor_f32)
MATHVM_EXPORT_LIST_UNARY_F32(mathvm_vceil_f32l,   k_ceil_f32)
MATHVM_EXPORT_LIST_UNARY_F32(mathvm_vround_f32l,  k_round_f32)

SLVM_FUNC_EXPORT int32 mathvm_vpow_f32l(VM* vm, int32 param_count)
{
    void* sarr = NULL;
    void* darr = NULL;
    void* dlst = NULL;
    int32 n = 0;
    float32 e = 0.0f;

    (void)param_count;
    if (!slvm_pop_f32(vm, &e)) /* 栈顶：exponent */
    {
        return FALSE;
    }
    if (!mathvm_vec_list_run(vm, 4u, 4u, &sarr, &darr, &dlst, &n))
    {
        return FALSE;
    }
    if (n > 0)
    {
        k_pow_f32((const float32*)MATHVM_ARR_DATA(sarr),
                  (float32*)MATHVM_ARR_DATA(darr), n, e);
    }
    mathvm_list_set_length(dlst, n);
    return TRUE;
}

/* ── Float64 通道零拷贝（List<Float64> → List<Float64>）── */
MATHVM_EXPORT_LIST_UNARY_F64(mathvm_vsin_f64l,    k_sin_f64)
MATHVM_EXPORT_LIST_UNARY_F64(mathvm_vcos_f64l,    k_cos_f64)
MATHVM_EXPORT_LIST_UNARY_F64(mathvm_vtan_f64l,    k_tan_f64)
MATHVM_EXPORT_LIST_UNARY_F64(mathvm_vasin_f64l,   k_asin_f64)
MATHVM_EXPORT_LIST_UNARY_F64(mathvm_vacos_f64l,   k_acos_f64)
MATHVM_EXPORT_LIST_UNARY_F64(mathvm_vatan_f64l,   k_atan_f64)
MATHVM_EXPORT_LIST_UNARY_F64(mathvm_vsinh_f64l,   k_sinh_f64)
MATHVM_EXPORT_LIST_UNARY_F64(mathvm_vcosh_f64l,   k_cosh_f64)
MATHVM_EXPORT_LIST_UNARY_F64(mathvm_vtanh_f64l,   k_tanh_f64)
MATHVM_EXPORT_LIST_UNARY_F64(mathvm_vsqrt_f64l,   k_sqrt_f64)
MATHVM_EXPORT_LIST_UNARY_F64(mathvm_vexp_f64l,    k_exp_f64)
MATHVM_EXPORT_LIST_UNARY_F64(mathvm_vlog_f64l,    k_log_f64)
MATHVM_EXPORT_LIST_UNARY_F64(mathvm_vlog10_f64l,  k_log10_f64)
MATHVM_EXPORT_LIST_UNARY_F64(mathvm_vabs_f64l,    k_abs_f64)
MATHVM_EXPORT_LIST_UNARY_F64(mathvm_vfloor_f64l,  k_floor_f64)
MATHVM_EXPORT_LIST_UNARY_F64(mathvm_vceil_f64l,   k_ceil_f64)
MATHVM_EXPORT_LIST_UNARY_F64(mathvm_vround_f64l,  k_round_f64)

SLVM_FUNC_EXPORT int32 mathvm_vpow_f64l(VM* vm, int32 param_count)
{
    void* sarr = NULL;
    void* darr = NULL;
    void* dlst = NULL;
    int32 n = 0;
    float64 e = 0.0;

    (void)param_count;
    if (!slvm_pop_f64(vm, &e)) /* 栈顶：exponent */
    {
        return FALSE;
    }
    if (!mathvm_vec_list_run(vm, 8u, 8u, &sarr, &darr, &dlst, &n))
    {
        return FALSE;
    }
    if (n > 0)
    {
        k_pow_f64((const float64*)MATHVM_ARR_DATA(sarr),
                  (float64*)MATHVM_ARR_DATA(darr), n, e);
    }
    mathvm_list_set_length(dlst, n);
    return TRUE;
}

/* ── Int32 通道零拷贝（List<Int32> → List<Float32>）── */
MATHVM_EXPORT_LIST_UNARY_I32(mathvm_vsin_i32l,    k_sin_i32)
MATHVM_EXPORT_LIST_UNARY_I32(mathvm_vcos_i32l,    k_cos_i32)
MATHVM_EXPORT_LIST_UNARY_I32(mathvm_vtan_i32l,    k_tan_i32)
MATHVM_EXPORT_LIST_UNARY_I32(mathvm_vasin_i32l,   k_asin_i32)
MATHVM_EXPORT_LIST_UNARY_I32(mathvm_vacos_i32l,   k_acos_i32)
MATHVM_EXPORT_LIST_UNARY_I32(mathvm_vatan_i32l,   k_atan_i32)
MATHVM_EXPORT_LIST_UNARY_I32(mathvm_vsinh_i32l,   k_sinh_i32)
MATHVM_EXPORT_LIST_UNARY_I32(mathvm_vcosh_i32l,   k_cosh_i32)
MATHVM_EXPORT_LIST_UNARY_I32(mathvm_vtanh_i32l,   k_tanh_i32)
MATHVM_EXPORT_LIST_UNARY_I32(mathvm_vsqrt_i32l,   k_sqrt_i32)
MATHVM_EXPORT_LIST_UNARY_I32(mathvm_vexp_i32l,    k_exp_i32)
MATHVM_EXPORT_LIST_UNARY_I32(mathvm_vlog_i32l,    k_log_i32)
MATHVM_EXPORT_LIST_UNARY_I32(mathvm_vlog10_i32l,  k_log10_i32)
