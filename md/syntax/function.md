# 函数与方法

函数是可调用的代码单元；方法是绑定在类上的函数（成员方法）。S 语言的函数语法受 C#/Dart 启发，支持：
- 显式返回类型或省略（视为动态/void）
- 参数默认值与可变参数（`params`）
- 模板（泛型）函数
- 方法修饰符：`public` / `private` / `protected` / `extern` / `static` / `final` / `override` / `abstract`
- 属性访问器：`get` / `set`
- 构造函数：使用特殊方法名 `_init_`

**重要：S 语言的函数必须定义在 `class` 内**（即成员方法），文件顶层仅允许 `namespace` / `class` / `data` / `enum` 等类型声明，不允许直接定义函数。成员方法分为两类：

- **实例成员方法**：不标 `static`，通过实例调用（`obj.fn(...)`），方法体内可用 `this` 访问实例字段；
- **静态成员方法**：标注 `static`，通过类名调用（`Class.fn(...)`），无需实例。

下面详细说明语言层面的约定与使用示例，便于开发者快速上手。

---

## 基本语法

成员函数的一般形式（函数定义在类内；文件顶层仅允许 namespace/class/data/enum 等类型声明）：

```s
class Demo {
    # 实例成员方法：通过实例调用，方法体内可用 this 访问实例字段
    Int32 add(Int32 a, Int32 b) {
        ret a + b;
    }

    # 静态成员方法：通过类名调用，无需实例
    static Int32 sum(Int32 x, Int32 y) {
        ret x + y;
    }
}

# 使用
var d = Demo()
d.add(1, 2)        # 实例调用 → 3
Demo.sum(3, 4)     # 类名调用 → 7
```

- `ret` 是唯一的返回语句关键字（`ret;` 或 `ret 表达式;`）。`return` **不是**本语言的关键字：词法层即报错并阻断编译，报错信息指引改用 `ret`；此前 `return` 会作为普通标识符流入语义层，产生误导性报错。`foreach`/`using`/`struct` 等其他语言关键字的统一拦截见 [keywords.md](./keywords.md) §1.8。
- 若函数标注返回类型则编译器在类型检查阶段会校验返回值；若未显式返回类型，则采用 `dynamic`/`object` 或根据上下文推断。
- 匿名闭包使用 `function` 关键字：`var f = function(Int32 a) { ret a * 2; };`（`fun` 不是本语言关键字）。
- **实参位置内联闭包**（0.0.39 起）：`function( 参数 ) { 体 }` 可直接写在任意调用的实参位置，编译器自动提升为具名闭包（先发射定义、原实参位置替换为名字引用），与先定义闭包变量再传入完全等价——如 `app.onPost( "/x", function( Req r, Res s ) { ... } )`。约束：只能在方法体内使用；`function( 参数 ) { 体 }` 必须单独作为一项实参；闭包体内不允许再写内联闭包（嵌套定义不支持）。回调注册场景（HTTP handler / 中间件 / 事件钩子）即写即注册，详见各库文档（如 [Server.md](../lib/Server.md)）。

---

## 参数（Parameters）

支持以下特性：
- 显式类型声明：`Int32 x`。
- 默认值：参数可以在声明时提供默认表达式，例如 `Int32 x = 10`。
- 可变参数（`params`）：支持把尾参数标注为 `params` 来接收任意数量的值（类似 C# 的 `params`）。

示例：

```s
class Greeter {
    # 实例成员方法：带默认值参数
    greet(String name = "Guest") {
        Console.print("Hello " + name);
    }

    # 静态成员方法：可变参数
    static sum(params Int32 nums) {
        Int32 r = 0;
        for v in nums { r += v; }
        ret r;
    }
}

# 使用
var g = Greeter()
g.greet()               # Hello Guest（省略默认参数）
g.greet("SL")           # Hello SL
Greeter.sum(1, 2, 3)    # 6
```

规则与注意：
- 有默认值的参数通常必须在参数表的尾部（同多数语言的约定），调用时可省略；
- `params` 应当用于参数列表的最后一项；编译器会把传入的若干实参封装为数组或可迭代对象。

---

## 模板 / 泛型函数（Templates / Generics）

函数可以声明模板类型参数，类型参数表跟在**函数名之后**（不是 `fun<T>` 前缀），允许在调用时以具体类型实例化。模板也可以带约束（`extends` / `in` 风格的语法），编译器在解析阶段会检查约束。

```s
class Boxes {
    # 实例成员方法（模板：类型参数跟在函数名后）
    T identity<T>(T x) { ret x; }

    # 静态成员方法（模板 + 约束：T 必须是 Number 及其子类）
    static T sumAll<T extends Number>(List<T> values) { /* ... */ }
}
```

调用时可显式给出类型实参：`obj.GetComponent<string>()`、`Level1<float32>.min<float32>(1.3, 2.5)`（见 test/BaseTest/GenFunction.sl）。

实现细节：模板参数可在函数体内作为类型使用；如果函数被声明为模板函数，模板实例化发生在编译/元模型阶段。

---

## 修饰符与特殊关键字

- `static`：声明为类级别函数，不需要实例即可调用。
- `override`：用于子类方法，表示显式重写父类或接口中的方法；若父方法是 `abstract`，子类必须 `override` 并提供实现（否则子类必须声明为 `abstract`）。
- `abstract`：在类内声明抽象方法（无方法体）。编译器不会对抽象方法进行函数体解析。
- `final`：标记方法为不可重写；子类 `override` 父类 final 方法会报错。final 也可用于类表示禁止继承（见 md/syntax/class.md 1.6 节）。
- 访问权限：`public` / `private` / `protected` / `extern` 等，用于控制可见性与链接方式。

示例：

```s
class Shape extends Comparable {
    Int32 value = 0;

    # 抽象方法在父类声明（无方法体），子类必须 override 实现
    public override Int32 compareTo(Int32 other) { ret this.value - other; }

    # final：子类不能再 override 本方法
    public final Int32 twice() { ret this.value * 2; }

    # static：类级别方法，无需实例即可调用
    public static Int32 zero() { ret 0; }
}
```

---

## 构造函数与 `_init_`

类的构造使用特殊方法名 `_init_` 定义，语言通过 `ClassName(args)` 语法来调用构造函数创建实例：

```s
class Point {
    _init_(Int32 x, Int32 y) {
        this.x = x; this.y = y;
    }
}

var p = Point(1, 2);
```

注意：构造函数不能声明返回类型，也不应显式返回值；构造过程先分配内存再执行 `_init_`。子类构造中通过 `base._init_(args)` 调用父类构造。

---

## 属性访问器（get / set）

`get` / `set` 是保留关键字（不能用作成员名），属性以特殊函数形式声明：getter 为「返回类型 + `get` + 属性名」、setter 为「`set` + 属性名(参数)」（见 Lib/Core/Object.sl、test/BaseTest/GenFunction.sl）：

```s
class Counter {
    Int32 _count = 0;

    # getter：返回类型后跟 get，再跟属性名（实例成员）
    public Int32 get Count() { ret this._count; }

    # setter：set 后跟属性名，可声明 void 返回类型
    public void set Count(Int32 v) { this._count = v; }
}

# 使用
var c = Counter()
c.Count = 5              # 走 setter
Console.print(c.Count)   # 走 getter → 5
```

只读属性可省略 setter；抽象属性可声明为 `abstract get int size();`（见 Lib/Core/Num.sl）。C# 风格的属性块（`Int32 Count { get {...} set {...} }`）不受支持。

编译器把 get/set 识别为对应的访问器函数。

---

## 接口与重写规则

- 类实现接口（类头 `interface` 标记，非 `implements`）时必须提供接口中所有非默认实现的方法；否则类需声明为 `abstract`。
- 当继承父类时：
  - 如果父方法是非抽象且子类未声明 `override`，则子类继承父实现；
  - 如果父方法是 `abstract`，子类必须 `override` 并实现该方法，或声明自己为 `abstract`。

编译器在元模型阶段会检查这些语义并记录问题（日志或编译错误，取决于错误等级配置）。

---

## 方法引用（Method Reference，函数值）

类似 C# 的方法组（`Action`/`Func` 委托语义）：**方法名本身可以作为值**传给形参、存进变量、作为返回值，运行时按名调用。三种来源统一覆盖：

| 形态 | 语法 | 语义 |
|------|------|------|
| 静态方法引用 | `Class.staticFn` | 引用不绑定实例，调用时按编译期 methodId 直调 |
| 实例方法引用 | `obj.instanceFn` | **捕获该 obj 为 receiver**，调用时 receiver 作为隐式 `this` |
| this 方法引用 | `this.instanceFn` | 同上，receiver = 当前实例 |

```s
class MethodRefDemo {
    Int32 base = 100;
    static Int32 staticAdd(Int32 a, Int32 b) { ret a + b; }
    Int32 instanceAdd(Int32 a, Int32 b) { ret this.base + a + b; }
}

# 引用值类型统一为 Function（闭包基类），可与匿名函数混用同一形参
class MethodRefUtil {
    # 静态成员方法：形参声明为 Function，静态引用/实例引用/匿名闭包都可传入
    static Int32 callWith(Function f, Int32 x, Int32 y) {
        ret f(x, y);
    }
}

class MethodRefTest {
    void fun() {
        var d = MethodRefDemo();
        Int32 r1 = MethodRefUtil.callWith(MethodRefDemo.staticAdd, 3, 4);   # 静态引用 → 7
        Int32 r2 = MethodRefUtil.callWith(d.instanceAdd, 2, 3);              # 实例引用 → 105（100+2+3）
        Int32 r3 = MethodRefUtil.callWith(function(Int32 a, Int32 b) { ret a * b; }, 4, 5);  # 匿名闭包 → 20
    }
}
```

**判别规则**：`obj.fn(args)` 仍是普通调用；只有**非调用形态**的 `obj.fn`（后面不跟参数表）才产生方法引用。引用值通过闭包调用语法 `f(实参…)` 执行。

**运行时行为**：

- 实例引用调用时 receiver 按其**运行时类虚重分派**——父类引用指向子类实例时执行子类覆写（C# 虚方法语义），`LoudDemo extends MethodRefDemo` 的引用示例见测试案例 4；
- receiver 状态与原对象实时联动（引用不复制对象）；
- 引用可作为函数参数、返回值、容器元素（如 `Array.forEach(MethodRefDemo.staticAdd)` 形式的回调传递）。

**约束**：

| 场景 | 说明 |
|------|------|
| 同名重载不唯一 | 非调用形态无法凭实参消歧，要求同名方法唯一；调用形态不受影响 |
| 引用模板方法 / 构造函数 `_init_` / `get`·`set` 访问器 | 不产生可引用实体，请包装为匿名闭包 |
| 跨模块目标方法解析失败 | 需确认 references 已加载 |

**与匿名闭包的边界**：方法引用值是特殊的闭包对象，与匿名闭包同以 `Function` 为基类、可互换使用。差异：方法引用**零捕获成本**（仅记录方法与 receiver），且实例引用天然携带 `this`；匿名闭包适合内联逻辑、方法引用适合复用具名方法。

**注意**：部分需要捕获上下文的接口（如调试订阅）不支持直接传入方法引用，需包装为 `function(...){ ... }`。

完整 7 案例（静态/实例/this/覆写重分派/三来源同参/forEach 回调/引用作返回值）见 `test/BaseTest/MethodRefTest.sl`；`=>` 内联表达式的另一形态见 [inline_lambda.md](./inline_lambda.md)。

---

## 示例集合

完整示例展示类方法、模板与构造：

```s
class MathUtil {
    # 实例成员函数（返回类型可省略）
    max(Int32 a, Int32 b) { ret a > b ? a : b; }

    # 静态成员函数：模板，类型参数跟在函数名后
    static T2 min<T2>(T2 t1, T2 t2) {
        ret t2;
    }
}

class Base {
    abstract Int32 value();
}

class Child extends Base {
    Int32 v = 10;
    override Int32 value() { ret v; }
}

class Example {
    static void Run() {
        var m = MathUtil();
        Console.print(m.max(1, 2));          # 实例调用 → 2
        Console.print(MathUtil.min<int>(3, 1));  # 类名调用（模板实例化）→ 1

        var c = Child();
        Console.print(c.value());            # 10
    }
}
```

---

## 常见错误与诊断

- 重载冲突：相同签名的函数重复定义会被检测并记录为错误。
- 抽象实现缺失：子类未实现父类抽象方法且未声明为 `abstract` 时，会在 `MetaClass` 处理继承成员阶段报告错误。
- 参数重复或非法默认值：函数参数名重复或默认值类型不匹配会导致解析/类型检查失败。

---

以上为 S 语言中函数与方法的详尽说明与示例。
