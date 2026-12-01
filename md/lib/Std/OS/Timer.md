# OS/Timer.sl

> 源文件：`OS/Timer.sl`

## class `Timer`

- **说明**：Timer 提供高精度时钟和延时功能，类似 Dart 的 Stopwatch、C# 的 Stopwatch、Swift 的 DispatchSourceTimer 用法: OS.Timer t = new() t.start() ... 执行代码 ... Int64 elapsed = t.elapsed Console.println("耗时: " + elapsed.toString() + "ms") OS.Timer.sleep(500)  # 阻塞当前线程 500ms；协程内非阻塞等待请用 Coroutine.delay Int64 now = OS.Timer.now()  # Unix 毫秒时间戳 Int64 clock = OS.Timer.clock()  # 高精度单调时钟

| 类型 | 签名 | 说明 |
|------|------|------|
| 字段 | `Int64 _startMillis = 0` | 单调时钟起点（毫秒） |
| 字段 | `Int64 _stopMillis = 0` | 停止时记录的终点 |
| 字段 | `bool _isRunning = false` | 是否正在运行 |
| 方法 | `Int64 clock()` | 高精度单调时钟（毫秒），用于基准测试 类似 C# Stopwatch.GetTimestamp() / Dart DateTime.now().millisecondsSinceEpoch |
| 方法 | `Int64 clockMicros()` | 高精度单调时钟（微秒），与 clock() 同源 单调时钟；值约为 clock() 的 1000 倍 |
| 方法 | `Task setTimeout(float milliseconds, Function callback)` | 绑定定时回调：等待 float 毫秒后以协程方式调用 callback（一次性触发）。milliseconds 支持小数（如 0.005 = 5 微秒、16.6 = 16.6 毫秒），非正值视为 0；callback 必须是无参函数，可以是匿名函数/闭包，也可以是方法引用（obj.memberFn / Class.staticFn / this.memberFn），返回值被忽略。返回 Task 可 cancel() 取消（取消后回调不再执行）、isDead/status 查询、awaitTask 等待。类似 JS setTimeout(callback, ms) / C# Task.Delay + ContinueWith / Swift DispatchQueue.asyncAfter |
| 方法 | `Int64 now()` | Unix 时间戳（毫秒） 类似 C# DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / Dart DateTime.now().millisecondsSinceEpoch |
| 方法 | `void sleep(int milliseconds)` | 真阻塞睡眠指定毫秒数：冻结调用线程（单线程 VM 下会连带暂停协程调度器） 类似 C# Thread.Sleep(ms) / Swift Thread.sleep(for:) 协程内非阻塞等待请用 Coroutine.delay(ms) |
| 方法 | `void start()` | 开始计时 类似 C# Stopwatch.Start() / Dart Stopwatch.start() |
| 方法 | `void stop()` | 停止计时 类似 C# Stopwatch.Stop() / Dart Stopwatch.stop() |
| 方法 | `void reset()` | 重置计时器 类似 C# Stopwatch.Reset() / Dart Stopwatch.reset() |
| 方法 | `void restart()` | 重启计时器（等价于 reset + start） 类似 C# Stopwatch.Restart() |
| 属性 | `get Int64 elapsed()` | 已耗时（毫秒） 如果正在运行，返回从 start 到当前的毫秒数 如果已停止，返回从 start 到 stop 的毫秒数 类似 C# Stopwatch.ElapsedMilliseconds / Dart Stopwatch.elapsedMilliseconds |
| 属性 | `get bool isRunning()` | 是否正在运行 类似 C# Stopwatch.IsRunning / Dart Stopwatch.isRunning |

## setTimeout 使用说明

### 规则

- 回调在协程中执行：调用 `setTimeout` 后立即返回，不阻塞当前代码；定时到期后回调在下一次调度点执行。
- 定时由 VM 调度器的微秒级定时器原生调度（回调闭包即协程本体，无中间包装层）：`milliseconds` 为 `float` 型毫秒，支持小数（如 `0.005` = 5 微秒、`16.6` = 16.6 毫秒）。
- 触发精度：调度器空闲等待时按微秒时钟贴近唤醒——亚毫秒定时精度为微秒级；整毫秒定时受平台睡眠粒度影响通常有毫秒级正偏差（不会提前）。存在 isolate 时定时唤醒经毫秒级条件变量，亚毫秒部分最多晚约 1 毫秒。
- `callback` 必须是**无参函数**：带参函数会运行期报错；返回值被忽略。
- root 上下文（如 `_main_` 直接执行中）绑定的回调，需要主流程让出（`yield` / `await` / `Coroutine.delay`）或主流程结束后才会执行。
- 单线程协作调度：回调执行期间其它协程不会并发运行（回调内长时间自旋/阻塞会卡住整个程序）。
- `cancel()` 对未触发的定时回调立即生效：协程直接结束（不再执行回调）、等待方收到取消异常。

### 用例

```sl
import Std;

Demo
{
    static fun()
    {
        # 1. 匿名闭包 + 亚毫秒
        OS.Timer.setTimeout( 0.5f, function()
        {
            Console.println( "0.5ms 后触发" )
        } )

        # 2. 成员方法引用（触发后修改实例状态）
        Demo d = Demo()
        OS.Timer.setTimeout( 100.5f, d.onTimeout )

        # 3. 取消定时
        Task t = OS.Timer.setTimeout( 500.0f, function()
        {
            Console.println( "不会执行" )
        } )
        t.cancel()

        # 等待已绑定的回调执行完
        Task t2 = OS.Timer.setTimeout( 1.5f, Demo.staticCb )
        t2.awaitTask()
    }

    int hits = 0

    void onTimeout()
    {
        this.hits = this.hits + 1
    }

    static void staticCb()
    {
        Console.println( "静态方法引用触发" )
    }
}
```

### 注意事项与已知坑

- 需要阻塞等待（而不是回调）时直接用 `Coroutine.delay(ms)`；需要亚毫秒精度的测量用 `OS.Timer.clockMicros()` 自行打点。
- 与 `OS.Timer.sleep` 的区别：`sleep` 是真阻塞（冻结整个线程/调度器）；`setTimeout` 不阻塞调用方。
- 按字符串方法名绑定不受支持：请直接传方法引用或匿名函数。
- 定时回调等待期间，`Task.status` 为 `Created`、`blockedReason` 为 `Delay`（定时启动前协程从未被调度）。
