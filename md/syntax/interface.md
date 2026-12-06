# 接口（interface）

`interface` 定义一组方法契约；类在类头用 `interface` 关键字声明实现，并用 `override` 补上这些方法，从而让不同类型以统一方式被调用。

## 1. 定义接口

接口方法只写签名（无函数体）：

```sl
interface IFly
{
    void fly()
    int altitude()
}
```

- 接口是抽象契约，不能直接 `new`；具体行为由实现类提供。
- 接口可通过 `bind` 绑定 `data`，把数据字段也纳入契约（见「data 数据结构与 bind 绑定」）。

## 2. 实现接口

类头写 `interface 接口名`；多个接口用逗号分隔，可与 `extends` 基类组合。`extends` 用于继承类或接口，实现接口必须用 `interface`，不是 `:`、`implements`，也不是 `extends 接口名`。

```sl
import Std

interface IFly
{
    void fly()
    int altitude()
}

interface ISwim
{
    void swim()
}

class Bird interface IFly
{
    override void fly()
    {
        Console.println("bird is flying")
    }

    override int altitude()
    {
        ret 500
    }
}

class Duck interface IFly, ISwim
{
    override void fly()     { Console.println("duck is flying") }
    override void swim()    { Console.println("duck is swimming") }
    override int altitude() { ret 100 }
}
```

- 接口声明的方法必须全部实现，且实现类方法要写 `override`；漏实现会编译报错。
- 一个类可实现多个接口：`class Duck interface IFly, ISwim`。
- 与基类组合：`class DogAnimal extends AnimalBase interface IWalkable`。

## 3. 使用接口（多态调用）

接口变量可直接接收实现类实例，不需要强制 `as` 转换：

```sl
import Std

interface IFly
{
    void fly()
    int altitude()
}

class Bird interface IFly
{
    override void fly()     { Console.println("bird is flying") }
    override int altitude() { ret 500 }
}

Project
{
    static void printAltitude(IFly f)
    {
        Console.println(f.altitude().toString())
    }

    _main_()
    {
        IFly f = Bird()
        f.fly()
        printAltitude(f)
    }
}
```

> 函数必须定义在类内；文件顶层只允许 namespace / class / data / enum 等类型声明。独立运行的入口类为 `Project._main_()`。

## 4. 接口继承

接口可以继承接口，合并多组契约；实现类需覆盖整条继承链上的方法：

```sl
import Std

interface IAnimal
{
    void eat()
}

interface IFly extends IAnimal
{
    void fly()
}

class Bird interface IFly
{
    override void eat() { Console.println("bird eating") }
    override void fly() { Console.println("bird flying") }
}
```

## 5. 完整示例

```sl
import Std

interface IShape
{
    double area()
    string name()
}

class Circle interface IShape
{
    radius = 0.0d

    _init_( double r )
    {
        this.radius = r
    }

    override double area()
    {
        ret 3.14159d * this.radius * this.radius
    }

    override string name()
    {
        ret "Circle"
    }
}

class Square interface IShape
{
    side = 0.0d

    _init_( double s )
    {
        this.side = s
    }

    override double area()
    {
        ret this.side * this.side
    }

    override string name()
    {
        ret "Square"
    }
}

Project
{
    static void printArea(IShape s)
    {
        Console.println(s.name() + " area=" + s.area().toString())
    }

    _main_()
    {
        printArea(Circle(2.0d))
        printArea(Square(3.0d))
    }
}
```

## 6. 常见写法与注意点

- 类头实现接口用 `interface`，不是 `:`、`implements` 或 `extends 接口名`。
- 实现接口方法必须写 `override`；漏一个都会编译报错。
- 一个类可实现多个接口，用逗号分隔；`extends` 基类与 `interface` 实现可同时出现。
- 接口变量可直接指向实现类实例：`IFly f = Bird()`；`as` 不是必需的。
- 接口不能直接实例化：`new IFly()` 不合法。
- 函数写在类内；独立运行的入口为 `Project._main_()`。
