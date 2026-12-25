# 契约（requires / ensures 语法子句）

契约子句写在**方法签名之前**，声明进入方法与离开方法必须满足的条件。违规时抛出
`Core.ClauseError`，调用方用 `try / catch` 捕获。

## 1. 规则说明

- `requires (条件)`：**前置条件**。调用方法时条件必须成立；不成立则方法体**不执行**，
  直接抛 `ClauseError.Require`。
- `ensures (条件)`：**后置条件**。方法正常返回前条件必须成立；不成立抛 `ClauseError.Ensure`
  （此时方法体已执行完）。
- `result` 是保留名，只能在 `ensures` 中使用，代表方法返回值。**void 方法不能用 ensures**；
  非void 方法的形参不能叫 `result`（撞名报错）。
- 带 `ensures` 的方法，无论函数体里有几处 `ret`，都走统一出口检查——每条返回路径都会被覆盖。
- 方法必须带 `throws` 修饰；不带会编译报错。
- 子句只支持常规函数；`abstract` / `override` / 接口方法 / `get` / `set` / `_init_` /
  模板函数 / 无函数体的声明不支持子句。
- 一个方法可写多个 `requires` / `ensures`，按书写顺序逐条检查。
- 契约子句会被编译器展开为包装函数 + 内部实现（内部实现名带 `__impl` 后缀，且被私有化，
  用户代码不能声明 `__impl` 后缀的方法名）。

## 2. 示例

```csharp
import Core;

class RangeTool
{
    requires (pLo <= pHi)
    ensures (result >= pLo && result <= pHi)
    public Int32 clamp( Int32 pV, Int32 pLo, Int32 pHi ) throws
    {
        Int32 lvR = pV
        if lvR < pLo
        {
            lvR = pLo
        }
        if lvR > pHi
        {
            lvR = pHi
        }
        ret lvR
    }
}
```

调用与捕获：

```csharp
label inner
try RangeTool.clamp( 5, 10, 20 )
catch ClauseError e
{
    // e.code == ClauseError.Require：前置违规，方法体未执行
    // e.code == ClauseError.Ensure ：后置违规，方法体已执行
    Console.println( e.toString() )
}
```

前置违规示例：`clamp(5, 10, 20)` 违反 `pLo <= pHi`，抛 `ClauseError.Require`，
方法体不执行。后置违规示例：`ensures (result > 0)` 而函数体 `ret 0`，
抛 `ClauseError.Ensure`。

## 3. 可用成员

| 成员 | 说明 |
|------|------|
| `ClauseError.Require` | 前置条件违规（code = 1） |
| `ClauseError.Ensure` | 后置条件违规（code = 2） |

`ClauseError extends Error`，在 `Core` 模块中定义；catch 时可用 `e.code` 区分，
也可用 `e.toString()` 输出。

## 4. 使用技巧与已知坑

- **catch 绑定值不能与枚举成员 `==` 比较**（语法限制），用 `e.code` 或 `e.toString()` 判断。
- `throw` 只允许出现在带 `throws` 的函数内——这正是契约方法必须带 `throws` 的原因。
- 多个 `ret` 路径都会经过 `ensures` 检查（单出口展开），不需要在每条路径手工校验。
- 静态方法同样支持子句；子句表达式里引用的就是方法自己的参数。
- 递归方法带子句时，实现体内递归调用的是公开方法名，每次递归都会经过契约检查（语义符合直觉，但注意递归深度与检查开销）。
