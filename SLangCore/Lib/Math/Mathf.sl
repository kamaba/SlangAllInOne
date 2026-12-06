# Mathf —— Float32（single）精度数学库。
#
# 底层能力：由 math_lib.dll（C ABI，见 source\Front\Lib\Math\cvm_math_lib\math_lib.c）
# 经 FFI @DllStaticImport 二参形式（静态注册名, 符号名）静态绑定：cvm 加载期按
# Math.jsonc dllImports 的 "static" 字段预载注册，静态调用点由 cvm 装配期 attribute
# 注册表改写为 CallFFIStatic(77) 直调绑定表（sig 从函数签名自动推导），无 wrapper
# 委托转发开销；绑定失败（库未注册 / 符号缺失 / sig 非法）时回退执行函数本体
# （fallback 委托 Mathd 双精度实现后回转 Float32，链路同 Mathh 的中转模式）。
# 纯算术能力（abs / min / max / clamp / sign ...）在 SL 层实现。
#
# 精度分组约定：
#   Mathd -> Float64（见 Mathd.sl）
#   Mathf -> Float32（本文件）
#   Mathh -> Float16（见 Mathh.sl）
public class Mathf
{
    public const static Float32 Pi = 3.141592653589793f
    public const static Float32 E = 2.718281828459045f

    # ── 三角函数（FFI mathf_* + 委托 Mathd fallback） ─────
    @DllStaticImport( "math_lib", "mathf_sin" )
    public static Float32 sin( Float32 value )
    {
        ret Mathd.sin( value.toFloat64() ).toFloat32()
    }

    @DllStaticImport( "math_lib", "mathf_cos" )
    public static Float32 cos( Float32 value )
    {
        ret Mathd.cos( value.toFloat64() ).toFloat32()
    }

    @DllStaticImport( "math_lib", "mathf_tan" )
    public static Float32 tan( Float32 value )
    {
        ret Mathd.tan( value.toFloat64() ).toFloat32()
    }

    @DllStaticImport( "math_lib", "mathf_asin" )
    public static Float32 asin( Float32 value )
    {
        ret Mathd.asin( value.toFloat64() ).toFloat32()
    }

    @DllStaticImport( "math_lib", "mathf_acos" )
    public static Float32 acos( Float32 value )
    {
        ret Mathd.acos( value.toFloat64() ).toFloat32()
    }

    @DllStaticImport( "math_lib", "mathf_atan" )
    public static Float32 atan( Float32 value )
    {
        ret Mathd.atan( value.toFloat64() ).toFloat32()
    }

    @DllStaticImport( "math_lib", "mathf_atan2" )
    public static Float32 atan2( Float32 y, Float32 x )
    {
        ret Mathd.atan2( y.toFloat64(), x.toFloat64() ).toFloat32()
    }

    # ── 双曲函数 ─────────────────────────────────────────
    @DllStaticImport( "math_lib", "mathf_sinh" )
    public static Float32 sinh( Float32 value )
    {
        ret Mathd.sinh( value.toFloat64() ).toFloat32()
    }

    @DllStaticImport( "math_lib", "mathf_cosh" )
    public static Float32 cosh( Float32 value )
    {
        ret Mathd.cosh( value.toFloat64() ).toFloat32()
    }

    @DllStaticImport( "math_lib", "mathf_tanh" )
    public static Float32 tanh( Float32 value )
    {
        ret Mathd.tanh( value.toFloat64() ).toFloat32()
    }

    # ── 幂与对数 ─────────────────────────────────────────
    @DllStaticImport( "math_lib", "mathf_pow" )
    public static Float32 pow( Float32 baseValue, Float32 exponent )
    {
        ret Mathd.pow( baseValue.toFloat64(), exponent.toFloat64() ).toFloat32()
    }

    @DllStaticImport( "math_lib", "mathf_sqrt" )
    public static Float32 sqrt( Float32 value )
    {
        ret Mathd.sqrt( value.toFloat64() ).toFloat32()
    }

    @DllStaticImport( "math_lib", "mathf_exp" )
    public static Float32 exp( Float32 value )
    {
        ret Mathd.exp( value.toFloat64() ).toFloat32()
    }

    @DllStaticImport( "math_lib", "mathf_log" )
    public static Float32 log( Float32 value )
    {
        ret Mathd.log( value.toFloat64() ).toFloat32()
    }

    @DllStaticImport( "math_lib", "mathf_log10" )
    public static Float32 log10( Float32 value )
    {
        ret Mathd.log10( value.toFloat64() ).toFloat32()
    }

    # ── 取整 ─────────────────────────────────────────────
    @DllStaticImport( "math_lib", "mathf_ceil" )
    public static Float32 ceil( Float32 value )
    {
        ret Mathd.ceil( value.toFloat64() ).toFloat32()
    }

    @DllStaticImport( "math_lib", "mathf_floor" )
    public static Float32 floor( Float32 value )
    {
        ret Mathd.floor( value.toFloat64() ).toFloat32()
    }

    @DllStaticImport( "math_lib", "mathf_round" )
    public static Float32 round( Float32 value )
    {
        ret Mathd.round( value.toFloat64() ).toFloat32()
    }

    @DllStaticImport( "math_lib", "mathf_truncate" )
    public static Int32 truncate( Float32 value )
    {
        ret value.toInt32()
    }

    # ── 三维点积（矩阵 / 向量元素运算用，恰好 6 参 FFI 上限） ──
    @DllStaticImport( "math_lib", "mathf_dot3" )
    public static Float32 dot3( Float32 a0, Float32 a1, Float32 a2, Float32 b0, Float32 b1, Float32 b2 )
    {
        ret a0 * b0 + a1 * b1 + a2 * b2
    }

    # ── 绝对值 ───────────────────────────────────────────
    public static Int32 abs( Int32 value )
    {
        if value < 0
        {
            ret 0 - value
        }
        ret value
    }

    public static Float32 abs( Float32 value )
    {
        if value < 0.0f
        {
            ret 0.0f - value
        }
        ret value
    }

    # ── 最小 / 最大 ──────────────────────────────────────
    public static Int32 min( Int32 a, Int32 b )
    {
        if a < b
        {
            ret a
        }
        ret b
    }

    public static Float32 min( Float32 a, Float32 b )
    {
        if a < b
        {
            ret a
        }
        ret b
    }

    public static Int32 max( Int32 a, Int32 b )
    {
        if a > b
        {
            ret a
        }
        ret b
    }

    public static Float32 max( Float32 a, Float32 b )
    {
        if a > b
        {
            ret a
        }
        ret b
    }

    # ── 区间限定 ─────────────────────────────────────────
    public static Int32 clamp( Int32 value, Int32 minValue, Int32 maxValue )
    {
        if value < minValue
        {
            ret minValue
        }
        if value > maxValue
        {
            ret maxValue
        }
        ret value
    }

    public static Float32 clamp( Float32 value, Float32 minValue, Float32 maxValue )
    {
        if value < minValue
        {
            ret minValue
        }
        if value > maxValue
        {
            ret maxValue
        }
        ret value
    }

    # ── 符号 ─────────────────────────────────────────────
    public static Int32 sign( Int32 value )
    {
        if value > 0
        {
            ret 1
        }
        if value < 0
        {
            ret 0 - 1
        }
        ret 0
    }

    public static Int32 sign( Float32 value )
    {
        if value > 0.0f
        {
            ret 1
        }
        if value < 0.0f
        {
            ret 0 - 1
        }
        ret 0
    }

    # ── 距离 ─────────────────────────────────────────────
    public static Float32 distance( Float32 x1, Float32 y1, Float32 x2, Float32 y2 )
    {
        Float32 dx = x2 - x1
        Float32 dy = y2 - y1
        ret Mathf.sqrt( dx * dx + dy * dy )
    }

    public static Float32 distance3D( Float32 x1, Float32 y1, Float32 z1, Float32 x2, Float32 y2, Float32 z2 )
    {
        Float32 dx = x2 - x1
        Float32 dy = y2 - y1
        Float32 dz = z2 - z1
        ret Mathf.sqrt( dx * dx + dy * dy + dz * dz )
    }

    # ── 插值 ─────────────────────────────────────────────
    public static Float32 lerp( Float32 a, Float32 b, Float32 t )
    {
        ret a + ( b - a ) * t
    }

    public static Float32 lerpClamped( Float32 a, Float32 b, Float32 t )
    {
        ret a + ( b - a ) * Mathf.clamp( t, 0.0f, 1.0f )
    }

    # ── 角度转换 ─────────────────────────────────────────
    public static Float32 degrees( Float32 radians )
    {
        ret radians * 180.0f / Mathf.Pi
    }

    public static Float32 radians( Float32 degrees )
    {
        ret degrees * Mathf.Pi / 180.0f
    }

    # ── 扩展工具 ─────────────────────────────────────────
    public static bool approximately( Float32 a, Float32 b, Float32 epsilon = 0.000001f )
    {
        ret Mathf.abs( a - b ) <= epsilon
    }

    # 取模（结果恒为非负）
    public static Int32 mod( Int32 value, Int32 m )
    {
        Int32 r = value % m
        if r < 0
        {
            r = r + m
        }
        ret r
    }

    # 整数快速幂（result 是 Result 返回函数注入变量的上下文名，避免遮蔽歧义，此处改名 r）
    public static Int32 powInt( Int32 baseValue, Int32 exponent )
    {
        Int32 r = 1
        Int32 b = baseValue
        Int32 e = exponent
        while e > 0
        {
            if e % 2 == 1
            {
                r = r * b
            }
            b = b * b
            e = e / 2
        }
        ret r
    }

    # ── List / Array 逐元素变换（2026-12-04 用户需求：List 级 sin/cos
    # 等扩展；2026-12-05 下沉 C99 批量 + 同日零拷贝直传）─────────
    # 为什么在 Mathf/Mathd 扩展而不新建类（D0 复用准则）：全库检索无逐元素
    # 变换先例——MathVec / MathRBasic 只有 R 风格聚合与工具（sum/sort/seq），
    # 标量数学在本类；逐元素 map 正是本类标量函数的列表形态，同族扩展最自然。
    # SL 无方法级泛型（sin<List<T>> 显式模板实参语法不存在），以重载覆盖
    # 常用数值容器：Float32 主通道 + Int32 免手工转浮点（用户示例
    # sin(List<int>)，结果升为 Float32；abs/floor/ceil/round 无 Int32 版，
    # 整型上恒等或语义分叉）。
    # 实现（2026-12-05 两级下沉）：
    #   ① 批量原语：systemCall（见 cvm_math_lib/mathvec_vm_method_call.c，
    #     Math.jsonc systemCalls 段）整批 C 循环 / SSE2 快速核，替代逐
    #     元素 SL 解释循环；
    #   ② 零拷贝直传（*L systemCall）：C 侧直接镜像 List<T> 的
    #     _length/_list 字段读写其内部数组，消灭 toArray() / List(Array)
    #     两次 O(n) 整块拷贝——SL 侧仅 List(n) 容量构造（_length=0），
    #     内核跑完由 C 写回 dst._length。List 字段布局契约（_length 恒
    #     首字段 / _list 恒末字段）见 List.sl 头部注释。
    # Array<T> 重载直接复用①通道（数组本体直传，全程无拷贝）。
    # 返回新 List/Array 不改入参；null/空入参返回空容器（MathVec 同款
    # 约定）。无 SL fallback（与矩阵 systemCall 同约定：math_lib.dll 由
    # dllImports 静态预载，装载失败即模块整体失败）。精度：sqrt/abs 位级
    # 精确；sin/cos/exp 为 f64 核收窄（~1 ulp f32）；其余与标量 mathf_*
    # 完全一致。

    public static List<Float32> sin( List<Float32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecSinF32L( values, dst )
        ret dst
    }

    public static List<Float32> cos( List<Float32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecCosF32L( values, dst )
        ret dst
    }

    public static List<Float32> tan( List<Float32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecTanF32L( values, dst )
        ret dst
    }

    public static List<Float32> asin( List<Float32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecAsinF32L( values, dst )
        ret dst
    }

    public static List<Float32> acos( List<Float32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecAcosF32L( values, dst )
        ret dst
    }

    public static List<Float32> atan( List<Float32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecAtanF32L( values, dst )
        ret dst
    }

    public static List<Float32> sinh( List<Float32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecSinhF32L( values, dst )
        ret dst
    }

    public static List<Float32> cosh( List<Float32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecCoshF32L( values, dst )
        ret dst
    }

    public static List<Float32> tanh( List<Float32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecTanhF32L( values, dst )
        ret dst
    }

    public static List<Float32> sqrt( List<Float32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecSqrtF32L( values, dst )
        ret dst
    }

    public static List<Float32> exp( List<Float32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecExpF32L( values, dst )
        ret dst
    }

    public static List<Float32> log( List<Float32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecLogF32L( values, dst )
        ret dst
    }

    public static List<Float32> log10( List<Float32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecLog10F32L( values, dst )
        ret dst
    }

    public static List<Float32> abs( List<Float32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecAbsF32L( values, dst )
        ret dst
    }

    public static List<Float32> floor( List<Float32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecFloorF32L( values, dst )
        ret dst
    }

    public static List<Float32> ceil( List<Float32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecCeilF32L( values, dst )
        ret dst
    }

    public static List<Float32> round( List<Float32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecRoundF32L( values, dst )
        ret dst
    }

    public static List<Float32> pow( List<Float32> values, Float32 exponent )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecPowF32L( values, dst, exponent )
        ret dst
    }

    public static List<Float32> sin( List<Int32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecSinI32L( values, dst )
        ret dst
    }

    public static List<Float32> cos( List<Int32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecCosI32L( values, dst )
        ret dst
    }

    public static List<Float32> tan( List<Int32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecTanI32L( values, dst )
        ret dst
    }

    public static List<Float32> asin( List<Int32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecAsinI32L( values, dst )
        ret dst
    }

    public static List<Float32> acos( List<Int32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecAcosI32L( values, dst )
        ret dst
    }

    public static List<Float32> atan( List<Int32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecAtanI32L( values, dst )
        ret dst
    }

    public static List<Float32> sinh( List<Int32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecSinhI32L( values, dst )
        ret dst
    }

    public static List<Float32> cosh( List<Int32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecCoshI32L( values, dst )
        ret dst
    }

    public static List<Float32> tanh( List<Int32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecTanhI32L( values, dst )
        ret dst
    }

    public static List<Float32> sqrt( List<Int32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecSqrtI32L( values, dst )
        ret dst
    }

    public static List<Float32> exp( List<Int32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecExpI32L( values, dst )
        ret dst
    }

    public static List<Float32> log( List<Int32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecLogI32L( values, dst )
        ret dst
    }

    public static List<Float32> log10( List<Int32> values )
    {
        if values == null
        {
            ret List<Float32>()
        }
        Int32 n = values.length
        if n <= 0
        {
            ret List<Float32>()
        }
        List<Float32> dst = List<Float32>( n )
        SystemMathVecLog10I32L( values, dst )
        ret dst
    }

    # ── Array 逐元素变换（2026-12-05 用户需求：数组直操作重载；数组本体
    # 直传①通道，全程零拷贝。空/null 语义与 List 重载一致）──
    public static Array<Float32> sin( Array<Float32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecSinF32( values, dst )
        ret dst
    }

    public static Array<Float32> cos( Array<Float32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecCosF32( values, dst )
        ret dst
    }

    public static Array<Float32> tan( Array<Float32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecTanF32( values, dst )
        ret dst
    }

    public static Array<Float32> asin( Array<Float32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecAsinF32( values, dst )
        ret dst
    }

    public static Array<Float32> acos( Array<Float32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecAcosF32( values, dst )
        ret dst
    }

    public static Array<Float32> atan( Array<Float32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecAtanF32( values, dst )
        ret dst
    }

    public static Array<Float32> sinh( Array<Float32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecSinhF32( values, dst )
        ret dst
    }

    public static Array<Float32> cosh( Array<Float32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecCoshF32( values, dst )
        ret dst
    }

    public static Array<Float32> tanh( Array<Float32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecTanhF32( values, dst )
        ret dst
    }

    public static Array<Float32> sqrt( Array<Float32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecSqrtF32( values, dst )
        ret dst
    }

    public static Array<Float32> exp( Array<Float32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecExpF32( values, dst )
        ret dst
    }

    public static Array<Float32> log( Array<Float32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecLogF32( values, dst )
        ret dst
    }

    public static Array<Float32> log10( Array<Float32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecLog10F32( values, dst )
        ret dst
    }

    public static Array<Float32> abs( Array<Float32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecAbsF32( values, dst )
        ret dst
    }

    public static Array<Float32> floor( Array<Float32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecFloorF32( values, dst )
        ret dst
    }

    public static Array<Float32> ceil( Array<Float32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecCeilF32( values, dst )
        ret dst
    }

    public static Array<Float32> round( Array<Float32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecRoundF32( values, dst )
        ret dst
    }

    public static Array<Float32> pow( Array<Float32> values, Float32 exponent )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecPowF32( values, dst, exponent )
        ret dst
    }

    public static Array<Float32> sin( Array<Int32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecSinI32( values, dst )
        ret dst
    }

    public static Array<Float32> cos( Array<Int32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecCosI32( values, dst )
        ret dst
    }

    public static Array<Float32> tan( Array<Int32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecTanI32( values, dst )
        ret dst
    }

    public static Array<Float32> asin( Array<Int32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecAsinI32( values, dst )
        ret dst
    }

    public static Array<Float32> acos( Array<Int32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecAcosI32( values, dst )
        ret dst
    }

    public static Array<Float32> atan( Array<Int32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecAtanI32( values, dst )
        ret dst
    }

    public static Array<Float32> sinh( Array<Int32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecSinhI32( values, dst )
        ret dst
    }

    public static Array<Float32> cosh( Array<Int32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecCoshI32( values, dst )
        ret dst
    }

    public static Array<Float32> tanh( Array<Int32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecTanhI32( values, dst )
        ret dst
    }

    public static Array<Float32> sqrt( Array<Int32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecSqrtI32( values, dst )
        ret dst
    }

    public static Array<Float32> exp( Array<Int32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecExpI32( values, dst )
        ret dst
    }

    public static Array<Float32> log( Array<Int32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecLogI32( values, dst )
        ret dst
    }

    public static Array<Float32> log10( Array<Int32> values )
    {
        if values == null
        {
            ret Array<Float32>( 0 )
        }
        Int32 n = values.length
        if n <= 0
        {
            ret Array<Float32>( 0 )
        }
        Array<Float32> dst = Array<Float32>( n )
        SystemMathVecLog10I32( values, dst )
        ret dst
    }
}
