# ============================================================================
# TimerCallbackTest.sl -- OS.Timer.setTimeout 定时回调功能测试
#
# 覆盖:
#   T1 clockMicros 基本正确性（与 clock 同源量级 / 单调）
#   T2 setTimeout 匿名闭包 + 亚毫秒 0.5f（微秒级自旋触发）
#   T3 setTimeout 成员方法引用（回调修改实例状态）
#   T4 setTimeout 静态方法引用
#   T5 setTimeout 整毫秒 + 小数 100.5f（协程调度定时触发）
#   T6 cancel 取消后回调不触发
#   T7 零值立即触发
# ============================================================================

import Std;

TimerCbTarget
{
    int hits = 0

    void onTimeout()
    {
        this.hits = this.hits + 1
    }
}

TimerCallbackTest
{
    static check( string name, bool cond )
    {
        if cond
        {
            global.println( "[TimerCallbackTest] " + name + " : OK" )
        }
        else
        {
            global.println( "[TimerCallbackTest] " + name + " : FAIL" )
            TimerCallbackTest.failCount = TimerCallbackTest.failCount + 1
        }
    }

    static int failCount = 0
    static int staticHits = 0

    static void staticCb()
    {
        TimerCallbackTest.staticHits = TimerCallbackTest.staticHits + 1
    }

    static fun()
    {
        global.println( "========== TimerCallbackTest (start) ==========" )

        # T1 clockMicros 基本正确性
        Int64 m1 = OS.Timer.clock()
        Int64 u1 = OS.Timer.clockMicros()
        Int64 u2 = OS.Timer.clockMicros()
        TimerCallbackTest.check( "T1 clockMicros 与 clock 同源量级", u1 >= m1 * 1000 - 2000 )
        TimerCallbackTest.check( "T1 clockMicros 单调不减", u2 >= u1 )

        # T2 匿名闭包 + 亚毫秒 0.5f
        Int64 t0 = OS.Timer.clockMicros()
        Int64 firedUs = -1
        Task t2 = OS.Timer.setTimeout( 0.5f, function()
        {
            firedUs = OS.Timer.clockMicros()
        } )
        t2.awaitTask()
        Int64 durUs = firedUs - t0
        global.println( "    0.5ms 定时实测: " + durUs.toString() + "us" )
        TimerCallbackTest.check( "T2 亚毫秒 0.5f 触发时长 400..5000us", durUs >= 400 && durUs <= 5000 )

        # T3 成员方法引用
        TimerCbTarget tgt = TimerCbTarget()
        Task t3 = OS.Timer.setTimeout( 1.5f, tgt.onTimeout )
        t3.awaitTask()
        TimerCallbackTest.check( "T3 成员方法引用触发一次", tgt.hits == 1 )

        # T4 静态方法引用
        Task t4 = OS.Timer.setTimeout( 1.5f, TimerCallbackTest.staticCb )
        t4.awaitTask()
        TimerCallbackTest.check( "T4 静态方法引用触发一次", TimerCallbackTest.staticHits == 1 )

        # T5 整毫秒 + 小数 100.5f
        int fired5 = 0
        Int64 ms0 = OS.Timer.clock()
        Task t5 = OS.Timer.setTimeout( 100.5f, function()
        {
            fired5 = 1
        } )
        t5.awaitTask()
        Int64 ms1 = OS.Timer.clock()
        Int64 durMs = ms1 - ms0
        global.println( "    100.5ms 定时实测: " + durMs.toString() + "ms" )
        TimerCallbackTest.check( "T5 100.5f 回调触发", fired5 == 1 )
        TimerCallbackTest.check( "T5 100.5f 触发时长 100..300ms", durMs >= 100 && durMs <= 300 )

        # T6 取消后不触发
        int fired6 = 0
        Task t6 = OS.Timer.setTimeout( 500.0f, function()
        {
            fired6 = 1
        } )
        bool okCancel = t6.cancel()
        label t6block
        {
            try t6.awaitTask()
        }
        catch
        {
        }
        TimerCallbackTest.check( "T6 取消后回调不触发", okCancel && fired6 == 0 )
        TimerCallbackTest.check( "T6 取消后任务结束", t6.isDead )

        # T7 零值立即触发
        int fired7 = 0
        Task t7 = OS.Timer.setTimeout( 0.0f, function()
        {
            fired7 = 1
        } )
        t7.awaitTask()
        TimerCallbackTest.check( "T7 零值立即触发", fired7 == 1 )

        global.println( "========== TimerCallbackTest (end) ==========" )

        if TimerCallbackTest.failCount > 0
        {
            OS.Kernel.exit( 1 )
        }
    }
}
