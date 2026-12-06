# Mathf.sl

> 源文件：`Mathf.sl`

## class `Mathf`

- **说明**：Mathf —— Float32（single）精度数学库。 底层能力：由 math_lib.dll（C ABI，见 source\Front\Lib\Math\cvm_math_lib\math_lib.c） 经 FFI @DllStaticImport 二参形式（静态注册名, 符号名）静态绑定：cvm 加载期按 Math.jsonc dllImports 的 "static" 字段预载注册，静态调用点由 cvm 装配期 attribute 注册表改写为 CallFFIStatic(77) 直调绑定表（sig 从函数签名自动推导），无 wrapper 委托转发开销；绑定失败（库未注册 / 符号缺失 / sig 非法）时回退执行函数本体 （fallback 委托 Mathd 双精度实现后回转 Float32，链路同 Mathh 的中转模式）。 纯算术能力（abs / min / max / clamp / sign ...）在 SL 层实现。 精度分组约定： Mathd -> Float64（见 Mathd.sl） Mathf -> Float32（本文件） Mathh -> Float16（见 Mathh.sl）

| 类型 | 签名 | 说明 |
|------|------|------|
| 字段 | `public const static Float32 Pi = 3.141592653589793f` | 字段 const（类型见签名）。 |
| 字段 | `public const static Float32 E = 2.718281828459045f` | 字段 const（类型见签名）。 |
| 方法 | `Float32 sin(Float32 value)` | 数学函数（sin）。 |
| 方法 | `Float32 cos(Float32 value)` | 数学函数（cos）。 |
| 方法 | `Float32 tan(Float32 value)` | 数学函数（tan）。 |
| 方法 | `Float32 asin(Float32 value)` | 转换 / 序列化 / 格式化（asin）。 |
| 方法 | `Float32 acos(Float32 value)` | 数学函数（acos）。 |
| 方法 | `Float32 atan(Float32 value)` | 查找 / 取值（atan）。 |
| 方法 | `Float32 atan2(Float32 y, Float32 x)` | 查找 / 取值（atan2）。 |
| 方法 | `Float32 sinh(Float32 value)` | 执行 sinh(value)，行为详见源实现。 |
| 方法 | `Float32 cosh(Float32 value)` | 执行 cosh(value)，行为详见源实现。 |
| 方法 | `Float32 tanh(Float32 value)` | 执行 tanh(value)，行为详见源实现。 |
| 方法 | `Float32 pow(Float32 baseValue, Float32 exponent)` | 算术：返回幂（pow）。 |
| 方法 | `Float32 sqrt(Float32 value)` | 算术：返回平方根 / 立方根（sqrt）。 |
| 方法 | `Float32 exp(Float32 value)` | 数学函数（exp）。 |
| 方法 | `Float32 log(Float32 value)` | 数学函数（log）。 |
| 方法 | `Float32 log10(Float32 value)` | 数学函数（log10）。 |
| 方法 | `Float32 ceil(Float32 value)` | 算术：取整（向下 / 向上 / 四舍五入 / 截断）（ceil）。 |
| 方法 | `Float32 floor(Float32 value)` | 算术：取整（向下 / 向上 / 四舍五入 / 截断）（floor）。 |
| 方法 | `Float32 round(Float32 value)` | 算术：取整（向下 / 向上 / 四舍五入 / 截断）（round）。 |
| 方法 | `Int32 truncate(Float32 value)` | 执行 truncate(value)，行为详见源实现。 |
| 方法 | `Float32 dot3(Float32 a0, Float32 a1, Float32 a2, Float32 b0, Float32 b1, Float32 b2)` | 执行 dot3(a0, a1, a2, b0, b1, b2)，行为详见源实现。 |
| 方法 | `Int32 abs(Int32 value)` | ── 绝对值 ─────────────────────────────────────────── |
| 方法 | `Float32 abs(Float32 value)` | 算术：返回绝对值（abs）。 |
| 方法 | `Int32 min(Int32 a, Int32 b)` | ── 最小 / 最大 ────────────────────────────────────── |
| 方法 | `Float32 min(Float32 a, Float32 b)` | 比较：返回较小 / 较大值（min）。 |
| 方法 | `Int32 max(Int32 a, Int32 b)` | 比较：返回较小 / 较大值（max）。 |
| 方法 | `Float32 max(Float32 a, Float32 b)` | 比较：返回较小 / 较大值（max）。 |
| 方法 | `Int32 clamp(Int32 value, Int32 minValue, Int32 maxValue)` | ── 区间限定 ───────────────────────────────────────── |
| 方法 | `Float32 clamp(Float32 value, Float32 minValue, Float32 maxValue)` | 执行 clamp(value, minValue, maxValue)，行为详见源实现。 |
| 方法 | `Int32 sign(Int32 value)` | ── 符号 ───────────────────────────────────────────── |
| 方法 | `Int32 sign(Float32 value)` | 执行 sign(value)，行为详见源实现。 |
| 方法 | `Float32 distance(Float32 x1, Float32 y1, Float32 x2, Float32 y2)` | ── 距离 ───────────────────────────────────────────── |
| 方法 | `Float32 distance3D(Float32 x1, Float32 y1, Float32 z1, Float32 x2, Float32 y2, Float32 z2)` | 执行 distance3D(x1, y1, z1, x2, y2, z2)，行为详见源实现。 |
| 方法 | `Float32 lerp(Float32 a, Float32 b, Float32 t)` | ── 插值 ───────────────────────────────────────────── |
| 方法 | `Float32 lerpClamped(Float32 a, Float32 b, Float32 t)` | 执行 lerpClamped(a, b, t)，行为详见源实现。 |
| 方法 | `Float32 degrees(Float32 radians)` | ── 角度转换 ───────────────────────────────────────── |
| 方法 | `Float32 radians(Float32 degrees)` | 执行 radians(degrees)，行为详见源实现。 |
| 方法 | `bool approximately(Float32 a, Float32 b, Float32 epsilon = 0.000001f)` | ── 扩展工具 ───────────────────────────────────────── |
| 方法 | `Int32 mod(Int32 value, Int32 m)` | 取模（结果恒为非负） |
| 方法 | `Int32 powInt(Int32 baseValue, Int32 exponent)` | 整数快速幂（result 是 Result 返回函数注入变量的上下文名，避免遮蔽歧义，此处改名 r） |
| 方法 | `List<Float32> sin(List<Float32> values)` | ── List 逐元素变换（2026-12-05）──────────────────── |
| 方法 | `List<Float32> cos(List<Float32> values)` | 逐元素 cos，返回新 List。 |
| 方法 | `List<Float32> tan(List<Float32> values)` | 逐元素 tan，返回新 List。 |
| 方法 | `List<Float32> asin(List<Float32> values)` | 逐元素 asin，返回新 List。 |
| 方法 | `List<Float32> acos(List<Float32> values)` | 逐元素 acos，返回新 List。 |
| 方法 | `List<Float32> atan(List<Float32> values)` | 逐元素 atan，返回新 List。 |
| 方法 | `List<Float32> sinh(List<Float32> values)` | 逐元素 sinh，返回新 List。 |
| 方法 | `List<Float32> cosh(List<Float32> values)` | 逐元素 cosh，返回新 List。 |
| 方法 | `List<Float32> tanh(List<Float32> values)` | 逐元素 tanh，返回新 List。 |
| 方法 | `List<Float32> sqrt(List<Float32> values)` | 逐元素 sqrt，返回新 List。 |
| 方法 | `List<Float32> exp(List<Float32> values)` | 逐元素 exp，返回新 List。 |
| 方法 | `List<Float32> log(List<Float32> values)` | 逐元素 log，返回新 List。 |
| 方法 | `List<Float32> log10(List<Float32> values)` | 逐元素 log10，返回新 List。 |
| 方法 | `List<Float32> abs(List<Float32> values)` | 逐元素 abs，返回新 List。 |
| 方法 | `List<Float32> floor(List<Float32> values)` | 逐元素 floor，返回新 List。 |
| 方法 | `List<Float32> ceil(List<Float32> values)` | 逐元素 ceil，返回新 List。 |
| 方法 | `List<Float32> round(List<Float32> values)` | 逐元素 round，返回新 List。 |
| 方法 | `List<Float32> pow(List<Float32> values, Float32 exponent)` | 逐元素 pow（底数取列表元素，指数为标量），返回新 List。 |
| 方法 | `List<Float32> sin(List<Int32> values)` | ── List\<Int32\> 重载通道 ────────────────────────── |
| 方法 | `List<Float32> cos(List<Int32> values)` | 逐元素 cos，返回新 List。 |
| 方法 | `List<Float32> tan(List<Int32> values)` | 逐元素 tan，返回新 List。 |
| 方法 | `List<Float32> asin(List<Int32> values)` | 逐元素 asin，返回新 List。 |
| 方法 | `List<Float32> acos(List<Int32> values)` | 逐元素 acos，返回新 List。 |
| 方法 | `List<Float32> atan(List<Int32> values)` | 逐元素 atan，返回新 List。 |
| 方法 | `List<Float32> sinh(List<Int32> values)` | 逐元素 sinh，返回新 List。 |
| 方法 | `List<Float32> cosh(List<Int32> values)` | 逐元素 cosh，返回新 List。 |
| 方法 | `List<Float32> tanh(List<Int32> values)` | 逐元素 tanh，返回新 List。 |
| 方法 | `List<Float32> sqrt(List<Int32> values)` | 逐元素 sqrt，返回新 List。 |
| 方法 | `List<Float32> exp(List<Int32> values)` | 逐元素 exp，返回新 List。 |
| 方法 | `List<Float32> log(List<Int32> values)` | 逐元素 log，返回新 List。 |
| 方法 | `List<Float32> log10(List<Int32> values)` | 逐元素 log10，返回新 List。 |
| 方法 | `Array<Float32> sin(Array<Float32> values)` | ── Array 直操作重载（2026-12-05）────────────────── |
| 方法 | `Array<Float32> cos(Array<Float32> values)` | 逐元素 cos，返回新 Array（入参不变）。 |
| 方法 | `Array<Float32> tan(Array<Float32> values)` | 逐元素 tan，返回新 Array。 |
| 方法 | `Array<Float32> asin(Array<Float32> values)` | 逐元素 asin，返回新 Array。 |
| 方法 | `Array<Float32> acos(Array<Float32> values)` | 逐元素 acos，返回新 Array。 |
| 方法 | `Array<Float32> atan(Array<Float32> values)` | 逐元素 atan，返回新 Array。 |
| 方法 | `Array<Float32> sinh(Array<Float32> values)` | 逐元素 sinh，返回新 Array。 |
| 方法 | `Array<Float32> cosh(Array<Float32> values)` | 逐元素 cosh，返回新 Array。 |
| 方法 | `Array<Float32> tanh(Array<Float32> values)` | 逐元素 tanh，返回新 Array。 |
| 方法 | `Array<Float32> sqrt(Array<Float32> values)` | 逐元素 sqrt，返回新 Array。 |
| 方法 | `Array<Float32> exp(Array<Float32> values)` | 逐元素 exp，返回新 Array。 |
| 方法 | `Array<Float32> log(Array<Float32> values)` | 逐元素 log，返回新 Array。 |
| 方法 | `Array<Float32> log10(Array<Float32> values)` | 逐元素 log10，返回新 Array。 |
| 方法 | `Array<Float32> abs(Array<Float32> values)` | 逐元素 abs，返回新 Array。 |
| 方法 | `Array<Float32> floor(Array<Float32> values)` | 逐元素 floor，返回新 Array。 |
| 方法 | `Array<Float32> ceil(Array<Float32> values)` | 逐元素 ceil，返回新 Array。 |
| 方法 | `Array<Float32> round(Array<Float32> values)` | 逐元素 round，返回新 Array。 |
| 方法 | `Array<Float32> pow(Array<Float32> values, Float32 exponent)` | 逐元素 pow（指数为标量），返回新 Array。 |
| 方法 | `Array<Float32> sin(Array<Int32> values)` | ── Array\<Int32\> 直操作重载 ────────────────────── |
| 方法 | `Array<Float32> cos(Array<Int32> values)` | 逐元素 cos，返回新 Array。 |
| 方法 | `Array<Float32> tan(Array<Int32> values)` | 逐元素 tan，返回新 Array。 |
| 方法 | `Array<Float32> asin(Array<Int32> values)` | 逐元素 asin，返回新 Array。 |
| 方法 | `Array<Float32> acos(Array<Int32> values)` | 逐元素 acos，返回新 Array。 |
| 方法 | `Array<Float32> atan(Array<Int32> values)` | 逐元素 atan，返回新 Array。 |
| 方法 | `Array<Float32> sinh(Array<Int32> values)` | 逐元素 sinh，返回新 Array。 |
| 方法 | `Array<Float32> cosh(Array<Int32> values)` | 逐元素 cosh，返回新 Array。 |
| 方法 | `Array<Float32> tanh(Array<Int32> values)` | 逐元素 tanh，返回新 Array。 |
| 方法 | `Array<Float32> sqrt(Array<Int32> values)` | 逐元素 sqrt，返回新 Array。 |
| 方法 | `Array<Float32> exp(Array<Int32> values)` | 逐元素 exp，返回新 Array。 |
| 方法 | `Array<Float32> log(Array<Int32> values)` | 逐元素 log，返回新 Array。 |
| 方法 | `Array<Float32> log10(Array<Int32> values)` | 逐元素 log10，返回新 Array。 |

### List 逐元素变换用法（2026-12-05 新增）

对标 R 的向量化语义：对 `List` 逐元素应用标量函数，返回**新 List**（入参不被修改；入参为 null 返回空列表）。

五个通道（List 版与 Array 版同构）：

- `Mathf.sin(List<Float32>)` 等 17 个一元变换 + `pow(List<Float32>, Float32)` → `List<Float32>`
- `Mathf.sin(List<Int32>)` 等 13 个一元变换 → `List<Float32>`（整型列表免手工转浮点，结果升为 Float32）
- `Mathf.sin(Array<Float32>)` 等 17 个一元变换 + `pow(Array<Float32>, Float32)` → `Array<Float32>`（Array 直操作重载：入参/返回均为 Array，免 List 包装与 `toArray()` 拷贝）
- `Mathf.sin(Array<Int32>)` 等 13 个一元变换 → `Array<Float32>`
- Float64 通道见 `Mathd.sin(List<Float64>)` / `Mathd.sin(Array<Float64>)` 等（Mathd.md）

```sl
import Math;

List<Int32> aaa = List<Int32>();
aaa.add( 0 );
aaa.add( 1 );
aaa.add( 2 );
List<Float32> r = Mathf.sin( aaa );   // sin 后的新列表：[0, 0.8415, 0.9093]

List<Float32> xs = List<Float32>();
xs.add( 1.0f );
xs.add( 4.0f );
List<Float32> sq = Mathf.sqrt( xs ); // [1.0, 2.0]
List<Float32> p2 = Mathf.pow( xs, 2.0f ); // [1.0, 16.0]（指数为标量）

Array<Float32> a = xs.toArray();          // Array 直操作：入参/返回均为 Array
Array<Float32> sa = Mathf.sin( a );       // 新数组，a 不变
Array<Float32> pa = Mathf.pow( a, 2.0f ); // [1.0, 16.0]
```

注意：

- Int32 通道只有超越函数族（sin/cos/tan/asin/acos/atan/sinh/cosh/tanh/sqrt/exp/log/log10）；
  abs/floor/ceil/round 在整型上恒等或语义分叉，故不提供（Float32 通道齐全）。
- `List<Int32>` 通道依赖 2026-12-05 修复的跨模块泛型重载决议（详见
  md\ai\troubleshooting\01-front-compile.md「跨模块泛型重载误绑」一节），
  旧版宿主（≤0.0.76 编译产物）上消费方会误绑 `List<Float32>` 重载得到全 0。
- `Array<Int32>` 通道依赖同日二次修复的装载侧模板实参判等
  （`EqualDefineMetaParam` 补比较 `defineTemplateMetaTypeList`，详见
  md\ai\troubleshooting\01-front-compile.md「Array\<T\> 直操作重载再撞同型判等」一节）：
  `Array<T>` 为内建共享 metaClass，旧版宿主装载时 I32 通道重载被当重复丢弃、
  编译报「节点[sin] 没有在类[Math.Mathf]中发现」。

### List / Array 逐元素变换的原生批量路径（2026-12-05 性能下沉）

上述 31 个 List 重载与 31 个 Array 直操作重载**不再是 SL 解释循环**：SL 侧只剩
null/空入参判断与一次结果容器分配，逐元素计算整体下沉为单次 systemCall 在
C 层整批完成——`Math.jsonc` systemCalls `SystemMathVec*`
（`math_lib.dll!mathvm_v*`，实现见 `Lib\Math\cvm_math_lib\mathvec_vm_method_call.c`）。
无 SL fallback（与矩阵 systemCall 同约定：math_lib.dll 由 dllImports 静态预载，
装载失败即模块整体失败）。

**零拷贝直传（2026-12-05 二次下沉）**：List 版直接把 `List` 对象原样传入
`SystemMathVecSinF32L( values, dst )`——不再 `toArray()` 包装（旧实现的
`toArray()` / `Array(n)` / `List(Array)` 三次整块拷贝已移除）。L 后缀镜像通道
（`SystemMathVec*F32L/I32L`，C 符号 `mathvm_v*_f32l/_i32l`，声明 params 用
object 直收 List 引用）由 C 侧 `mathvm_list_unwrap` 按 List.sl 字段顺序镜像
（`_length` / `_list` 末引用字段，偏移对任意 T 恒定）直接读写其内部数组；
Array 版入参/返回均为 `Array<T>`，走同一 `SystemMathVec*` 底层通道，同样
无任何包装。

精度约定（x64 SSE2 基线；非 x86-64 目标自动退化纯标量，数值语义一致）：

- sqrt / abs：4-lane 硬件指令，位级精确；
- sin / cos / exp：f64 内核（Cody-Waite 双字 2π 归约 + 泰勒级数）收窄回 f32，
  约 ~1 ulp；|x| 超界（sin/cos > 2^20、exp 超出 [-80, 80]）的元素逐个回退标量
  libm 保精度；
- 其余算子（tan/asin/acos/atan/sinh/cosh/tanh/log/log10/取整/pow）：C 标量
  libm 紧凑循环，与标量 FFI（`mathf_*`）语义完全一致；
- Int32 通道：int32→f64 精确升维计算后收窄 Float32 输出（sin/cos/exp 复用
  f64 快速核，sqrt 走硬件，其余标量）。

性能（n=200000，同批 cli-release VM 实测）：C 批量 3.5ms/次 vs 旧 SL 解释循环
508ms/次，约 **145 倍**；批量与逐元素 SL 循环数值比对一致。

注意：math_lib.dll 在运行链有多处副本（`out\export\Math\` + `out\cli-release\lib\windows\`
+ `out\host\lib\` + 测试工程 `lib\windows\` + Debug C VM `csimple_lang\build\Debug\bin\lib\windows\`），
改 C 内核后必须**同批刷齐**，否则 systemCall 静默落旧 dll——详见
md\ai\troubleshooting\06-build-engineering.md 2026-12-05 条目。
