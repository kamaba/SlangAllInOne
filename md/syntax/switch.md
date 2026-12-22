# switch 分支

`switch` 是**语句**：拿一个源值依次匹配 `case`，执行第一个命中的 case 体后退出。它支持常量、多值、类型（`is`）和枚举匹配；默认没有 C 风格贯穿。`next` 是显式的“继续匹配后续 case”，**不是**无条件执行下一个 case 体。

> `switch` 目前不能作为表达式返回值：`result = switch ... { case ... { tr ... } }` 与 `case 90..100` 范围匹配均未实现，见第 5 节。

---

## 0) 速查

- 基本形式：`switch 表达式 { case 模式 { ... } default { ... } }`，`default` 可选；源表达式可加括号写成 `switch(表达式)`。
- `case` 模式：单值 `case 1` / `case "red"` / `case true` / `case 1.5`；多值 `case 1,2,3`（**只支持逗号**，`|` 不再是分隔符）；类型 `case is ClassName [变量名]`；枚举成员 `case Color.Red`。
- 命中一个 case 后自动跳出 switch，**不需要 `break`**；没有匹配且没有 `default` 时，直接执行 switch 后面的语句。
- `next` 写在 case 体末尾：本 case 体执行完后，用**原源值**从下一个 case 开始重新匹配。后续 case 的条件会重新判断，只有再次命中的 case 才会执行。
- `next` 应直接写在 case 体的**顶层末尾**。当前前端靠扫描 case 体顶层语句识别贯穿标记，写在嵌套 `if` / 块里不保证生效。
- **`next` 受循环优先规则约束**：若 switch 位于 `for` / `while` / `dowhile` 内，`next` 绑定最近循环，等价 `continue`，不会触发 switch 贯穿。循环里想跳过本次迭代请直接写 `continue`。
- 类型匹配推荐 `case is ClassName [变量名]`；旧式 `case ClassName 变量名` 解析器仍接受，但新代码不要使用。
- 枚举 case 不支持绑定变量，如 `case Color.Red n` 不会得到可用变量。
- 范围匹配、`tr` 返回值和 switch 表达式均未实现。

权威用例：`SLangCore/test/BaseTest/SwitchTest.sl` 的 `nextCaseTest`、`typePatternIsTest`、`enumValueTest` 等。

---

## 1) 基本语法

### 1.1 常量值匹配

```sl
class SwitchValueDemo
{
    static demo(int day)
    {
        switch day
        {
            case 1{ global.println("Monday") }
            case 2{ global.println("Tuesday") }
            case 3{ global.println("Wednesday") }
            case 6, 7{ global.println("Weekend") }
            default{ global.println("Invalid day") }
        }
    }

    static demoString(string color)
    {
        switch color
        {
            case "red"{ global.println("red") }
            case "green","blue"{ global.println("green or blue") }
            default{ global.println("other color") }
        }
    }

    static demoBool(bool ok)
    {
        switch ok
        {
            case true{ global.println("ok") }
            case false{ global.println("failed") }
        }
    }

    static demoFloat(Num v)
    {
        switch v
        {
            case 1.5,2.5{ global.println("1.5 or 2.5") }
            default{ global.println("other value") }
        }
    }
}
```

`case` 体必须写 `{}` 块；`default` 可以省略。命中后不需要写 `break`。

### 1.2 多值 case

多值用**逗号**分隔，**只有逗号这一种写法**：

```sl
class SwitchMultiDemo
{
    static demo(int i)
    {
        switch i
        {
            case 1, 2, 3{ global.println("low") }
            case 4,5,6{ global.println("middle") }
            default{ global.println("other") }
        }
    }
}
```

多值列表里写的是**编译期常量**：整数 / 浮点数（`Number`）、字符串（`String`）、布尔值（`BoolValue`），并且**同一个 case 内各元素类型必须相同**。不要写变量或表达式；混类型（如 `case 1, "1"`）会编译报错。

> `|` 不再是 case 多值分隔符：`case 1|2|3`、`case 1||2` 都会编译报错（`|` 本身是按位或运算符，写在 case 头里极易误读），请统一改写成逗号。`case is ClassName` 形态同样不接受任何多值分隔符（`case is Dog|Cat`、`case is Dog,Cat` 都报错），要匹配多个类型请写多个 case。

---

## 2) 类型匹配（`case is`）

### 2.1 规范写法

```sl
case is ClassName
case is ClassName 变量名
```

`case is ClassName 变量名` 会在 case 体内注册一个绑定变量；该变量只在这个 case 体内可用。无绑定变量的 `case is ClassName` 也可以单独使用。

```sl
class Animal
{
    name = "Animal"
}
class Dog extends Animal
{
    dogName = "Dog"
}
class Cat extends Animal
{
    catName = "Cat"
}

class SwitchTypeDemo
{
    static demo(Animal a)
    {
        switch a
        {
            case is Dog d
            {
                global.println("Dog: " + d.dogName)
            }
            case is Cat c
            {
                global.println("Cat: " + c.catName)
            }
            case is Animal
            {
                global.println("Animal: " + a.name)
            }
            default
            {
                global.println("unknown")
            }
        }
    }
}
```

继承关系按 `is` 语义判断：基类 case 也会命中子类实例。因此把**更具体的类型写在前面**；基类 case 写后面兜底，通常不需要 `next`。

### 2.2 内建类型

内建类型同样可用 `case is`：

```sl
class SwitchBuiltinTypeDemo
{
    static demo(int n, string s)
    {
        switch n
        {
            case is int{ global.println("n is int") }
            case is string{ global.println("n is string") }
            default{ global.println("n is unknown") }
        }

        switch s
        {
            case is int{ global.println("s is int") }
            case is string{ global.println("s is string") }
            default{ global.println("s is unknown") }
        }
    }
}
```

> 旧式 `case ClassName 变量名` 解析器仍接受，但本文档统一使用 `case is ...`；`case ClassName 变量名` 不要在新代码中继续扩散。

---

## 3) 枚举匹配

枚举成员写法是 `case 枚举类型.成员名`：

```sl
enum SwitchColor extends int
{
    Red = 1
    Green = 2
    Blue = 3
}

class SwitchEnumDemo
{
    static demo(SwitchColor color)
    {
        switch color
        {
            case SwitchColor.Red{ global.println("Red") }
            case SwitchColor.Green{ global.println("Green") }
            case SwitchColor.Blue{ global.println("Blue") }
            default{ global.println("unknown color") }
        }
    }
}
```

枚举 case 只做成员匹配，**不支持**在成员后面接绑定变量，例如 `case SwitchColor.Red n` 不会注册 `n`。需要携带数据时，把数据放到枚举以外的对象或变量中。

---

## 4) `next`：继续匹配后续 case

### 4.1 语义

默认情况下，case 体执行完就跳到 switch 末尾。写 `next` 后，编译器会在 case 体之后发射一次新的分发：

1. 使用**原 switch 源值**（源表达式只求值一次）。
2. 从当前 case 的**下一个 case** 开始重新判断条件。
3. 命中的后续 case 执行；都不命中则进入 `default`（若有），否则退出 switch。

所以 `next` 不是 C 风格 fallthrough 的“无脑执行下一块”，而是“重新跑一遍后面的匹配表”。

下面的例子来自 `SwitchTest.sl` 的 `nextCaseTest`，最能说明差异：

```sl
class SwitchNextDemo
{
    static demo(int m)
    {
        switch m
        {
            case 1
            {
                global.println("case 1 hit, then next")
                next
            }
            case 1
            {
                global.println("case 1 (second) hit via next")
            }
            case 2
            {
                global.println("case 2 hit")
            }
            default
            {
                global.println("default hit")
            }
        }
    }
}
```

- `m = 1`：先执行第一个 `case 1`，`next` 后重新判断后面的 case；第二个 `case 1` 命中并输出。`case 2` 和 `default` 不执行。
- `m = 2`：直接命中 `case 2`，没有 `next`，所以不再往下匹配。
- 把第一个 case 里的 `next` 去掉后，`m = 1` 只会输出第一行。

### 4.2 典型用途：先做通用处理，再让更具体的 case 处理

```sl
class SwitchNextTypeDemo
{
    static demo(Animal a)
    {
        switch a
        {
            case is Animal
            {
                global.println("common handling: " + a.name)
                next
            }
            case is Dog d
            {
                global.println("Dog specific: " + d.dogName)
            }
            case is Cat c
            {
                global.println("Cat specific: " + c.catName)
            }
            default
            {
                global.println("no more specific case")
            }
        }
    }
}
```

传入 `Dog()` 时：基类 case 命中并做通用处理，`next` 后重新匹配，后续的 `case is Dog d` 命中并做具体处理。若没有更具体的 case 命中，则进入 `default`。

多数情况下，把具体 case 写在基类 case 前面更简单；`next` 适合确实需要“通用处理 + 后续再匹配”的场景。

### 4.3 放置与作用域规则

- `next` 应作为 case 体的**顶层最后一条语句**。当前前端通过扫描 case 体顶层语句来设置贯穿标记；嵌在 `if` 或其他块里的 `next` 不保证被识别为 switch 贯穿。
- `next` 只能出现在 `switch case` 体内或 `for` / `while` / `dowhile` 循环体内；两者都不存在时会编译报错。
- `break` 在 case 体内用于跳出 switch；若 case 体嵌在循环里，`break` 绑定到最近循环。
- `next` 后重新执行的是**case 头部匹配**，不会重新执行 switch 源表达式，也不会重复执行已经执行过的 case 体。

### 4.4 循环优先：有外围循环时 `next` 等于 `continue`

`next` 绑定遵循“最近外围优先”：如果 case 体位于循环内，最近外围是循环而不是 switch，此时 `next` 等价 `continue`，跳回循环下一轮，**不会**继续匹配后续 case。

```sl
class SwitchNextInLoopDemo
{
    static demo(int i)
    {
        while i < 5
        {
            i += 1
            switch i
            {
                case 2
                {
                    continue   # 明确跳过本次循环；不要写成 next 期待 switch 贯穿
                }
                case 2
                {
                    global.println("won't be reached by switch next")
                }
            }
        }
    }
}
```

在循环里想表达 switch 贯穿，先把值带出循环或重构判断；直接写 `continue` 表达循环跳转，避免歧义。

---

## 5) 尚未实现 / 不要使用

### 5.1 switch 表达式与 `tr`

`tr` 是词法保留字，但分支返回值和 switch 表达式都没有实现。下面代码**不受支持**，不要复制：

```sl
# 不支持：switch 作为表达式
result = switch value
{
    case 1{ tr 10 }
    case 2{ tr 20 }
    default{ tr 0 }
}
```

需要在分支中产出值时，用函数 `ret` 返回，或改用三元表达式 / `if`。

### 5.2 范围匹配

范围 case 尚未实现，下面写法**不受支持**：

```sl
# 不支持：范围匹配
switch score
{
    case 90..100{ global.println("A") }
    case >=80 && <90{ global.println("B") }
}
```

目前请枚举离散值，或改用 `if` 条件判断。

### 5.3 枚举 case 绑定变量

`case SwitchColor.Red n` 不会注册 `n`；这不是值绑定语法。需要类型绑定请用 `case is ClassName n`。

---

## 6) 完整示例

```sl
Project
{
    enum SwitchColor extends int
    {
        Red = 1
        Green = 2
        Blue = 3
    }

    class Animal
    {
        name = "Animal"
    }
    class Dog extends Animal
    {
        dogName = "Dog"
    }
    class Cat extends Animal
    {
        catName = "Cat"
    }

    static Main()
    {
        int day = 7
        switch day
        {
            case 1, 2, 3, 4, 5{ global.println("weekday") }
            case 6,7{ global.println("weekend") }
            default{ global.println("invalid day") }
        }

        SwitchColor color = SwitchColor.Green
        switch color
        {
            case SwitchColor.Red{ global.println("color: Red") }
            case SwitchColor.Green{ global.println("color: Green") }
            case SwitchColor.Blue{ global.println("color: Blue") }
        }

        Animal a = Dog()
        switch a
        {
            case is Dog d{ global.println("Dog: " + d.dogName) }
            case is Cat c{ global.println("Cat: " + c.catName) }
            case is Animal{ global.println("Animal: " + a.name) }
            default{ global.println("unknown animal") }
        }

        int m = 1
        switch m
        {
            case 1
            {
                global.println("value case 1 -> next")
                next
            }
            case 1{ global.println("value case 1 again via next") }
            case 2{ global.println("value case 2") }
            default{ global.println("value default") }
        }
    }
}
```

输出节选：

```text
weekend
color: Green
Dog: Dog
value case 1 -> next
value case 1 again via next
```

---

## 7) 相关源码与参考

- `SLangCore/test/BaseTest/SwitchTest.sl`：各 case 形态与 `next` 行为的回归测试。
- `source/Core/Statements/MetaSwitchStatements.cs`：case 绑定变量与 `isContinueNext` 标记。
- `source/IR/IRStatements/IRSwitchStatements.cs`：主分发与 `next` 后的重新分发。
- `source/Core/Statements/MetaBreakContinueGoStatements.cs`：`next` / `break` / `continue` 的最近外围绑定规则。
- `source/IR/IRStatements/IRBlockStatements.cs`：`next` 在循环中的 `continue` 发射逻辑。

本文示例以当前编译器与上述测试为准；旧文档中的 `tr` 返回值、范围匹配与枚举绑定示例均已移除。
