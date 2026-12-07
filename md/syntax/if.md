# 条件控制（if / elif / else）

`if` 是**语句**：条件必须为 `bool` 或返回 `bool` 的表达式（含 `is` / `isnot` 类型测试），命中第一个为真的分支后整条链结束。需要用表达式产出值时，用三元运算符 `? :`，二者分工不同。

---

## 0) 速查

- `if boolVar` / `if !boolVar` 可用；`if intVar` / `if str` / `if obj` 这类**非 bool 真值简写未实现**。
- `&&` / `||` **不短路**：右侧一定会被求值；需要短路请改写为嵌套 `if`。
- `is` / `isnot` 可作独立条件，**不能**与 `&&` / `||` 拼在同一个条件里。
- 三元表达式 `a ? b : c` **已支持**（`test/BaseTest/ExpressTest.sl`）。
- `next` / `break` / `continue` 看的是**最近的外围循环或 switch case**，不是看是否写在 if 里；且必须位于块尾。
- **编译期**条件编译是 `static if` / `static elif` / `static else`，见 [../project/static-if.md](../project/static-if.md)。

---

## 1) 基本形式

### 1.1 if

```sl
class IfDemo
{
    static demo(int x)
    {
        if x > 0
        {
            # 条件为真时执行
        }
    }
}
```

### 1.2 if ... else

```sl
class IfElseDemo
{
    static demo(int x)
    {
        if x > 0
        {
            # 真分支
        }
        else
        {
            # 假分支
        }
    }
}
```

### 1.3 if ... elif ... else

```sl
class ElifDemo
{
    static demo(int x)
    {
        if x > 14
        {
            # x > 14
        }
        elif x > 3
        {
            # 3 < x <= 14
        }
        elif x > 1
        {
            # 1 < x <= 3
        }
        else
        {
            # x <= 1
        }
    }
}
```

`elif` 可以跟多个；**命中第一个为真的分支后，后续 `elif` / `else` 不再求值**（`test/BaseTest/IfelseTest.sl` 的 `multiElifChainTest` 验证了 "only first match evaluated"）。需要命中后继续向下匹配时，用 `switch` 的 `next`（见 [switch.md](./switch.md)）。

分支体可以为空、可以单行不写花括号以外的额外内容，也可以嵌套；分支内可以直接 `ret` 提前返回。

---

## 2) 条件表达式可以是哪些形式

| 形式 | 示例 | 说明 |
|------|------|------|
| 比较 | `if x < y`、`if a != null` | `< <= > >= == !=` |
| 逻辑非 | `if !open`、`if !(a > 10)` | `!` 是逻辑非，没有 `not` 运算符 |
| 逻辑与 / 或 | `if a > 0 && a < 10`、`if a == 5 \|\| a == 6` | **不短路**，两侧都求值 |
| 括号 | `if (a + b) > 10` | 可嵌套 |
| 布尔字面量 | `if true`、`if false` | — |
| bool 变量 | `if flag`、`if !flag` | 仅 `bool` 类型可直接作条件 |
| 返回 bool 的调用 | `if want(only, "w1")` | 调用返回非 bool 会编译报错 |
| 类型测试 | `if obj is Dog d`、`if obj isnot string` | 见 §3 |
| 三元产生 bool | `if (a > b ? a : b) > 10` | `?:` 是表达式，不是语句 |

> `if a` 中若 `a` 不是 `bool`（例如 `int`、`string`、对象），编译器报「返回的判断语句并非是 boolean 类型」。数值非零 / 字符串非空的真值语义**尚未实现**。

### 2.1 `&&` / `||` 不短路

```sl
class NoShortCircuitDemo
{
    static demo()
    {
        int n = 1
        if n > 0 || n++ > 0
        {
            # n++ 一定会执行；不要依赖短路避免副作用
        }
    }
}
```

需要“左假则跳过右侧”时，改写为嵌套 `if`：

```sl
class ShortCircuitDemo
{
    static demo(int n)
    {
        bool ok = false
        if n > 0
        {
            ok = n < 100
        }
        # 只有 n > 0 时才会检查 n < 100
    }
}
```

---

## 3) 与 `is` / `isnot` 配合（类型测试）

`is` / `isnot` 是表达式，返回 `bool`，因此可以直接放在 `if` / `elif` 条件里。目标类型可以是类型词（`int`、`string` …）、自定义类、接口或泛型类型。

### 3.1 两种形式

```sl
class Animal { }
class Dog extends Animal { }

class TypeTestDemo
{
    static demo()
    {
        Dog dog = new()
        object obj = dog

        # 形式一：只判断类型，不取绑定变量
        if obj is Dog
        {
            # 命中
        }

        # 形式二：带绑定变量，命中后可直接用转换后的值
        if obj is Dog d
        {
            # d 的类型是 Dog
        }
        elif obj is string s
        {
            # s 的类型是 string
        }
    }
}
```

`isnot` 用法相同，语义取反：

```sl
class IsNotDemo
{
    static demo(object obj)
    {
        if obj isnot string
        {
            # obj 不是 string
        }
    }
}
```

### 3.2 绑定变量的语义

- 编译器先做 `as` 转换并把结果写入绑定变量，再用 `!= null` 得到条件值。
- **转换失败时绑定变量为 `null`**。
- 绑定变量的作用域是**所在语句块**，不只是 if 分支，分支外也可用。
- `isnot` 命中（即类型不匹配）时，绑定变量是 `null`，**不能解引用**。

```sl
class BindingDemo
{
    static demo(object obj)
    {
        bool flag = obj is Dog d
        if flag
        {
            # 这里 d 可用
        }
    }
}
```

### 3.3 泛型与继承链

```sl
class Box<T> { }

class GenericTypeTestDemo
{
    static demo()
    {
        Box<int> b = new()
        object obj = b
        if obj is Box<int> ib
        {
            # ib 的类型是 Box<int>
        }

        Dog dog = new()
        object a = dog
        if a is Animal
        {
            # 沿继承链匹配，Dog is Animal 成立
        }
    }
}
```

### 3.4 规则与陷阱

1. **不能和 `&&` / `||` 混用**：`if a is string s || b is string s2` 是错误写法；`is` / `isnot` 表达式必须独立成句。需要组合时先算成 `bool` 变量再拼。
2. **无关类型编译期即拒绝**：源类型和目标类型必须存在 Same / Child / Parent / Interface / Num 关系之一，详见 [cast.md](./cast.md)。
3. **原始标量对类 / 接口恒失败**，结果为 `null`。
4. `switch case is ClassName [变量名]` 是同类语法，见 [switch.md](./switch.md)。

---

## 4) `next` / `break` / `continue` 在 if 分支里

规则不是“if 内一律禁止”，而是：**最近的外围必须是 `for` / `while` / `dowhile` 循环体或 `switch case` 体，并且跳转语句位于该块末尾**。if 块不会阻断向外查找。

```sl
class JumpDemo
{
    static demo()
    {
        int i = 0
        while i < 10
        {
            i += 1
            if i == 3
            {
                next                # 合法：最近外围是 while
            }
        }
    }
}
```

脱离任何循环 / switch 时，写 `next` 会报错；`break` / `continue` 同理。

---

## 5) 尚未实现 / 不要使用

- **非 bool 真值简写**：`if a`（`a` 为 `int` / `string` / 对象）计划按非零 / 非空解释，当前不可用。
- **`tr value;` 分支返回值**：`int x = if cond { tr 1 } else { tr 2 }` 不支持；`tr` 是词法保留关键字，但该用法尚未实现。
- **if 语句当表达式用**：`if` 没有返回值；要产出值请用 `?:`。

---

## 6) 相关文档

[cast.md](./cast.md)、[express.md](./express.md)、[operator.md](./operator.md)、[switch.md](./switch.md)、[forwhiledowhile.md](./forwhiledowhile.md)、[../project/static-if.md](../project/static-if.md)。
