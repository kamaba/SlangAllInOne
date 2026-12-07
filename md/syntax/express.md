# 表达式（Expressions）

表达式是计算并返回值的语法单元。S 语言中的表达式可用于：变量初始化、函数参数、返回语句、控制流条件、以及类级别或实例级别的赋值等位置。

1. 在类的静态成员（类变量）初始化时，可以使用表达式，但不允许使用需要实例上下文的非静态成员。
2. 表达式的类型推断：若表达式包含不同类型（例如 `object + int`），编译器将根据运算语义决定结果类型；若没有明确类型则退化为 `object` 类型。
3. 在普通语句上下文中，可以使用任意合法表达式，包括调用、算术运算、逻辑表达式等。

示例：

```s
class A {
    static Int32 sv = 1 + 2;
    Int32 iv = 3 * (1 + 2);
}

var x = foo(1 + 2, bar());
if (x > 10) {
    ret x;
}
```

表达式先按运算符的优先级与结合性确定结构，再做类型检查与简单优化（如常量折叠）。各运算符的语义见 [`./operator.md`](./operator.md)；本文集中说明表达式形式、优先级与求值规则。

## 1) 表达式形式一览

| 形式 | 例子 | 说明 |
| ---- | ---- | ---- |
| 字面量 / 标识符 | `42`、`3.5f`、`"hi"`、`true`、`null`、`x` | 最简单的表达式 |
| 算术 / 比较 / 位运算 / 逻辑 | `a + b * 2`、`x >= 0 && y < 10` | 详见 [`./operator.md`](./operator.md) |
| 三元条件 | `a > b ? a : b` | 按条件取其中一个分支的值 |
| 空合并 | `s ?? "default"` | `s` 为 `null` 时取右值 |
| 空条件访问 | `obj?.member` | `obj` 为 `null` 时短路得到 `null` |
| 类型转换 / 类型测试 | `obj as T`、`x is T`、`x is T v`、`x isnot T` | `is T v` 同时完成转换、判空与绑定；详见 [`./cast.md`](./cast.md) |
| 调用 / 成员访问 / 下标 | `f(x)`、`obj.field`、`arr[i]` | 容器下标由 `_getItem_` / `_setItem_` 约定支持 |
| 对象构造 | `new T(args)`、类型已知时 `new(args)` | 先构造并赋给变量，再参与运算 |
| 数组字面量 | `[1, 2, 3]` | 支持多维与嵌套 |
| 字符串插值 | `"sum=${a + b}"`、`"hi $name"` | 详见 [`./string.md`](./string.md) |
| lambda | `x => x * x` | 详见 [`./inline_lambda.md`](./inline_lambda.md) |
| 区间 | `1..100` | 两端为字面量时构造 `Range`，详见 [`./range.md`](./range.md) |
| 类型值 | `int.type`、`obj.type` | 类型元对象 / 运行时类型，见本文 §4 |

> `as` / `is` / `isnot` 优先级很低，**要求独立成句**，不能与 `||` 等运算符混写；`??` 与 `?.` 的糖语义汇总见 [`./keywords.md`](./keywords.md) §3.4。

## 2) 优先级（从高到低）

下表来自前端的 `SignComputePriority`（`simple_language/source/Define.cs`）与表达式解析（`FileMetaExpress.cs`）。越靠前绑定越紧；同层按从左到右结合（幂 `**` 也是**左结合**，与 Python 不同）。

| 顺序 | 运算符 / 形式 | 说明 |
| ---- | ------------ | ---- |
| 1 | `()` `[]` `.` `?.` | 分组、调用、下标、成员访问 |
| 2 | 一元 `-` `!` `~` `try?` `try!` | 一元负号先于 `**` 结合 |
| 3 | `**` `//` | 幂 / 开方；左结合，建议用括号明确顺序 |
| 4 | `*` `/` `%` | |
| 5 | `+` `-` | |
| 6 | `<<` `>>` | 移位 |
| 7 | `<` `>` `<=` `>=` | 关系比较 |
| 8 | `==` `!=` | 没有 `===` / `!==` |
| 9 | `&` → `^` → `|` | 三个不同子层，按位与最紧 |
| 10 | `&&` → `||` | **不短路**，两侧都会求值 |
| 11 | `??` `as` `is` `isnot` | 低优先级；`as/is` 宜独立成句 |
| 12 | `? :` | 三元条件 |
| 13 | `=` 与复合赋值 | 赋值优先级最低（逗号除外） |
| 14 | `,` | 参数 / 数组元素分隔 |

```s
class PriorityDemo
{
    static void demo()
    {
        int p1 = 2 ** 3 ** 2       # 64：左结合，(2 ** 3) ** 2
        int p2 = 2 * 3 ** 4        # 162：** 高于 *
        int p3 = (2 * 3) ** 4      # 1296：括号改变结合顺序
        int p4 = -2 ** 2           # 4：一元负号先结合，(-2) ** 2
    }
}
```

完整运算语义（截断除法、除零、`//` 开方、运算符重载等）见 [`./operator.md`](./operator.md)。

## 3) 求值规则与副作用

- 二元运算先取得左右操作数的值再运算；`&&` / `||` **两侧都会求值**，不要依赖“左操作数决定后跳过右侧”的短路副作用。需要跳过时改写为 `if`（示例见下方代码块）。
- 三元 `?:` 取条件选中分支的值；嵌套时加括号更易读，例如 `a > 5 ? (b > 15 ? 100 : 50) : 0`。
- `??` 左值为 `null` 时结果取右值；`?.` 在对象为 `null` 时直接得到 `null`，不再访问成员。
- 表达式参与类型检查：不同类型按运算语义决定结果类型；没有明确类型时退化为 `object`。`var` 声明从表达式结果推断类型。
- 不要依赖实参求值顺序等未在文档中承诺的行为；有副作用的调用请拆成独立语句。
- 类成员的初始化表达式中，静态成员不能引用需要实例上下文的非静态成员；实例成员初始化可以引用 `this` 与静态成员。

避免依赖短路的写法：

```s
bool ok = false
if p != null
{
    ok = p.x > 0   # 只有 p 非 null 时才访问成员
}
```

常见表达式组合：

```s
class ExprDemo
{
    int a = 10
    int b = 20

    static void demo()
    {
        int max = a > b ? a : b
        string name = null
        string shown = name ?? "anonymous"
        string msg = "max=$max, name=$shown"
        int[] arr = [1, 2, 3]
        int v = arr[1]
        if a is int i
        {
            int copy = i
        }
    }
}
```

## 4) 类型值表达式（`.type`）

- **类型本体**：对类型名或类型表达使用 `.type` 得到表示类型的元对象，例如 `int.type`、`float.type`、`Array<int>.type`、`Box<int>.type`。`.type` 是自动调用语义，写 `x.type` 等价于 `x.type()`（别名与原类型得到同一个 `Type` 值，如 `int.type == Int32.type`）。
- **实例上的 `.type`**：若 `x` 为某类的实例，`x.type` 表示该对象运行时的类（与声明类型可能不同，例如多态场景），可与 `T.type` 做 `==` 比较。

```s
class Box<T>
{
    T value = null
    _init_(T v) { this.value = v }
}

class TypeExprDemo
{
    static void demo()
    {
        var i = 123
        bool same = i.type == int.type
        Box<int> box = Box<int>(10)
        bool boxSame = box.type == Box<int>.type
        bool aliasSame = int.type == Int32.type
    }
}
```

`test/BaseTest/TypeTest.sl` 对类型别名、泛型与实例 `.type` 做了对照打印，可用于回归。

## 5) 常见坑

1. `//` 是开方运算符，**不是行注释**；行注释是 `#`，块注释是 `#! ... !#`。
2. 整数 `/` 是截断除法（`5 / 2 == 2`），整数除零 / 模零结果为 `0` 且不抛异常；要浮点结果请写 `5.0 / 2`。
3. `===` / `!==` 非法；相等判断只有 `==` / `!=`，对象逻辑相等用 `equals()`。
4. `&&` / `||` 不短路；需要跳过副作用时用 `if` 改写。
5. `++` / `--` 默认关闭且仅支持后置，建议统一用 `i += 1`。
6. `as/is/isnot` 必须独立成句；不能直接与其它运算符混写。
7. 字符串拼接 `+` 不会自动调用类实例的 `toString()`，需要显式写出。

## 6) 相关文档

- [`./operator.md`](./operator.md)：运算符语义、优先级细节与重载
- [`./cast.md`](./cast.md)：`as` / `is` / `isnot` 类型转换
- [`./string.md`](./string.md)：字符串插值与拼接
- [`./array.md`](./array.md)：数组字面量与下标
- [`./inline_lambda.md`](./inline_lambda.md)：`=>` 表达式
- [`./keywords.md`](./keywords.md)：关键字与语法糖总表
- [`./try.md`](./try.md)：`try?` / `try!`
- [`./range.md`](./range.md)：`..` 区间
