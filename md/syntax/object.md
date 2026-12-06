# 类与对象（class / object）

`class` 定义类型，`object` 泛指运行时实例。本文按当前 Front 与 `SLangCore/test/` 用例整理：字段与构造 → 创建对象 → 属性与方法 → 继承 → 类型判断 → 命名空间 → 常见错误写法。

> 示例里的 `Console` 来自 `import Std`；程序入口写在工程文件的 `Project{}._main_()` 中，不要把 `function main()` 放到文件顶层。

---

## 1. 定义类与字段

```sl
class Point
{
    Int32 x = 0
    y = 0            # 无类型成员：按初值推断为 Int32
}
```

- 字段在类体内声明，必须带初值；可写显式类型（`Int32 x = 0`），也可省略类型由初值推断（`y = 0`）。
- 未显式写访问修饰时按默认可见性处理；`public` / `private` 等修饰见 §6。
- 字段属于对象实例；静态成员用 `static`，经类名访问。

---

## 2. 构造函数 `_init_`

构造逻辑写在 `_init_` 里。`_init_` 可以写 `void`，也可以省略返回类型；不要写非 `void` 返回类型或用 `ret` 返回对象。

```sl
class Point
{
    Int32 x = 0
    y = 0

    void _init_(Int32 a, Int32 b)
    {
        this.x = a
        this.y = b
    }
}
```

- 调用 `Point(10, 20)` 或 `new(10, 20)` 都会分配对象后执行 `_init_`。
- 不写 `_init_` 时有默认无参构造（如 `Point()`）。
- `this` 指向当前对象，用于区分同名字段与参数。
- 子类要调用父类带参构造，在子类 `_init_` 里写 `base._init_(args)`。
- 覆写无参默认构造时加 `override`：`override void _init_() { ... }`。

---

## 3. 创建对象

```sl
Point p1 = Point(10, 20)          # 直接构造调用：类名(实参)
Point p2 = new(10, 20)            # new(...) 不带类名，目标类型从左值推导
Point p3 = Point(0, 0){ x = 5 }   # 构造后立刻用 { 字段 = 值 } 覆盖字段
Point p4 = null                   # 只声明引用，不创建对象
Object obj = new()                # 根对象，无构造参数
```

要点：

- **写 `类名(实参)` 或 `new(实参)`**，不要写 `new 类名(实参)`；`new` 后面的括号只放实参。
- 字面初始化 `{ 字段 = 值 }` 跟在构造调用之后，多个字段用逗号分隔：`Point(0, 0){ x = 5, y = 6 }`。
- 所有对象都派生自 `Object`，因此 `Object` 上的通用能力可以直接使用（见 §9）。

---

## 4. 属性（get / set）

用 `get` / `set` 方法把「读写某个值」包装成属性，调用时像字段一样自然：

```sl
class Counter
{
    int _n = 0

    int get count() { ret this._n }
    void set count(int v)
    {
        if (v >= 0) { this._n = v }
    }
}

Project
{
    _main_()
    {
        Counter c = Counter()
        c.count = 3            # 调用 set count
        int n = c.count        # 调用 get count
    }
}
```

- getter 写法：`返回类型 get 名称()`；setter 写法：`void set 名称(类型 v)`。
- `get` / `set` 是保留方法名，不能当普通成员名（见 [keywords.md](./keywords.md)）。
- 只写 `get` 是只读属性；只写 `set` 是只写属性。

---

## 5. 方法与方法重写

```sl
class Animal
{
    void speak()
    {
    }
}

class Dog extends Animal
{
    override void speak()
    {
    }
}
```

- 继承关键字是 **`extends`**，不是 `:`。
- 子类覆盖父类方法必须加 `override`；语言没有 `virtual` 关键字。
- 覆写 `Object.toString()` 这类父类方法同样要加 `override`。

---

## 6. 访问控制

```sl
class Account
{
    private int balance = 0

    public void deposit(int amount)
    {
        this.balance = this.balance + amount
    }

    public int getBalance() { ret this.balance }
}
```

字段 / 方法可加 `public` / `private` / `protected` 等可见性前缀；未显式声明时按默认规则生效。

---

## 7. 类型判断与转换（is / as）

```sl
Object obj = Point(1, 2)

bool yes = obj is Point          # 只判断类型，返回 bool

if (obj is Point p)              # 判断并绑定变量 p
{
    int x = p.x
}

Point q = obj as Point           # 转换；类型不匹配时得到 null
if (q != null)
{
    int y = q.y
}
```

- `is` 可单独用（`obj is Point`），也可带变量名（`obj is Point p`）直接取出转换后的对象。
- 带变量的 `is` 在现有用例中作为独立条件使用；不要与 `||` / `&&` 复合，见 `SLangCore/test/BaseTest/ClassAs_Is.sl`。
- `as` 把对象转成目标类型；失败返回 `null`，使用前判空。

---

## 8. 命名空间中的类

类可以放在 `namespace` 块里，并用限定名构造：

```sl
namespace Geometry
{
    class Point
    {
        x = 0
        y = 0

        void _init_(Int32 a, Int32 b)
        {
            this.x = a
            this.y = b
        }
    }
}

Project
{
    _main_()
    {
        Geometry.Point p = Geometry.Point(1, 2)
        int x = p.x
    }
}
```

命名空间也可嵌套（`namespace A.B { ... }`）；使用类时写全限定名，或 `import` 后写短名。

---

## 9. `Object` 通用能力与常见错误写法

`Object` 提供：`equals(other)`、`hashCode`（getter）、`type`（getter）、`toString()`，以及静态的 `Object.refEquals(a, b)`。`getTypeName()` 不是 SLang 方法。

```sl
import Std

class Point
{
    x = 0
    y = 0

    void _init_(Int32 a, Int32 b)
    {
        this.x = a
        this.y = b
    }

    override string toString()
    {
        ret "Point(" + this.x.toString() + "," + this.y.toString() + ")"
    }
}

Project
{
    _main_()
    {
        Point p = Point(1, 2)
        Point q = Point(1, 2)
        Console.println(p.toString())
        Console.println(p.equals(q))
        Console.println(p.hashCode.toString())
        Console.println(p.type.toString())
        Console.println(Object.refEquals(p, q).toString())
    }
}
```

### 常见错误写法

| 错误写法 | 正确写法 | 说明 |
|----------|----------|------|
| `class Dog : Animal` | `class Dog extends Animal` | 继承关键字是 `extends` |
| `new Point(10, 20)` | `Point(10, 20)` 或 `new(10, 20)` | `new(...)` 不带类名 |
| `new Object()` | `new()` 或 `Object()` | 目标类型由左值/上下文给出 |
| `function main()` | `Project { _main_() { ... } }` | 入口在 `.sp` 的 `Project{}` |
| `p.getTypeName()` | `p.type` | `Object` 提供的是 `type` getter |
| `_init_` 里 `ret` 返回对象 | 只初始化成员后结束 | 构造不返回值 |
