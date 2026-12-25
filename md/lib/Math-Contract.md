# Math 契约检查（`@Require` / `@Ensure`）

把"前置条件 / 后置条件"直接挂在方法上，由运行时自动检查——不用手写包装器。

```slang
import Std;
import Math;

class Account
{
    @Require("amount > 0")
    @Ensure("result >= 0")
    public Int32 withdraw( Int32 amount, Int32 balance )
    {
        ret balance - amount
    }
}
```

- `@Require("规则")`：方法**进入时**检查，规则里可引用**形参名**。
- `@Ensure("规则")`：方法**正常返回时**检查，规则里可引用形参名与 `result`（返回值）。
- 规则就是一条 `Math.Formula` 公式（可用 `+ - * / %`、比较、逻辑、`&&` / `||`、内建函数）；
  求值结果为 0 视为不成立。

---

## 1. 两种违规语义

| 模式 | 开关 | 行为 |
|---|---|---|
| 软语义（默认） | `Contract.hardAbort = false` | 违规**记录**进 `Contract` 静态表，宿主方法**照常执行**并正常返回 |
| 硬中止 | `Contract.hardAbort = true` | 违规仍先记录；宿主方法体**不执行**，异常 `ContractError` 传播给**调用方** |

```slang
Contract.hardAbort = true      # 全局开关（进程级静态字段）
```

### 硬中止细节

- `@Require` 违规：宿主方法体**完全不执行**（方法内的副作用不会发生）；该方法的 `@Ensure` **不再判定**。
- `@Ensure` 违规：方法体**已经执行完**，返回值被丢弃，异常照常传播给调用方。
- 异常类型是 `enum ContractError extends Error { Require = 1, Ensure = 2 }`，
  调用方用 `label { try 调用 } catch ContractError e { }` 捕获：

```slang
Contract.hardAbort = true
Account lvA = Account()
bool lvCaught = false
label block
{
    Int32 lvNeg = 0 - 5
    try lvA.withdraw( lvNeg, 100 )
}
catch ContractError e
{
    lvCaught = true
}
```

- 未捕获时与普通未捕获异常一致：运行终止，调用点之后的语句不再执行。
- 违规记录**始终**先落表，硬中止后仍可用 `Contract.violationCount()` / `violationAt(i)` 查诊断信息。

---

## 2. 可用方法与签名

### 契约 attribute

| 写法 | 判定时点 | 可引用 |
|---|---|---|
| `@Require("规则")` | 方法进入 | 形参名 |
| `@Ensure("规则")` | 方法正常返回 | 形参名 + `result` |

### `Contract` 门面（静态）

| 签名 | 说明 |
|---|---|
| `static bool hardAbort` | 违规语义开关；默认 `false`（软语义） |
| `static Int32 violationCount()` | 当前累计违规条数 |
| `static ContractViolation violationAt( Int32 i )` | 第 `i` 条违规记录 |
| `static List<ContractViolation> all()` | 全部违规记录 |
| `static void record( ContractViolation v )` | 手工登记一条违规 |
| `static void clear()` | 清空记录（计数归零） |
| `static string summary()` | 汇总串（逐条 `toString()`，测试 / 日志用） |

### 规则编译缓存（静态）

同一条规则串在多个使用点、多个宿主类上**只编译一次**，重复使用走缓存。

| 签名 | 说明 |
|---|---|
| `static Int32 cacheSize()` | 当前缓存的规则条数 |
| `static Int32 compileCount()` | 累计实际编译次数 |
| `static Int32 cacheHits()` | 累计命中缓存次数 |
| `static void clearCache()` | 清空缓存（已创建的契约实例不受影响，仍可继续判定） |

```slang
Contract.clearCache()
Account lvA = Account()      # @Require("amount > 0") 编译一次
Vault  lvV = Vault()         # 同样的规则串 → 命中缓存
# cacheSize() == 1，compileCount() == 1，cacheHits() >= 1
```

- 缓存按**规则串原文**去重：规则串不同（哪怕语义等价）即各编译一次。
- 缓存是进程级静态表，长期运行的服务如需回收内存可显式 `clearCache()`。

### `ContractViolation` 字段

| 字段 | 说明 |
|---|---|
| `Int32 kind` | `1` = Require，`2` = Ensure |
| `string rule` | 规则原文 |
| `string message` | 失败原因（`rule failed` / `rule invalid` / `evaluation error: …`） |
| `string model` | 反例模型串，形如 `lo=1, hi=0`（绑定到的实参 / 返回值快照） |
| `string hostClass` / `string hostMethod` | 宿主类名 / 方法名 |

`toString()` 输出形如：`[Contract] requires Account.withdraw rule={amount > 0} msg=rule failed model={amount=-5}`。

### 错误类型

```slang
enum ContractError extends Error
{
    Require = 1
    Ensure = 2
}
```

---

## 3. 规则怎么写

- 变量名 = 宿主方法的**形参名**；`@Ensure` 额外可用 `result`。
- 只支持**数值 / 布尔**取值：非数值实参（string / object 等）取不到数值 → 该变量不绑定 →
  求值报 Unbound，**记一条违规**（不会静默当 0）。
- 规则串编译失败（语法错）→ 记 `rule invalid` 违规，不崩溃。
- 规则为**非布尔表达式**（如 `a + b`）→ 按 `== 0.0` 判失败（当前无法静态判定"非布尔"）。
- `@Ensure` 用在 `void` 方法上 → `result` 取不到，记 Unbound 违规。
- **多返回值方法**上 `@Ensure` 同样**不绑定 `result`**（当前语法下也写不出多返回值方法）——需要判定返回值时请用单返回值方法。
- 方法**抛异常**时 `@Ensure` **不判定、也不记违规**（异常路径没有正常返回值）；异常照常传播给调用方。
- `&&` / `||` 条件链建议不超过 2 个运算符（SL 解析限制）。

---

## 4. 使用技巧与已知坑

1. **先软后硬**：默认软语义便于观察全部违规（`Contract.summary()` 一次看全），定位完再切 `hardAbort = true` 做强制。
2. **开关是进程级静态字段**：测试里打开后记得复位 `Contract.hardAbort = false`，否则影响后续用例。
3. **`catch` 绑定值不要与枚举成员做 `==` 比较**（不支持）；需要区分 Require / Ensure 时用 `e.toString()`，或按类型写多个 catch 子句。
4. **只有 `try` 前缀标记的调用才会被 `label{}catch{}` 捕获**。
5. **硬中止下 `@Ensure` 仍会记录违规但不再有第二次判定**：`@Require` 已中止的方法不会跑 `@Ensure`。
6. **实参在方法进入时即快照**：`@Ensure` 里同样可读形参（数值 / 布尔）；引用型实参（对象 / 字符串 / 数组）在后置检查里不可靠，不要在规则里依赖它们。
7. **违规表是进程级静态表**：长期运行的服务需自行 `Contract.clear()`，否则持续增长。
8. 契约 attribute 挂在**方法**上（`EAttributeTarget.Method` + `Runtime` 时点）；类级 / 字段级不适用。
9. **异常路径不产生 ensures 违规**：宿主方法抛异常时，`@Ensure` 直接跳过（既不判定也不记违规）——想验证"异常也要满足后置条件"，需在方法内自行处理后正常返回。
10. **规则串相同即共享编译结果**：跨类复用同一规则串不会重复编译（用 `compileCount()` / `cacheHits()` 可自证）；改了规则串文本即视为新规则。
11. **测试里切换 `hardAbort` 后务必先复位再验证软语义**：硬中止模式下未捕获的违规会直接终止运行（与普通未捕获异常一致），表现为进程静默退出，容易误判成环境问题。
