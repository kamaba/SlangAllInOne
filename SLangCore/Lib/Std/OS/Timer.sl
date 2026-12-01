namespace OS
{
    # Timer 提供高精度时钟和延时功能，类似 Dart 的 Stopwatch、C# 的 Stopwatch、Swift 的 DispatchSourceTimer
    # 用法:
    #   OS.Timer t = new()
    #   t.start()
    #   ... 执行代码 ...
    #   Int64 elapsed = t.elapsed
    #   Console.println("耗时: " + elapsed.toString() + "ms")
    #
    #   OS.Timer.sleep(500)  # 阻塞当前线程 500ms；协程内非阻塞等待请用 Coroutine.delay
    #   Int64 now = OS.Timer.now()  # Unix 毫秒时间戳
    #   Int64 clock = OS.Timer.clock()  # 高精度单调时钟
    #   Int64 us = OS.Timer.clockMicros()  # 高精度单调时钟（微秒）
    #   OS.Timer.setTimeout( 0.5f, function() { Console.println("0.5ms 后触发") } )  # 定时回调
    public class Timer
    {
        # 单调时钟起点（毫秒）
        Int64 _startMillis = 0
        # 停止时记录的终点
        Int64 _stopMillis = 0
        # 是否正在运行
        bool _isRunning = false

        # 高精度单调时钟（毫秒），用于基准测试
        # 类似 C# Stopwatch.GetTimestamp() / Dart DateTime.now().millisecondsSinceEpoch
        static Int64 clock()
        {
            ret SystemTimerClock()
        }

        # 高精度单调时钟（微秒），与 clock() 同源单调时钟
        # 用于亚毫秒级计时；时钟起点与 clock() 对齐（值恰为 clock() 的 1000 倍附近）
        static Int64 clockMicros()
        {
            ret SystemTimerClockMicros()
        }

        # Unix 时间戳（毫秒）
        # 类似 C# DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / Dart DateTime.now().millisecondsSinceEpoch
        static Int64 now()
        {
            ret SystemTimerNowMillis()
        }

        # 真阻塞睡眠指定毫秒数：冻结调用线程（单线程 VM 下会连带暂停协程调度器）
        # 类似 C# Thread.Sleep(ms) / Swift Thread.sleep(for:)
        # 协程内非阻塞等待请用 Coroutine.delay(ms)
        static void sleep(int milliseconds)
        {
            SystemSleep(milliseconds)
        }

        # 绑定定时回调：等待 float 毫秒后以协程方式调用 callback，立即返回 Task
        # 由 VM 调度器微秒级定时器原生调度（回调即协程本体，无中间包装）
        # milliseconds 支持小数（如 0.005 = 5 微秒、16.6 = 16.6 毫秒）；非正值视为 0
        # callback 必须是无参函数，可以是匿名函数/闭包，也可以是方法引用
        # （obj.memberFn / Class.staticFn / this.memberFn），返回值被忽略
        # 类似 JS setTimeout(callback, ms) / C# Task.Delay + ContinueWith / Swift DispatchQueue.main.asyncAfter
        # 用法:
        #   OS.Timer.setTimeout( 0.5f, function() { Console.println("0.5ms 到") } )
        #   OS.Timer.setTimeout( 100.5f, obj.onTimeout )
        # 返回的 Task 可用 cancel() 取消（取消立即生效，回调不再执行、协程直接结束）、
        # status/isDead 查询状态、awaitTask 等待回调执行完成
        # 注意:
        #   - 定时为微秒级定长：调度器空闲等待时会以微秒时钟贴近唤醒（亚毫秒定时精度为
        #     微秒级）；整毫秒定时在平台睡眠粒度下通常有毫秒级正偏差
        #   - 协程单线程协作调度：回调在下一次调度点触发——root 上下文（如 _main_ 直接
        #     执行中）需要主流程让出（yield/await/delay）或结束后才会执行回调
        #   - 存在 isolate 时定时唤醒经毫秒级条件变量（亚毫秒部分最多晚约 1ms）
        static Task setTimeout( float milliseconds, Function callback )
        {
            ret SystemCoroutineSpawnDelayed( callback, milliseconds ) as Task
        }

        # 开始计时
        # 类似 C# Stopwatch.Start() / Dart Stopwatch.start()
        void start()
        {
            this._startMillis = SystemTimerClock()
            this._isRunning = true
        }

        # 停止计时
        # 类似 C# Stopwatch.Stop() / Dart Stopwatch.stop()
        void stop()
        {
            if this._isRunning
            {
                this._stopMillis = SystemTimerClock()
                this._isRunning = false
            }
        }

        # 重置计时器
        # 类似 C# Stopwatch.Reset() / Dart Stopwatch.reset()
        void reset()
        {
            this._startMillis = 0
            this._stopMillis = 0
            this._isRunning = false
        }

        # 重启计时器（等价于 reset + start）
        # 类似 C# Stopwatch.Restart()
        void restart()
        {
            this.reset()
            this.start()
        }

        # 已耗时（毫秒）
        # 如果正在运行，返回从 start 到当前的毫秒数
        # 如果已停止，返回从 start 到 stop 的毫秒数
        # 类似 C# Stopwatch.ElapsedMilliseconds / Dart Stopwatch.elapsedMilliseconds
        get Int64 elapsed()
        {
            if this._isRunning
            {
                ret SystemTimerClock() - this._startMillis
            }
            ret this._stopMillis - this._startMillis
        }

        # 是否正在运行
        # 类似 C# Stopwatch.IsRunning / Dart Stopwatch.isRunning
        get bool isRunning()
        {
            ret this._isRunning
        }
    }
}
