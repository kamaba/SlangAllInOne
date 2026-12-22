# data（数据类型）

`data` 是一种轻量的数据结构定义方式，更接近 C# 里的 `struct` / 纯数据载体。它的成员声明风格接近 `class`，但用途更偏向于描述结构化数据、配置数据以及数据字面量。

`data` 的定位：

- 只用于提供数据，不提供函数行为
- 内部不支持定义成员函数 / 普通函数
- 重点是结构、成员值、结构匹配、打印与比较

### 什么时候用 data（适用场景速查）

判断标准一句话：**数据本身是主体**——比较、复制、打印都以"里面的数值"为准，且这组数据不需要挂函数行为，就用 `data`。四类典型场景（每类在 `test/BaseTest/DataTest.sl` 中都有对应的可运行用例）：

| 你手里的数据 | 推荐写法 | 参见 |
|---|---|---|
| **临时数据**：函数里临时拼几个字段，用完即弃，不值得专门定义类型 | 局部声明匿名 data：`data pair = { nested = { a = 20, b = 30 }, tag = "pair" }` | 3.5 |
| **相同格式的纯数据**：多处出现同一套字段组合（每条成绩都是 id/math/english/physics） | 具名 data：`data ScoreData { ... }`，实例间 `==` 按每个成员的值判等 | 3.2、6 |
| **本质是"里边数值"的数据**：字段全是值（标量、数组、嵌套值），没有行为 | 具名 / 匿名 data：`clone()` 按内容复制、`==` 按内容比较、`toString()` 按内容打印 | 5、6 |
| **只读配置 / 全局状态**：集中一组常量、跨调用累积计数 | `const data` / `static data`（成员经类型名读写） | 1 |

反过来说：需要成员函数、继承、多态，或"对象身份"（引用判等）本身有意义时，用 `class`；`data` 是纯值载体。

---

## 1. 基本声明

普通 `data`：

```sl
data UserInfo
{
    id = 0
    name = ""
}
```

只读 `const data`：

```sl
const data Rule
{
    min = 1
    max = 100
}
```

静态 `static data`（单例，成员经类型名直接访问）：

```sl
static data Counter
{
    total = 0
}
```

说明与约束：

- `data` 适合描述一组字段，不强调行为。
- `const data` 应视为只读数据：可以读取 `Rule.min`、`Rule.max`，不应再对其成员重新赋值。
- `static data` 表示静态数据单例，成员经类型名访问；非 `const` 的静态 `data` 允许静态写入，`const` 静态 `data` 写入会报错。
- 修饰符使用范围：`static` / `const` 这类类型级修饰仅 `data`（与 `enum` 的 `const`）允许——`static` 是 `data` 独有，`const` 不允许出现在 `class` / `interface` 上。

---

## 2. 成员声明形式

`data` 内部可以像 `class` 字段一样声明成员，也可以使用数组字面量、对象字面量，以及嵌套 `data` 字面量。

支持的核心成员值类型：

- 常数：`int`/`int8`/`int16`/`int32`/`int64`/`uint`/`string`/`bool`/`float`/`double` 等
- 数组：`[]`
- 匿名对象 / 匿名 data：`{}`
- 具名 `class` 实例：`ClassName(){}`
- 具名 `data` 实例：`DataName(){}`
- `enum` 值：`EnumName.Member`

### 2.1 标量成员

```sl
data UserInfo
{
    id = 0
    name = "guest"
    enabled = true
}
```

数字字面量默认按 `int32` 推导，只有加了后缀/显式类型才会确定更多类型。

### 2.2 数组成员

直接用 `[]` 初始化数组成员，数组内部可以再放常数、数组、匿名 data、具名 data / class / enum 等：

```sl
data ScoreInfo
{
    scores = [100, 98, 87]
    tags = ["math", "final", "top"]
}

data GroupInfo
{
    matrix = [[1, 2], [3, 4]]
    students = [
        { name = "A", age = 18 },
        { name = "B", age = 19 }
    ]
}
```

### 2.3 对象成员

用 `{}` 表示一个匿名对象结构，内部可以继续包含数组或子对象：

```sl
data StudentRecord
{
    sid = 0
    name = ""
    profile = { grade = 3, rank = 1 }
}

data ComplexProfile
{
    profile = {
        grade = 3
        rank = 1
        contact = {
            city = "Shenzhen"
            zip = 518000
        }
        subjects = ["math", "physics"]
    }
}
```

### 2.4 嵌套 data 成员

可以把另一个 `data` 当作成员值来初始化，也支持直接写匿名 `data`：

```sl
data MetaInfo
{
    level = 1
    passed = false
}

data StudentRecord
{
    sid = 0
    name = ""
    meta = MetaInfo(){ level = 2, passed = true }
}

data A
{
    nd = {
        a = 20
        b = 30
    }
}
```

### 2.5 class / data / enum 成员

`data` 的成员值也支持具名 `class`、具名 `data`、`enum`：

```sl
class CC { va = 100 }

data A
{
    cc = CC(){ va = 200 }
}

data DA { a = 20 }
data B
{
    vb = DA(){ a = 30 }
}

enum DataKind { Base = 1, Advanced = 2 }
data C
{
    kind = DataKind.Advanced
}
```

### 2.6 组合示例

```sl
data MetaInfo
{
    level = 1
    passed = false
}

data FullStudentRecord
{
    sid = 0
    name = ""
    scores = [95, 88, 91]
    profile = {
        grade = 3
        rank = 5
        address = {
            city = "Shenzhen"
            zip = 518000
        }
    }
    awards = [
        { name = "Math", year = 2024 },
        { name = "Physics", year = 2025 }
    ]
    meta = MetaInfo(){ level = 2, passed = true }
}
```

---

## 3. 初始化方式

`data` 的初始化方式与 `class` 对象很接近：3.1–3.3 是三种基本构造方式，3.4 是静态成员访问，3.5 是局部匿名（临时数据）声明，3.6 是作为函数参数/返回值的用法。

### 3.1 先声明，再 `new()`

```sl
StudentRecord a = new()
a.sid = 10
a = { sid = 11, name = "next" }            # 整体重赋值
a = StudentRecord(){ sid = 12, name = "final" }
```

非 `const` 的 `data` 对象，`new()` 之后允许成员重写，也允许整体重赋值。

### 3.2 直接使用 `DataName(){ ... }`

```sl
StudentRecord b = StudentRecord(){ sid = 2, name = "n2" }
```

### 3.3 先声明，再赋值 `{ ... }`

```sl
StudentRecord d = { sid = 4, name = "n4" }
```

### 3.4 静态 data 的访问

顶层静态 `data` 的成员可直接经类型名访问与改写（非 `const` 时）：

```sl
Counter.total = 10
```

`const data` / `const` 静态 `data` 不允许上述修改行为。

### 3.5 局部匿名 data（临时数据）

不必预先定义类型，在函数体内直接 `data 变量名 = { ... }` 声明一个匿名结构，适合"临时拼一组字段、用完即弃"的场合：

```sl
data pair = {
    nested = { a = 20, b = 30 },
    tag = "pair"
}

global.println(pair.tag)      # 读成员
pair.nested.a = 21             # 直接改写（含嵌套成员）
global.println(pair.toString())
```

要点：

- 匿名 data 的字段以逗号分隔，可以换行书写，字段之间允许夹注释（`DataTest.sl` 的 `anonSame2` 在字段间夹了 `# aaaa`）。
- 支持任意深度嵌套：`nested = { a = 20, b = 30 }` 内部还可以继续嵌 `{ ... }`（如 `StudentRecord.profile.address`）。
- 声明出来的对象可读、可写、可 `toString()`，也能整体参与 `==` / `!=` 比较。
- 匿名 data 还可以作为数组成员，形成"一批同格式记录"：`awards = [ { name = "Math", year = 2024 }, { name = "Physics", year = 2025 } ]`。
- 两个"同格式"（成员名、类型、顺序一致）的匿名 data 之间可以直接 `==` 比内容（规则见第 6 节）。
- 它只在本作用域内存在、用完即弃——这正是"临时数据"的定位。

### 3.6 data 作为函数参数与返回值

具名 `data` 可以作为强类型形参 / 返回值，函数体内直接读写成员：

```sl
static int calcScoreTotalByParam(ScoreData sd)
{
    ret int(sd.math + sd.english + sd.physics)
}

ScoreData s = ScoreData(){ id = 301, math = 91, english = 92, physics = 93 }
sum = calcScoreTotalByParam(s)        # -> 276
```

也可以先装进 `var`，再用 `as` 转回具名 data：

```sl
var anyScore = ScoreData(){ id = 77, math = 88, english = 99, physics = 66 }
ScoreData scoreOk = anyScore as ScoreData      # 类型匹配 -> 得到实例
MetaInfo  metaFail = anyScore as MetaInfo      # 类型不匹配 -> null
```

> 说明：把匿名 data 直接传给无类型形参（在函数体内 `.成员` 读写）当前为待定用法，在 `DataTest.sl` 中处于禁用块（`#! ... !#`）内；需要传递结构化数据时，优先用具名 data 传参，或用 `var` + `as` 转换。

---

## 4. 链式读取与成员写入

`data` 支持链式读取内部成员值，包括匿名对象链、具名 `data` 链、`class` 成员链、`const data` 成员链：

```sl
city = StudentRecord.profile.address.city
level = StudentRecord.meta.level
passLine = ScoreRule.passLine
```

链式读取同样适用于实例与局部匿名 data：

```sl
data pair = { nested = { a = 20, b = 30 }, tag = "pair" }
val = pair.nested.a
```

成员写入（含嵌套匿名成员的链式写入）：

```sl
StudentRecord sr = new()
sr.sid = 900
sr.anondatax.a = 515             # 一直写进匿名嵌套成员

ScoreData rw = new()
rw.math = rw.math + 1            # 读出来计算再写回
```

---

## 5. 自带系统方法

### 5.1 clone

```sl
StudentRecord sr = new(){ sid = 1 }
srClone = sr.clone()                 # 克隆，底层直接复制数据
```

### 5.2 toString() / toJson() / toJsonPretty()

```sl
StudentRecord sr = new(){ sid = 7 }
str  = sr.toString()                 # 结构化文本输出
json1 = sr.toJson()                  # 紧凑 JSON
json2 = sr.toJsonPretty()            # 缩进美化 JSON
```

`toJson()` 返回紧凑 JSON 文本；`toJsonPretty()` 返回缩进美化版。映射规则：标量映射为数值/布尔/字符串；`enum` 映射为底层的整数值；嵌套 `data` 递归展开为 `{}`；数组映射为 `[]`；`null` 成员映射为 `null`。

### 5.3 JSON 反序列化（BaseJson.toData）

已有 `BaseJson` 实例可反向还原出已定义的 `data` 实例：

```sl
BaseJson j = BaseJson.fromData(s)      # 或 BaseJson(text) 解析文本

JtSample back = j.toData<JtSample>()   # 模板实参即目标类型，返回强类型
var back2 = j.toData("JtSample")       # 显式类型名：返回 object
var nil  = j.toData("NoSuchType")      # 未知类型名 -> null
```

反向还原规则：对象节点按成员名匹配写入（标量 / string / enum 按底层值 / 嵌套 data / 数组均可还原）；JSON 中多余成员忽略；缺失成员保持 `data` 默认值。

> 说明：`object as DataName`（转换为 data 类型）当前不推荐用于强类型还原，请用 `j.toData<DataName>()`。

---

## 6. 比较与打印

两个 `data` 使用 `==` / `!=` 比较时，按"结构 + 成员数据内容"判定相等，而不是比较引用：

- 同引用优先快速判等；
- 一边匿名 `data`、另一边具名 `data`：直接不相等；
- 两边都是匿名 `data`：先比结构（成员数量），再比成员定义（名称/类型/顺序），最后比成员值（支持嵌套递归比较）；
- 两边都是具名 `data`：先类型一致，再比成员值。

除 `==` / `!=` 运算符外，还有四个系统函数从不同维度比较两个 data（注册于 `Core`，实现在 C VM `data_system_method.c`，语义详见 [system_method.md](./system_method.md)）：

| 函数 | 比较维度 |
|---|---|
| `DataAllEqual(a, b)` | 定义类型（RuntimeClass id）相同且实例成员缓冲区一致 |
| `DataTypeEqual(a, b)` | 结构形状一致（成员数量、各成员格式形状相同，不要求类型 id 相同） |
| `DataNameAndTypeEqual(a, b)` | 字段名与各字段类型签名一致 |
| `DataDataEqual(a, b)` | 字段名对齐后成员数据值一致（数值可按宽化规则兼容） |

日常判定"值相等"直接用 `==` 即可；需要只看"形状"（`DataTypeEqual`）或只看"值"（`DataDataEqual`）等细分维度时才用上表函数。

"相同格式的纯数据"的典型比较写法：

```sl
ScoreData sameA = { id = 1, math = 10, english = 20, physics = 30 }
ScoreData sameB = ScoreData(){ id = 1, math = 10, english = 20, physics = 30 }
ScoreData diffC = new(){ id = 2, math = 10, english = 20, physics = 30 }
# sameA == sameB -> true（每个成员的值都相同）
# sameA != diffC -> true（id 不同，按内容判出差异）

data typedA = { code_ttb = 7, title = "ok" }
data typedB = { code_ttb = 7, title = "ok" }
# typedA 与 typedB 格式完全一致：DataTypeEqual / DataDataEqual / == 均可用
```

```sl
data Book { name = "ok", price = 25 }
Book a = { name = "ok1" }
Book b = { name = "ok" }
Book c = new()
# a == b 为 false（内容不同）
# b == c 为 true（结构与内容相同）
```

打印 `data` 时输出包含字段名与字段值的结构化结果（JSON 风格，如 `{"id": 77, "math": 88, "english": 99, "physics": 66}`），嵌套 data 与数组会递归展开，而不是打印类型名或地址。

---

## 7. 约束

`data` 比 `class` 更强调结构，因此约束也更严格：

- `data` 不支持继承，不能使用 `extends`。
- `data` 不定义方法，通常只包含成员变量。
- `const data` 视为只读结构，不应再修改成员。
- 静态 `data` 的类型名不能当普通值来用：`StudentRecord a = StudentRecord`、`a = StudentRecord` 都不允许；需要副本时用 `StudentRecord.clone()`。
- 不能对静态 `data` 的类型名整体赋值：`ScoreRule = { passLine = 61 }` 不允许。
- 匿名 data 直接传无类型形参的用法当前处于待定状态（见 3.6 的说明）。

---

## 8. 与 bind 配合

`bind` 可以把一个或多个 `data` 结构绑定到 `class` / `interface` 上，详见 [bind.md](./bind.md)。如果多个被绑定的 `data` 中存在同名字段，应当在目标类型中显式消除歧义。

---

## 9. 使用技巧与注意事项

1. **数字成员默认 `int32`**：未加后缀/显式类型的数字字面量按 32 位整数处理；需要其它类型时加后缀（`L` / `f` 等）或写显式类型。
2. **匿名结构用逗号分隔字段**：匿名 `data` 的字段以逗号分隔。
3. **优先用 `toJson()` 做结构化输出**：比 `toString()` 更适合机器解析；反序列化用 `BaseJson.toData<类型>()`。
4. **`const data` 用于配置**：把一组常量配置定义为 `const data`，既集中又只读，引用时像访问普通字段。
5. **整体重赋值需非 `const`**：只有非 `const` 的 `data` 对象才允许 `a = { ... }` 这种整体重赋值。
6. **比较看内容不看引用**：`data` 的 `==` 比较内容，适合做"值相等"判断，不必逐字段比对。
7. **临时数据用局部 `data` 声明**：一次性结构不必定义类型，`data pair = { ... }` 声明即用、离开作用域即弃（见 3.5）。
8. **同格式纯数据直接用 `==`**：无论 `new()`、`DataName(){...}` 还是 `{...}` 构造出的实例，只要格式一致，判等就是比每个成员的值（见 6）。
9. **值主体场景选 `data` 不选 `class`**：当"数据其实就是里面那些数值"（比较、复制、打印都以内容为准）且不需要行为时，`data` 的值语义最贴合；需要行为、继承、引用身份时才用 `class`。
