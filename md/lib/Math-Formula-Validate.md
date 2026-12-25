# Math 公式 / 数据验证 / 区间算术 / 矩阵扩展（使用说明）

> 适用版本：Math 模块 `buildVersion = 2`（2026-12-22 起；`buildVersion = 1` 为 M1–M5 首轮）
> 引入方式：`import Math;`（类都在 `Math` 命名空间下，直接写类名即可）

本篇只讲**怎么用**：能做什么、边界、签名、示例、已知坑。

---

## 1. 三件套速览

| 能力 | 入口类 | 用途 |
|---|---|---|
| 公式代入 | `Formula` / `FormulaContext` / `FormulaValue` | 把字符串公式编译一次，按变量绑定求值（报表列、计费、规则表达式） |
| 数据验证 | `Validate` / `ValidateRule` / `ValidateBatch` / `ValidateError` | 规则 = 公式；一次收集**全部**错误（不遇错即停），失败时带反例快照 |
| 区间算术 | `Interval` | 严格数值界：`x ∈ [lo, hi]` 即为断言成立（替代"误差 ε 近似"） |
| 矩阵扩展 | `Matrix`（既有类新增方法） | `det / trace / norm / inverse / emul / 切片 / allFinite` 等 |

---

## 2. Formula —— 公式引擎

### 2.1 规则

- 一次编译、多次求值：`Formula.compile(text)` 返回实例，之后只改绑定值，不重新解析。
- 求值域统一 `Float64`；布尔用 `1.0 / 0.0` 表示（`true → 1.0`）。
- 错误**不抛异常**，走错误值：`FormulaValue.errKind != 0` 即失败，`errMsg` 是原因。
- 变量**不会默认 null**：未绑定的变量求值即 `Unbound` 错误。
- 常量表达式在编译期折叠（`2 * 3` → 6）；除零 / 模零 / 溢出 / NaN **不折叠**，仍按运行期错误上报。

### 2.2 支持的语法

| 类别 | 写法 |
|---|---|
| 算术 | `+ - * / % ^`（`^` 右结合：`2 ^ 3 ^ 2 = 512`） |
| 比较 | `< <= > >= == !=`（`=` 单等号是语法错误） |
| 逻辑 | `&&` `\|\|`（短路）`!` |
| 三元 | `cond ? a : b` |
| 一元 | `-x` `!x` |
| 字面量 | 整数 / 小数（`0.1 + 0.2` 走十进制小数解析，不做二进制累加） |
| 变量 | 标识符（字母 / `_` 开头，可含数字） |
| 函数 | 见下表 |

### 2.3 内建函数

| 函数 | 说明 |
|---|---|
| `abs(x)` `sign(x)` `sqrt(x)` `exp(x)` `ln(x)` / `log(x)` `log10(x)` | 基础 |
| `pow(x, y)` `floor(x)` `ceil(x)` `round(x)` | 取整与幂 |
| `min(a, b)` `max(a, b)` `clamp(x, lo, hi)` | 区间 |
| `sin cos tan asin acos atan atan2(y, x)` `deg(x)` `rad(x)` | 三角 |
| `if(cond, a, b)` | 条件取值 |
| `near(a, b, tol)` | `\|a - b\| <= tol` → 1，否则 0（浮点比较请用它，别用 `==`） |
| `in(x, lo, hi)` | `x` 落在闭区间 `[lo, hi]` 内 → 1，否则 0 |
| `sum(xs)` `avg(xs)` `count(xs)` | 对**数组变量**聚合：和 / 平均 / 元素个数；空数组 `avg` 报除零 |
| `det(m)` `trace(m)` `norm(m)` | 对**矩阵变量**：行列式 / 迹 / Frobenius 范数（非方阵 `det` / `trace` 返回 0，与 `Matrix` 方法同语义） |
| `mat(m, i, j)` | 取矩阵元素（下标可为变量或常量；越界报 `Type` 错误） |

参数个数不符 → 运行期 `Arity` 错误；未知函数名 → **编译失败**（`UnknownFunc`）。

### 2.4 错误码（`FormulaValue.errKind` / `Formula.errorKind()`）

| 值 | 含义 |
|---|---|
| 0 | 成功 |
| 1 | `Unbound` 变量未绑定 |
| 2 | `DivZero` 除零 / 模零（含空数组 `avg`） |
| 3 | `NaN` 结果为 NaN |
| 4 | `NotBool` 保留（不静态判定） |
| 5 | `Syntax` 语法错误（编译失败） |
| 6 | `UnknownFunc` 未知函数（编译失败） |
| 7 | `Arity` 参数个数不符 |
| 8 | `Type` 变量类型不符（数组 / 矩阵变量被当标量读、聚合实参不是变量、`mat` 下标越界） |

### 2.5 签名

```slang
static Formula compile( string text )

bool    isValid()
Int32   errorKind()      # 编译错误类别（0 = 无）
Int32   errorPos()       # 编译错误位置（字符下标）
string  errorMsg()
Int32   nodeCount()      # 节点表长度（含常量折叠留下的不可达节点）
Int32   foldCount        # 字段：编译期常量折叠次数（诊断用）
Int32   varCount()
string  varName( Int32 i )

bool    bindVar( string name, Float64 value )   # 新增或覆盖绑定
bool    setVar( string name, Float64 value )    # 仅覆盖已存在变量；不存在返回 false
bool    isBound( string name )

# 数组 / 矩阵变量（二期）：公式串里照常写变量名
bool    bindArr( string name, Array<Float64> arr )   # 新增或覆盖数组绑定
bool    setArr( string name, Array<Float64> arr )    # 仅覆盖已存在的数组变量
bool    bindMat( string name, Matrix m )             # 新增或覆盖矩阵绑定
bool    setMat( string name, Matrix m )              # 仅覆盖已存在的矩阵变量
bool    isArr( string name )
bool    isMat( string name )

FormulaValue eval()                          # 用实例自身绑定
FormulaValue evalWith( FormulaContext ctx )  # 用命名上下文（不污染实例绑定；ctx 只承载标量）
Float64      evalStrict() throws             # 成功返回值，失败抛错
```

```slang
# FormulaValue
Float64 num
Int32   errKind
string  errMsg
bool    isOk()
bool    toBool()
Int32   toInt()
string  toString()

# FormulaContext
bindValue( string name, Float64 value )
Int32   indexOfName( string name )
Float64 valueAt( Int32 i )
Int32   count()
void    clear()
```

### 2.6 示例

```slang
import Std;
import Math;

Formula f = Formula.compile( "(base + bonus) * taxRate - deduct" )
f.bindVar( "base", 10000.0d )
f.bindVar( "bonus", 2000.0d )
f.bindVar( "taxRate", 0.1d )
f.bindVar( "deduct", 1000.0d )

FormulaValue v = f.eval()
if v.isOk()
{
    Console.println( v.num.toString() )      # 200
}
else
{
    Console.println( "公式失败: " + v.errMsg )
}

# 一套参数喂多个公式（报表列）
FormulaContext ctx = FormulaContext()
ctx.bindValue( "a", 1.0d )
ctx.bindValue( "b", 2.0d )
Formula g = Formula.compile( "a + b" )
FormulaValue gv = g.evalWith( ctx )          # 3；g 自身仍未绑定 a / b

# 硬失败
label body
{
    Float64 r = Formula.compile( "1 / 0" ).evalStrict()
}
catch e
{
    Console.println( "除零被抛出" )
}

# 数组变量：批量口径聚合
Formula af = Formula.compile( "sum(xs) >= minV && avg(xs) <= maxV" )
Array<Float64> xs = Array<Float64>( 3 )
xs[0] = 1.0d
xs[1] = 2.0d
xs[2] = 3.0d
af.bindArr( "xs", xs )
af.bindVar( "minV", 1.0d )
af.bindVar( "maxV", 3.0d )
FormulaValue av = af.eval()                  # sum=6 / avg=2

# 矩阵变量：结构性质校验
Formula mf = Formula.compile( "near(det(m), 0, 0.0001) ? 0 : 1" )
Matrix m = Matrix( 2, 2 )
m.setValue( 0, 0, 1.0f )
m.setValue( 0, 1, 2.0f )
m.setValue( 1, 0, 3.0f )
m.setValue( 1, 1, 4.0f )                     # det = -2
mf.bindMat( "m", m )
FormulaValue mv = mf.eval()                  # 1（可逆）
```

### 2.7 已知坑

- 编译失败的方法（`isValid() == false`）**不要**拿去 `eval()`；先看 `errorKind()` / `errorMsg()`。
- `setVar` 不会新增变量（返回 `false`）；要新增用 `bindVar`。`setArr` / `setMat` 同理（且只对**同类型**已有绑定生效）。
- 浮点相等请用 `near(a, b, tol)`；`==` 只适合整数或确定同值的表达式。
- **同名绑定互斥**：同一变量名只能是一种类型（标量 / 数组 / 矩阵）。`bindVar` 撞上已有数组 / 矩阵绑定、`bindArr` 撞上矩阵绑定、`bindMat` 撞上数组绑定都返回 `false`，不静默覆盖。
- **数组 / 矩阵变量不能当标量读**：`xs + 1`、`m * 2` 会报 `Type` 错误——数组只能进 `sum/avg/count`，矩阵只能进 `det/trace/norm/mat`；聚合 / 矩阵函数的实参必须是**变量名**（`sum(xs + 1)` 也是 `Type` 错误）。
- `sum(zz)` 里 `zz` 完全没绑定时报 `Unbound`；绑定了但类型不符时报 `Type`（8）。
- `avg` 空数组报 `DivZero`；`sum` / `count` 空数组返回 0。
- 数组绑定用 `Array<Float64>`（Float32 / Int 数组不适用）；矩阵变量直接绑 `Matrix` 实例，`det` / `trace` 走 `Matrix` 既有语义（非方阵返回 0）。
- `FormulaContext`（`evalWith`）只承载标量；数组 / 矩阵变量只能绑在 Formula 实例上。
- `evalWith` 不会写入实例绑定；混用 `eval()` 与 `evalWith()` 时注意"哪个变量在哪儿绑定"。
- 变量名大小写敏感；不支持带点的成员访问（数组 / 矩阵变量属二期）。

### 2.8 恒等式判定（多项式化简，`diffZero`）

判断两个表达式是否**恒等**（对所有取值成立），不需要枚举输入：
把两边相减 → 分配律展开 → 同类项合并 → 系数全为 0 即恒等式成立。

**可化简子集**：常量 / 变量 / 一元负 / `+ - *` / `^`（指数必须是 **0..64 的整数常量**）。
**不可化简**（`canSimplify() == false`，不乐观化简）：`/ %`、函数调用、比较、逻辑、三元、`!`、
指数非常量 / 非整数 / 负、展开项数 > 4096。不可化简时请退回"运行期示例化"（代入若干组值断言）。

```slang
static Formula diffZero( string lhs, string rhs )

bool    canSimplify()      # false = 含非多项式结构 / 编译失败（此时 isIdentity 必为 false）
bool    isIdentity()       # 差值恒 0 → 恒等式成立
string  rest()             # 化简余式（恒等式时为 "0"；如 "2*b"）
Int32   restTermCount()    # 余式项数（含系数为 0 的同类项，诊断用）
Int32   errorKind() / errorPos() / errorMsg()   # 某侧编译失败时带 "lhs: " / "rhs: " 前缀
```

```slang
Formula f = Formula.diffZero( "(a + b) * (a - b)", "a * a - b * b" )
f.canSimplify()      # true
f.isIdentity()       # true
f.rest()             # "0"

Formula g = Formula.diffZero( "a + b", "a - b" )
g.isIdentity()       # false
g.rest()             # "2*b"

Formula h = Formula.diffZero( "sin(a)", "a" )
h.canSimplify()      # false —— 含函数调用，不化简
h.isIdentity()       # false
```

判定零阈值 `Formula.polyEps()` = 1e-9（系数绝对值 ≤ 阈值即视为 0）。

已知坑：

- `diffZero` 返回的实例**不能 `eval()`**（无节点表，`eval()` 直接返回 `Syntax` 错误值）；它只用于 `isIdentity` / `rest`。
- 两侧变量按**名字**归一（内部共享名表），`a` 在 lhs / rhs 中的出现顺序不影响合并；变量名大小写敏感。
- 系数为 0 的同类项仍留在项表里，所以 `restTermCount()` 可能大于 `rest()` 实际打印的项数。
- 浮点系数走 f64 运算，整数系数恒等式（T1/T3/T4/T5/T12 那类）是精确的；
  含小数的恒等式（如 `0.1`）请注意二进制舍入，必要时把常量挪到 `requires` 或改用 `Interval`。
- 指数上限 64 / 项数上限 4096 是防展开爆炸的硬闸，超限一律 `canSimplify() == false`（不报错、不抛）。

---

## 3. Validate —— 数据验证 L1

### 3.1 规则

- 规则就是公式：`Validate.rule(text)` 编译一次，可反复 `check`。
- **批量收集**：一个 `ValidateBatch` 会记录全部违规（Zod 风格），不是遇错即停。
- 变量缺失不默认 null：未绑定的变量记为 `Unbound` 错误进 batch。
- 规则编译失败不抛：`ValidateRule.isValid() == false`，`check` 时入 batch（类别 `RULE_INVALID`）。
- 失败时 `ValidateError.model` 记录绑定值快照 `"k=v, k2=v2"`（反例模型）。
- 需要硬失败时用 `Validate.assertTrue(cond, msg)`（失败抛 `ValidateErrorCode.AssertFailed`）。

### 3.2 位置绑定 vs 命名绑定

- `check1 / check2 / check3 / checkValues`：**按规则公式里变量首次出现的顺序**绑定实参。
- `checkNamed(rule, ctx)`：显式命名绑定（一个上下文喂多个规则）。
- 注意：变量顺序取决于公式书写顺序，改公式顺序就会改绑定顺序。

### 3.3 错误类别（`ValidateError.errKind`）

| 值 | 常量 | 含义 |
|---|---|---|
| 0 | `ValidateCode.OK` | 无 |
| 1001 | `RULE_INVALID` | 规则编译失败 |
| 1002 | `RULE_FAILED` | 规则求值为假 |
| 1003 | `CONTRACT_FAILED` | 契约失败 / 反例上报 |
| 1004 | `FORMULA_NOT_BOOL` | 保留（一期不静态判定） |
| 1..7 | 同 Formula 错误类别 | 求值期错误（如未绑定 = 1） |

### 3.4 签名

```slang
# Validate（静态）
static ValidateRule  rule( string text )
static ValidateRule  ruleWith( string text, string message, Int32 code )
static ValidateBatch begin()                      # 新建并设为 current
static void          failContract( string rule, List<string> names, List<Float64> values )
static void          assertTrue( bool cond, string msg ) throws

# ValidateRule
bool   isValid()
Int32  compileErrKind() / compileErrPos()
string compileErrMsg()
ValidateRule withMessage( string msg )   # 链式，返回自身
ValidateRule withCode( Int32 code )
Int32  varCount()
string varName( Int32 i )

# ValidateBatch
bool   ok()
Int32  errorCount()
ValidateError errorAt( Int32 i )
void   clear()
void   pushError( Int32 code, Int32 kind, string msg, string rule, string model )
string modelOf( ValidateRule rule, FormulaContext ctx )
void   checkWithContext( ValidateRule rule, FormulaContext ctx )
void   check1( ValidateRule rule, Float64 a )
void   check2( ValidateRule rule, Float64 a, Float64 b )
void   check3( ValidateRule rule, Float64 a, Float64 b, Float64 c )
void   checkValues( ValidateRule rule, List<Float64> values )
void   checkNamed( ValidateRule rule, FormulaContext ctx )
void   failContract( string rule, List<string> names, List<Float64> values )

# ValidateError
Int32  code / errKind
string message / rule / model
```

> `check*` 系列返回 `void`：**判断结果看 `ok()` / `errorCount()`**，不要写 `bool ok = b.check1(...)`。

### 3.5 示例

```slang
import Std;
import Math;

ValidateRule rAge = Validate.rule( "age >= 0 && age <= 150" )

ValidateBatch b = ValidateBatch()
b.check1( rAge, 25.0d )          # 通过
b.check1( rAge, 200.0d )         # 失败
if !b.ok()
{
    ValidateError e = b.errorAt( 0 )
    Console.println( e.message + " | " + e.rule + " | " + e.model )   # model 形如 age=200
}

# 自定义消息与业务码
ValidateRule rAdult = Validate.ruleWith( "age >= 18", "年龄不足 18", 4001 )

# 多变量位置绑定（顺序 = 公式中变量首次出现顺序）
ValidateRule rSize = Validate.rule( "w > 0 && h > 0 && w / h >= 0.1" )
b.clear()
b.check2( rSize, 1920.0d, 1080.0d )

# 一次收集全部错误
ValidateBatch all = Validate.begin()
all.check1( rAge, -5.0d )
all.check1( rAdult, 3.0d )
all.check2( rSize, -1.0d, -2.0d )
Console.println( all.errorCount().toString() )     # 3

# 硬断言
label body
{
    Validate.assertTrue( false, "boom" )
}
catch e
{
    Console.println( "断言失败" )
}
```

### 3.6 已知坑

- 规则写成非布尔表达式（如 `"a + b"`）一期**不做静态判定**，运行期按 `== 0.0` 判失败 —— 规则请显式写比较。
- `Validate.current` 只在 `begin()` 后有效；不 `begin()` 就调 `failContract` 会自动建一个批。
- `withMessage` / `withCode` 是链式的，建议先赋局部变量再链式调用。
- 反例模型是**显式快照**（SL 传参），不是自动抓栈帧；需要反例时请走 `failContract` 或读 `error.model`。

---

## 4. Interval —— 区间算术

### 4.1 规则

- 构造自动排序：`Interval.mk(3, 1)` 得到 `[1, 3]`。
- 除数区间**含 0** 时 `div` 返回 `null`（不静默产出 ±Inf），调用方必须判空。
- 空交集：`intersect` 无交集返回 `null`。
- `isFinite()` 检查端点是否有限（NaN / Inf → `false`）。

### 4.2 签名

```slang
static Interval mk( Float64 a, Float64 b )
static Interval point( Float64 v )
static Interval add / sub / mul / div( Interval x, Interval y )   # div 含 0 → null
static Interval scale( Interval x, Float64 k )
static bool     contains( Interval iv, Float64 v )
static bool     containsInterval( Interval outer, Interval inner )
static bool     overlaps( Interval x, Interval y )
static Interval intersect( Interval x, Interval y )               # 无交集 → null
static Interval hull( Interval x, Interval y )
static Float64  width( Interval iv ) / mid( Interval iv )

# 实例
Float64 lo / hi
Float64 widthValue() / midValue()
bool    containsValue( Float64 v )
bool    isPoint() / isFinite()
string  toString()
```

### 4.3 示例

```slang
Interval a = Interval.mk( 1.0d, 2.0d )
Interval b = Interval.mk( 3.0d, 4.0d )

Interval s = Interval.add( a, b )        # [4, 6]
Interval d = Interval.div( a, b )        # [0.25, 0.6666666666666666]
Interval bad = Interval.div( a, Interval.mk( -1.0d, 1.0d ) )   # null（含 0）

Interval i = Interval.intersect( a, Interval.mk( 1.5d, 2.5d ) )   # [1.5, 2.5]
Interval h = Interval.hull( a, Interval.mk( 10.0d, 20.0d ) )      # [1, 20]

bool inside = Interval.contains( a, 2.0d )    # true（含边界）
```

### 4.4 已知坑

- `div` / `intersect` 的返回值**可能是 `null`**，先判空再用。
- `sub` / `mul` 按区间算术规则扩展端点（`sub = [x.lo - y.hi, x.hi - y.lo]`），不是逐端点相减。
- 端点含 NaN 时 `isFinite()` 为 `false`，但 `contains` 等比较仍按 IEEE 比较，结果可能反直觉。

---

## 5. Matrix 扩展方法

既有 `Matrix`（行主序、`Array<Float32>`）**原有方法语义不变**，新增以下方法：

| 方法 | 签名 | 说明 |
|---|---|---|
| `at` | `Float32 at( Int32 row, Int32 col )` | `getValue` 别名 |
| `put` | `void put( Int32 row, Int32 col, Float32 value )` | `setValue` 别名 |
| `raw` | `Array<Float32> raw()` | 内部存储引用（行主序，长度 `rows * cols`） |
| `det` | `Float32 det()` | `determinant` 短名；**非方阵返回 0** |
| `trace` | `Float32 trace()` | 方阵迹；**非方阵返回 0** |
| `norm` | `Float32 norm()` | Frobenius 范数 |
| `allFinite` | `bool allFinite()` | 全元素有限（无 NaN / Inf） |
| `mul` | `Matrix mul( Matrix b )` | 矩阵乘；**维度不符 → null**（既有 `_mul_` 仍返回 `this`） |
| `emul` | `Matrix emul( Matrix b )` | 逐元素乘；**维度不符 → null** |
| `colOf` | `Matrix colOf( Int32 j )` | 列切片（新矩阵）；**越界 → null** |
| `rowOf` | `Matrix rowOf( Int32 i )` | 行切片；**越界 → null** |
| `inverse` | `Matrix inverse()` | 高斯-约旦（选主元）；**非方阵 / 奇异 → null** |

### 5.1 示例

```slang
Matrix a = Matrix( 2, 2 )
a.put( 0, 0, 4.0f )
a.put( 0, 1, 7.0f )
a.put( 1, 0, 2.0f )
a.put( 1, 1, 6.0f )

Float32 d = a.det()          # 10
Float32 t = a.trace()        # 10
Matrix inv = a.inverse()     # [[0.6, -0.7], [-0.2, 0.4]]
Matrix prod = a.mul( inv )   # ≈ 单位阵

if !a.allFinite()
{
    Console.println( "矩阵含 NaN / Inf" )
}

Matrix bad = a.emul( Matrix( 2, 3 ) )   # null
```

### 5.2 已知坑

- 标量返回的方法（`det` / `trace`）**无法返回 null**，非方阵一律返回 `0`；要区分"真为 0"与"非方阵"，先判 `isSquare()`。
- `inverse` 奇异判定阈值为 `1e-6`（按主元绝对值），接近奇异的小主元矩阵可能被判为不可逆。
- `mul` 与既有运算符 `*`（`_mul_`）行为不同：维度不符时 `mul` 给 `null`，`*` 仍返回 `this`。
- 切片是**新矩阵**（拷贝），不是视图；改切片不影响原矩阵。
- `inverse` / `norm` 是纯 SL 循环，大矩阵（数百阶以上）请先测性能再决定是否使用。

---

## 6. 通用注意事项

1. 所有新增 API 都在 `Math` 命名空间下，`import Math;` 后直接写类名。
2. 错误风格分两类：**Formula / Validate 走错误值与批量收集（不抛）**；**`evalStrict` / `assertTrue` / 契约包装器抛异常**，需 `label { } catch { }`。
3. 浮点比较请用误差界（`near` / `Interval.contains` / 显式 `abs(a-b) < tol`），不要直接 `==`。
4. 位置绑定（`check1/2/3`）依赖规则公式的变量书写顺序，重排公式会改变实参含义。
