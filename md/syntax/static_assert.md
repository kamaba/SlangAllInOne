# static_assert（编译期常量断言）

## 1. 规则说明

- `static_assert(expr, "msg")` 写在 **class 类体内**（成员位置），条件在**编译期**求值：
  - 求值为 `false` → 编译错误 23036（断言失败，附带自定义消息）
  - 无法折叠为 Bool 常量 → 编译错误 23037（非常量条件）
- 条件只能由**字面量**与 **static const 成员**经常量运算（比较 / 算术 / `&&` `||` `!`）构成；
  函数调用、运行期变量、实例成员均不支持（报 23037）
- 条件必须用括号包裹：`static_assert(1 < 2);` ✓，`static_assert(1 < 2,);` 缺括号报 23035
- 消息为可选的字符串字面量第二参数；失败时附加在 23036 输出末尾
- enum / data 声明体内不支持（报 23034，只能写在 class 类体内）
- 断言通过时**零产物**（不生成任何运行期代码，不影响 IR / 运行行为）
- 编译期断言失败的工程无法编译出 slb，Error 阻断

## 2. 示例

```slang
class GameConfig
{
    static const Int32 MAX_PLAYERS = 8;
    static const Int32 MIN_PLAYERS = 2;

    static_assert(MAX_PLAYERS >= MIN_PLAYERS, "玩家数区间反转");
    static_assert(1 < 2);
    static_assert(MAX_PLAYERS * 2 == 16);
    static_assert((MAX_PLAYERS >= MIN_PLAYERS) && (MAX_PLAYERS <= 64));
}
```

把某个 `static const` 改成会破坏条件的值（如 `MAX_PLAYERS = 1`）后重新编译：

```
[Error] [MetaCoreStaticAssertFailed] File:[GameConfig.sl] Line:[5]
Info:[Error static_assert 编译期断言失败!!] Extend:[ 玩家数区间反转]
```

负例——条件引用运行期变量，直接报非常量：

```slang
class Bad
{
    static Int32 LIMIT = 10;   // 非 const 成员
    static_assert(LIMIT > 10); // ERR 23037 条件无法折叠为 Bool 常量
}
```

## 3. 可用成员

| 形态 | 签名 | 说明 |
|------|------|------|
| 类体内语句 | `static_assert(expr);` | expr 为编译期可折叠的 Bool 常量表达式 |
| 带消息 | `static_assert(expr, "msg");` | 失败时输出自定义消息 |

## 4. 使用技巧与已知坑

- **`&&`/`||` 优先级高于比较符**：`a >= b && c <= d` 会被解析成意外形状并报非常量
  （或类型错误）；多条件必须括号分组：`(a >= b) && (c <= d)`
- 只认 `static const` 成员；普通 `static` 成员、实例字段、`const` 以外的量都触发 23037
- 枚举值区间校验是典型用法：SL 枚举要求逐成员显式赋值，用 static_assert 断言单调递增、
  数组长度合法性、配置常量互斥等，改常量即刻在编译期暴露
- 断言表达式不会出现在 IR 中，没有运行期开销；想留运行期校验请用 `Validate` / 契约子句
  （`requires` / `ensures`，见 contract.md）
