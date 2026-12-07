# 关键字与语法糖总表

本文汇总 SLang 的关键字、保留字、运算符与语法糖，并给出「写错时的正确写法」。配套代码规范（关键字与 Core 库使用约束）见工程内的代码规范文档。

---

## 1) 关键字总表

以下关键字在词法层直接映射为专用 token，**禁止用作变量名、方法名、类名等任何标识符**。

### 1.1 声明与结构

| 关键字 | 用途 | 详见 |
|--------|------|------|
| `typealias` | 类型别名 | [typealias.md](./typealias.md) |
| `import` / `as` | 导入模块 / 导入别名 | [namespace.md](./namespace.md) |
| `is` / `isnot` | 类型判断 | [express.md](./express.md) |
| `namespace` | 命名空间 | [namespace.md](./namespace.md) |
| `class` / `extends` | 类 / 继承 | [class.md](./class.md)、[extend.md](./extend.md) |
| `interface` | 接口 | [interface.md](./interface.md) |
| `abstract` | 抽象类/方法 | [class.md](./class.md) |
| `enum` | 枚举 | [enum.md](./enum.md) |
| `data` | data 数据类 | [data.md](./data.md) |
| `dynamic` | 动态类型 | [type.md](./type.md) |
| `void` | 无返回 | [function.md](./function.md) |
| `extern` | 外部声明（FFI 体系）；类级显式导出标记（`extern class/data/enum`，恒导出） | [../project/ffi.md](../project/ffi.md)、[class.md](./class.md) §1.5.1 |
| `bind` | 绑定 | [bind.md](./bind.md) |
| `label` | 标签 | [labelgoto.md](./labelgoto.md) |
| `global` / `local` | 工程级全局访问（`global.println()`、`global.data`）/ 文件级局部块 | [global.md](./global.md)、[local.md](./local.md) |

### 1.2 修饰符

| 关键字 | 用途 |
|--------|------|
| `public` / `protected` / `private` | 访问级别 |
| `const` | 常量 |
| `mut` | 可变标注 |
| `final` | 终态（不可继承/覆盖） |
| `static` | 静态（也是编译期条件 `static if` 的前缀，已恢复可用，见 §3.3） |
| `inline` | 内联标记（函数修饰符） |
| `partial` | 分部类 |
| `override` | 覆写 |
| `params` | 变长参数（如 `waitAll(params Array<Task>)`） |
| `tr` | Transience（词法保留；`tr value;` 返回值 / switch 表达式用法暂不实现，禁止作标识符） |

### 1.3 控制流

| 关键字 | 用途 | 详见 |
|--------|------|------|
| `if` / `elif` / `else` | 条件 | [if.md](./if.md) |
| `while` / `dowhile` / `for` / `in` | 循环与遍历 | [forwhiledowhile.md](./forwhiledowhile.md) |
| `out` | 泛型协变标注（`IIterator<out T>`）；`in` 兼作逆变标注 | [template.md](./template.md) |
| `switch` / `case` / `default` | 分支 | [switch.md](./switch.md) |
| `next` | 循环内 = continue；switch case 体内 = 执行完后从下一个 case 重新匹配（有外围循环时循环优先） | [switch.md](./switch.md) |
| `continue` / `break` | 循环控制 | [forwhiledowhile.md](./forwhiledowhile.md) |
| `goto` | 跳转（配合 `label`） | [labelgoto.md](./labelgoto.md) |
| `ret` | 返回语句（见 §3.1；`return` 不是关键字，词法层拦截报错，见 §1.8） | — |

```sl
class MathUtil
{
    static int max(int a, int b)
    {
        if (a > b)
        {
            ret a          # 用 ret 返回，不要写 return
        }
        ret b
    }
}
```

### 1.4 异常

| 关键字 | 用途 | 详见 |
|--------|------|------|
| `try` / `catch` / `finally` | 异常捕获 | [try.md](./try.md) |
| `throw` / `throws` | 抛出 / 函数异常声明 | [try.md](./try.md) |
| `checked` / `unchecked` | 溢出检测上下文 | [try.md](./try.md) |

### 1.5 对象、值与协程

| 关键字 | 用途 |
|--------|------|
| `new` | 实例化 |
| `var` | 类型推断声明 |
| `this` / `base` | 当前实例 / 基类 |
| `null` / `true` / `false` | 字面量 |
| `get` / `set` | 属性访问器。**禁止用作成员名 / 方法名**（词法即报错） |
| `function` | 闭包定义 / 闭包表达式（成员方法声明写作「返回类型 方法名(...)」，不写 `function`） |
| `await` / `spawn` / `yield` | 协程语法糖（见 §3.2） |

### 1.6 类型关键字（保留类型词）

以下词是保留类型词，与 Core 类型类的对应关系如下：

| 类型词 | 实际类型 |
|--------|----------|
| `object` / `Object` | `Object` |
| `long` | `Int64` |
| `byte` | `UInt8` |
| `ulong` | `UInt64` |
| `sbyte` | `Int8` |
| `bool` | `Boolean` |
| `short` | `Int16` |
| `half` | `Float16` |
| `ushort` | `UInt16` |
| `float` | `Float32` |
| `int` | `Int32` |
| `double` | `Float64` |
| `uint` | `UInt32` |
| `string` | `String` |

### 1.7 非词法保留（可作标识符，但有使用限制）

| 词 | 说明 |
|----|------|
| `map` `list` `stack` `hashset` `queue` `tuple` `array` `range` | 小写容器构造糖（见 §3.8）。词法按普通标识符处理：可作局部变量/参数名；**禁止作类成员声明名**（字段/方法/getter/setter，编译报错） |
| `error` `errmsg` | Result 机制保留名，同上禁止作类成员声明名（见 [result.md](./result.md) §7） |
| `async` | 已禁用，按普通标识符处理 |

### 1.8 非本语言关键字（词法层拦截报错）

以下词是其他语言（C/C#/Java/Go/Python/Rust 等）的关键字，但 **SL 没有对应语法**。词法层识别到即报 **Error 并阻断编译**，报错信息会给出改写指引；不会像普通标识符那样流入语义层产生 `Name:xxx not found!` 等误导性报错。

| 拦截词 | SL 正确写法 |
|--------|------------|
| `return` | `ret;` / `ret 表达式;`（[function.md](./function.md)） |
| `foreach` | `for ( x in collection )`（[forwhiledowhile.md](./forwhiledowhile.md)） |
| `using` / `include` | `import`（[namespace.md](./namespace.md)） |
| `elseif` | `elif` |
| `struct` | `data` / `class`（[data.md](./data.md)） |
| `let` | `var` 或显式类型声明（[variable.md](./variable.md)） |
| `raise` | `throw`（[try.md](./try.md)） |
| `lambda` | `function` 表达式或 `x => expr`（§3.4） |
| `def` | 函数直接以名称声明（[function.md](./function.md)） |
| `package` | `namespace`（[namespace.md](./namespace.md)） |
| `impl` | `class` + `extends` / `interface` |
| `trait` | `interface`（[interface.md](./interface.md)） |
| `pub` | `public` |
| `unless` | `if !( ... )`（SL 用 `!` 作逻辑非，没有 `not` 运算符） |
| `until` | `while !( ... )`（同上） |

> 编译器当前对 `unless` / `until` 的报错指引文本仍写着 `if not(...)` / `while not(...)`，但 SL 没有 `not` 运算符，应以 `!` 为准（编译器指引待修正）。

> `@csharp(){}` 等内嵌语言块体内的 `using` / `return` 等**不受上述拦截影响**（块体按原样捕获）。

---

## 2) 运算符与特殊符号

常规算术 / 比较 / 逻辑运算符见 [operator.md](./operator.md)。特殊符号：

| 符号 | 用途 |
|------|------|
| `??` | 空合并：左值为 null 取右值 |
| `?.` | 空条件访问：对象为 null 时短路返回 null |
| `..` | 区间语法糖，构造 `Range`（见 [range.md](./range.md)） |
| `=>` | lambda 表达式（见 §3.4） |
| `!` | 逻辑非（SL 没有 `not` 运算符） |
| `? :` | 三元条件 |
| `@` | 属性前缀：`@Nickname`、`@DllImport` 等（见 [attribute.md](./attribute.md)） |
| `$` | 字符串插值前缀（见 §3.5） |
| `#` | 行注释 |
| `#! ... !#` / `##! ... !##` | 块注释（后者可嵌套） |

> `===` / `!==` **不是合法运算符**，写出来会编译报错；相等判断用 `==` / `!=`，对象逻辑相等用 `equals()`。

---

## 3) 语法糖

### 3.1 语句与控制流糖

| 糖 | 语义 |
|----|---------------|
| `ret` | 从函数返回 |
| `next`（switch case 体内） | case 体执行完后重新匹配后续 case（不写则命中即退出；有外围循环时等价 continue） |
| `tr` | Transience（词法保留；`tr value;` 返回值 / switch 表达式用法暂不实现） |

### 3.2 协程三件套（前端展开为 `Coroutine` 调用）

| 糖 | 展开为 |
|----|--------|
| `yield;` | `Coroutine.yieldNow()` |
| `await expr` | `Coroutine.awaitTask(expr)`；操作数为调用形态且返回非 Task 时，先自动 spawn 再等待 |
| `spawn E` | 函数值变量 → `Coroutine.spawnClosureN(f, 实参...)`；静态方法名 / 实例链 → `Coroutine.spawnClosure0(合成包装闭包)`。立即返回 Task，**不挂起当前协程** |

详见 [coroutine.md](./coroutine.md)。

### 3.3 编译期条件 `static if`（可用）

`static if` / `static elif` / `static else` 是编译期条件编译：条件在编译期求值，只把选中分支接入语句链，未选中分支不参与语义分析与 IR。它是**语句级**构造，写在函数体内（不能用于类成员层裁剪；成员级无条件隔离用 `@Exclude` attribute，整文件剔除用 jsonc `compileFiles.ignore`）。配置值通过 `global.macro.X` 只读访问，详见 [static-if.md](../project/static-if.md)。

### 3.4 表达式糖

| 糖 | 语义 |
|----|------|
| `try? expr` | 异常时返回 null（类型 `T?`） |
| `try! expr` | 意图标注，异常向周围传播（当前实现同 `try`） |
| `a ?? b` | a 为 null 时取 b |
| `a?.member` | a 为 null 时短路返回 null |
| `1..100` | 两端为数字字面量时构造 `Range`；变量端点用 `range(a, b)` |
| `x => expr` | lambda |

详见 [try.md](./try.md)、[range.md](./range.md)。相等判断用 `==` / `!=`（对象为引用比较），逻辑相等用 `equals()`；`===` / `!==` 非法。

### 3.5 字符串插值

```sl
class Point
{
    int a1 = 3
}

class StringDemo
{
    static demo()
    {
        int a4 = 7
        int x = 1
        int y = 2
        Point c1 = new()
        string a = "print a=$a4"          # $变量
        string b = "print c1.a1=$c1.a1"   # $对象.成员
        string c = "sum=${ x + y }"       # ${表达式}
        string d = f"""x=${ x + 1 }"""    # 多行 f 串仅支持 ${expr}
    }
}
```

详见 [string.md](./string.md)。

### 3.6 注释

```sl
# 行注释

#! 块注释
   可跨行
!#

##! 可嵌套块注释
    #! 内层块注释 !#
!##
```

### 3.7 @Nickname 别名

在 Core 内通过 `@Nickname` 注册短别名（编译时在父命名空间注册别名节点）：

| 别名 | 实际类 |
|------|--------|
| `coro` | `Coroutine` |
| `Float8_E4M3` | `Float8` |

Core / Math 下还注册了 `half`、`Decimal`、`BigInt`、`C32`、`Vector2/3/4` 等大量别名，此处仅列举部分。

### 3.8 小写容器构造糖

`map(...)` / `list(...)` / `stack(...)` / `hashset(...)` / `queue(...)` / `tuple(...)` / `array(...)` / `range(...)` 作为**链首裸调用**时，会被展开为对应容器构造（`Map(...)` / `List(...)` …）。`<...>` 是模板参数（缺省时按默认类型推导），`( )` 里是**构造函数实参**（容量 / 数组 / 区间），**不是元素初始值列表**：

```sl
class ContainerDemo
{
    static demo()
    {
        var nums = list<int>()          # List<int>，空表
        nums.add(1)
        nums.add(2)

        var kv = map<string,int>()      # Map<string,int>，空表
        kv.add("a", 1)
        kv.add("b", 2)

        var r = range(0, 10)            # Range<int>，[0,10)
    }
}
```

`list(8)` / `map(8)` 中的 `8` 表示**容量**；带初始值可用 `list(array)`、`list(range(...))`，或构造后逐个 `add()`。

由此带来的命名约束（编译期检查，编译报错）：

1. 这 8 个糖名**禁止作类成员声明名**（字段/方法/getter/setter）——例如成员方法 `map(...)` 的裸调用形式会被糖劫持，永远无法被正常调用，声明即报错；
2. `error` / `errmsg` 是 Result 机制保留名（见 [result.md](./result.md) §7），同样禁止作类成员声明名；
3. 局部变量与参数不受限制（糖只劫持链首裸调用，不影响成员访问 `obj.map(...)` 与变量引用）。

### 3.9 成员变量定义期名称冲突自检

编译器在定义期会对成员名做名称冲突检查，成员名需避开三类名称：

1. **语言关键字**（含基本类型关键字 `int` / `string` / `object` 等）：成员名必须是普通标识符；
2. **当前文件 `import` 下可索引到的类名 / 命名空间名称**：裸名解析时 import 平面先于类成员命中，重名成员会被遮蔽产生歧义。例如 `import Std;` 后成员名不能用 `Std`，`import Std:IO;` 后不能用 `IO` 及 Std 根下的顶层名称；
3. **8 个小写容器构造糖名与 `error` / `errmsg` 保留名**（见 §3.8，LID 11042）。

> jsonc 注入成员（`global.data` / `global.macro` / `dllImports`）走限定名访问（如 `global.dllImport.<alias>`），不参与裸名解析，不受此约束。

---

## 4) 引用 Core 后直接可用的类型

### 4.1 可见性规则

工程 `.jsonc` 通过 `references` 引用 Core（编译包模式，`out/export/Core`）后：

1. **Core 模块根下的类型（含顶层 .sl 声明与 Core 命名空间登记的类）裸短名直接使用，无需 import**——如 `List<Int32>`、`Object`、`Stream<T>`；
2. `Core.` 前缀限定名总是可用，无需 import——如 `Core.List<T>`、`Core.IIterable<T>`；
3. **嵌套命名空间**（Environment）需限定名 `Core.Environment.env`，或 `import Core;` 后写 `Environment.env`（裸 `env` 不可用）；
4. **非 Core 模块**（Std / Math / Tensora 等）的类短名必须 `import`，限定名（如 `Std.Console.X`）可直接用。

### 4.2 基础与值类型

| 分类 | 类型 |
|------|------|
| 根 | `Object`、`Void`、`Boolean`、`Type`、`MetaClass`、`Member`、`Data`(abstract)、`Num`(abstract) |
| 整数 | `Int8`、`Int16`、`Int32`、`Int64`、`UInt8`、`UInt16`、`UInt32`、`UInt64` |
| 浮点 | `Float8`(别名 `Float8_E4M3`)、`Float8_E5M2`、`Float16`、`Float16_Brain`、`Float32`、`Float64` |
| 其他 | `String`、`Range<T:Num>`、`Guid`、`Random`、`Ptr`、`Ptr<T>`、`Memory`、`Result`、`Result<T>`、`Tuple`(共 9 个变体：无参 + T1..T8) |

### 4.3 容器与数据结构

| 分类 | 类型 |
|------|------|
| 容器 | `Array<T>`、`List<T>`、`Map<TKey,TValue>`、`HashSet<T>`、`Queue<T>`、`Stack<T>`、`LinkedList<T>`、`StringBuilder` |
| 树/表 | `Tree<T>`、`TreeNode<T>`、`BinaryTree<T>`、`BinarySearchTree<T>`、`BinaryNode<T>`、`Table` |
| 文本/序列化 | `BaseJson`、`JsonValue`、`BaseCsv`、`BaseToml`、`BaseYaml`、`Serialize`、`Utf8Codec`、`JsonCodec<T>`、`BinaryCodec`、`ProtocalBuffers`（Pb 系）、`Lz4`（`Json` 在 Std 模块，全称 `Std.Text.Json`） |
| 接口 | `IClone`、`IClone<T>`、`IIterator`、`IIterable`、`IIterator<out T>`、`IIterable<T>`、`IList<T>`、`IMap<T1,T2>`、`Iterater`、`Iterater<T>` |

### 4.4 协程与并发

| 类型 | 说明 |
|------|------|
| `Coroutine`（别名 `coro`） | 协程管理器（spawn/waitAll/waitAny…） |
| `Task` | 协程对象（handle/awaitTask/cancel/status/isDead） |
| `CoroutineStatus` | 状态常量类（0=Created…4=Dead） |
| `CoroutineBlockReason` | 阻塞原因常量类（0=None…5=IO） |
| `Channel<T>` | 通道（仅泛型版本，无裸 `Channel`） |

### 4.5 IO 与 Stream

| 分类 | 类型 |
|------|------|
| 字节 | `ByteBuffer`、`ByteStream`(abstract)、`MemoryStream`、`LengthPrefix` |
| Stream | `Stream<T>`(abstract)、`StreamIterator<T>`、`StreamSubscription`、`StreamController<T>`、`StreamSink<T>`、`StreamTransformer<S,T>` |
| Codec | `ChunkedConversionSink<T>`、`Converter<S,T>`、`Codec<S,T>`、`ProtoCodec<T>` |

### 4.6 其他

`Attribute`、`Nickname`、`AOT`、`Error` 及 `CoreError` / `MathOpError` / `BufferError` / `StreamIOError` / `Lz4Error` 等错误枚举；`SeekOrigin` 是定位枚举（非错误枚举）。

> 注意：`_` 下划线开头的实现类（如 `_MapStream<T>`）是 Core 内部私有类，不应在业务代码中使用。

---

## 5) 命名空间

### 5.1 `Core`（模块根）

`Object`、`List<T>` 等直接挂在模块根下，引用后**裸短名直接可用**（见 §4.1）。

### 5.2 `Core.Environment`

| 成员 | 说明 |
|------|------|
| `current` | 当前平台环境 |
| `env` / `custom` / `sys` / `legacy` | 环境变量体系 |
| `OSVersionNumber` | 版本号 |
| `probe` / `Probe*` 系列 | 探测器（ProbeOSVersionNumber / ProbeCpu / ProbeRender…） |
| `Cpu` / `Ai` / `Render` / `Network` / `Script` / `Embedded` / `Device` / `DeviceInfo` / `Override` | 环境域对象 |

详见 [../project/environment-guide.md](../project/environment-guide.md)。

### 5.3 `Core.Environment.Platform`

编译期平台定义枚举与常量：`os` / `osVersion` / `form` / `arch` / `cpu` / `isa` / `device` / `ai` / `render` / `shaderModel` / `network` / `link` / `embedded` / `rtos` / `runtime` / `build` / `endian`（枚举），以及 `DefItem` / `DefKind` / `defs`（定义表）。
jsonc `platform` 段关键字全表见 [../project/environment-guide.md](../project/environment-guide.md)。

---

## 6) 系统方法

系统方法由工程 `.jsonc` 的 `systemCalls[]` 注册（Core.jsonc 约 498 条，涵盖转换、协程、字节缓冲、通道、内存、JSON、Lz4 等），底层名如 `SystemPrintln` / `SystemPrint`；应用层通过标准库包装类调用（如 `Console.println(x)` / `Console.print(x)`），`.sp` 中也可经 `Project{}` 包装成 `global.println(x)`。使用说明见 [system_method.md](./system_method.md)、[global.md](./global.md)。
