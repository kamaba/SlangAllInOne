# 类与继承（extend）

本文整理类定义、继承扩展以及模板（泛型）赋值规则，重点说明模板协变 / 逆变与使用方式。

## 1. 类定义

类用于描述数据与行为，实例对象由成员变量与成员函数构成。

```s
ClassName
{
    Int32 value = 0

    Int32 add(Int32 x)
    {
        ret value + x
    }
}
```

说明：
- 未显式标注访问性时默认按语言默认规则处理。
- 成员访问使用 `.`。
- 返回类型可省略（由编译器推断）时，需保证语义可推断。

## 2. 对象创建方式

常见方式：

1) 构造调用

```s
Class1
{
    _init_(Int32 p1)
    {
        m1 = p1
    }
    Int32 m1 = 10
}

Class1 c1 = Class1(20)
```

2) 显式类型 + `{}` 初始化（按目标类型构造并赋成员）

```s
Class1 c2 = { m1 = 100 }
```

3) 仅声明（由语言默认对象语义决定），或显式 `null`

```s
Class1 c4 = null
```

## 3. extend / 继承关系（怎么用）

SLang 是**单继承**：类头写 `class 子类 extends 父类`。子类自动拥有基类成员；要改变已有行为时写 `override`，构造函数中用 `base._init_(...)` 先初始化基类。接口实现另用 `interface` 关键字，可与 `extends` 同时出现（见 [`./interface.md`](./interface.md)）。

```s
class Animal
{
    int age = 0
    _init_(int age) { this.age = age }
    string speak() { ret "..." }
}

class Dog extends Animal
{
    _init_(int age) { base._init_(age) }
    override string speak() { ret "woof" }
}

Animal a = Dog(3)      # 向上赋值：子类对象 -> 父类变量
Dog d = a as Dog       # 向下转换：失败返回 null
```

要点：
- `this` 访问当前实例成员，`base` 调用基类成员 / 基类构造函数。
- 赋值关系遵循类型系统：同型、子类到父类、接口实现由类型关系判定；父类变量要当子类用需显式 `as`。
- 运行时类型判断用 `is` / `isnot`，安全转换用 `as`（见 [`./cast.md`](./cast.md)）。

## 4. 模板（泛型）协变与逆变

### 4.1 什么是协变 / 逆变

若 `TChild` 可以赋给 `TParent`（子类到父类、实现到接口、具体数值到 `Num`），那么：

- **协变（`out T`）**：`I<TChild>` 也可以赋给 `I<TParent>`。适用于 `T` 只作为**输出**（返回值 / getter）的只读接口。
- **逆变（`in T`）**：`I<TParent>` 可以赋给 `I<TChild>`。适用于 `T` 只作为**输入**（方法形参）的接口。
- **不变（默认）**：两个方向都不放行，要求模板实参完全一致。

协变改变的是**接口变量 / 参数的赋值能力**，不会把容器本身变成另一种元素类型。

### 4.2 规则速查

| 场景 | 是否允许 | 例子 |
| ---- | -------- | ---- |
| 普通类模板（无 `out`/`in`） | 不允许协变，必须完整同参 | `Box<Object> b = Box<Int32>()` ✗ |
| 数组实体 | 不允许协变 | `Object[] o = Int32[2]` ✗ |
| 接口 `out T` | 允许向上协变 | `IReader<Object> r = StringReader()` ✓ |
| 接口 `in T` | 允许反向（逆变） | `IWriter<string> w = ObjectWriter()` ✓ |
| 接口只读路径的数值抽象 | `Num` 可接收具体数值 | `IIterator<Num> it = Int32[2]` ✓ |
| `Result<T>` → `Result` | 允许；反向不允许 | 见 [`./result.md`](./result.md) |

### 4.3 怎么声明 `out` / `in`

在模板参数前写 `out` 或 `in`：

```s
public interface IReader<out T>
{
    T read()
}

public interface IWriter<in T>
{
    void write(T v)
}
```

- `out T`：`T` 应只出现在返回值 / getter 等输出位置；编译器按“目标实参可接收来源实参”的方向判断。
- `in T`：`T` 应只出现在形参等输入位置；方向相反。
- 没有显式标注时，接口还会按模板参数是否**仅出现在输入位置**做推断：若 `T` 出现在形参上，就不按协变放行。普通类模板不参与这套推断。

### 4.4 使用示例

下面的示例已用本地编译器验证：先声明带型变的接口，再让类实现它们，最后把实现对象赋给“更宽 / 更窄”的接口变量。

```s
public interface IReader<out T>
{
    T read()
}

public interface IWriter<in T>
{
    void write(T v)
}

class StringReader interface IReader<string>
{
    string s = "hi"
    override string read()
    {
        ret this.s
    }
}

class ObjectWriter interface IWriter<Object>
{
    override void write(Object v)
    {
        int x = 0
    }
}

class VarianceDemo
{
    static void consume(IReader<Object> r)
    {
        Object v = r.read()
    }

    static void demo()
    {
        IReader<Object> reader = StringReader()   # 协变：IReader<string> -> IReader<Object>
        Object v = reader.read()

        IWriter<string> writer = ObjectWriter()   # 逆变：IWriter<Object> -> IWriter<string>
        writer.write("ok")

        IReader<string> sr = StringReader()
        consume(sr)                               # 函数调用实参也按同一规则校验
    }
}
```

说明：
- 类实现泛型接口的写法是 `class StringReader interface IReader<string>`，接口方法用 `override` 实现。
- 函数调用实参与变量赋值走同一套可赋值判断；传参时建议先赋给带明确接口类型的变量，避免把构造表达式直接当实参。

### 4.5 标准库中的协变：只读遍历

标准库 `IIterator<out T>` 明确标注了 `out`，`IIterable<T>` 的 `T` 只出现在返回迭代器的位置，因此也能按只读视角协变：

```s
Int32[] arr = Int32[2]

IIterator<Num> it = arr       # 具体数值数组 -> 数值抽象迭代器
IIterable<Object> it2 = arr   # 元素可赋值给 Object
```

这不等于数组实体协变：`Object[] o = arr` 仍然不合法。需要 `Object` 元素数组时请直接声明 `Object[]` / `object[]`，不要靠数组协变（见 [`./array.md`](./array.md) §5）。

### 4.6 校验时机与边界

- 泛型可赋值判断在 **Front 编译期**进行，覆盖变量初始化 / 赋值与函数调用实参匹配。
- 方向写反不属于协变 / 逆变放行范围，按普通类型不兼容处理；不同编译器版本对边界的严格程度可能不同，以当前编译器为准。
- `Result<T>` → `Result` 是专用协变规则，反向不成立，详见 [`./result.md`](./result.md)。

## 5. 相关文档

- [`./class.md`](./class.md)：类定义与成员
- [`./interface.md`](./interface.md)：接口声明与实现
- [`./cast.md`](./cast.md)：`as` / `is` / `isnot`
- [`./template.md`](./template.md)：泛型模板
- [`./array.md`](./array.md)：数组不协变与只读遍历
- [`./result.md`](./result.md)：`Result<T>` → `Result`
