import Std;
import Core;

# LeakChanProbe（leak audit round 4 嫌疑 E 判决探针）：
# 通道 waiter 节点在 cancel 路径不注销。
# 机制：有界满通道 send 挂起 → waiter 节点入 send_q → Task.cancel 唤醒
# 重跑 → 入口取消检查抛 -63 → 协程死亡，节点滞留（16B/次）。
# vm_sys_channel_send/cancel 路径（coroutine_system_method.c L2049/
# L1927-1939）无按协程注销 API（wake_one 只摘队头）。
# 判据：ch.close() 触发 wake_all 逐节点 free——泄漏真实时
# close 前后 miCur 差 ≈ N × 16B；修复后差值归零。
# 干扰项：Task wrapper 注册表条目随死协程句柄滞留（记录级设计），
# 但 close 不触碰它们，不影响 close 差值判据。

LeakChanProbe
{
    static Int32 acc = 0
    static Channel<object> ch = null

    static void ckpt( string name )
    {
        Console.println( "[CKPT " + name + "] objs=" + Memory.objectCount().toString()
            + " totA=" + Memory.totalAllocated().toString()
            + " totF=" + Memory.totalFreed().toString()
            + " gcCyc=" + Memory.gcCycleCount().toString()
            + " miCur=" + Memory.mimallocCurrentBytes().toString()
            + " miReq=" + Memory.mimallocRequestedBytes().toString()
            + " miCom=" + Memory.mimallocCommittedBytes().toString() )
    }

    static void churnShell( Int32 rounds, Int32 batch )
    {
        # 斜率归因：无通道（无 waiter 节点）纯 spawn→die churn，
        # 对照通道+cancel 形态分离协程壳/注册表/writer 三者贡献。
        Int32 r = 0
        while ( r < rounds )
        {
            Int32 k = 0
            while ( k < batch )
            {
                Coroutine.spawnClosure0( function() { } )
                k = k + 1
            }
            Coroutine.yieldNow()
            r = r + 1
        }
    }

    static void churn( Int32 rounds, Int32 batch )
    {
        Int32 r = 0
        while ( r < rounds )
        {
            List<Task> ts = List<Task>()
            Int32 k = 0
            while ( k < batch )
            {
                ts.add( Coroutine.spawnClosure0( function()
                {
                    ch.send( 1 )
                } ) )
                k = k + 1
            }
            # 让整批协程跑到 send 挂起（满通道）
            Coroutine.yieldNow()
            if ( r == 0 )
            {
                Console.println( "diag batch0 count=" + ch.count.toString() )
            }
            k = 0
            while ( k < batch )
            {
                Task t = ts[ k ] as Task
                if ( t.cancel() )
                {
                    acc = acc + 1
                }
                k = k + 1
            }
            # 让取消传播、协程死亡落定
            Coroutine.yieldNow()
            r = r + 1
        }
    }

    static void run()
    {
        Console.println( "===== LeakChanProbe start =====" )
        Memory.setMode( MemoryMode.MODE_GC )
        ch = Channel<object>( 1 )
        ch.send( 0 )
        Console.println( "diag init count=" + ch.count.toString() )
        # 对照：无协程 churn 的 collect × channel 交互（数据丢失判决）
        Channel<object> ch2 = Channel<object>( 4 )
        ch2.send( 42 )
        ch2.send( 43 )
        # 局部副本：本轮注释——隔离 static-only 形态（run8 带 local 免疫已证实）
        #Channel<object> chLocal = ch
        Console.println( "ctrl before count=" + ch2.count.toString() )
        Memory.collect()
        Console.println( "ctrl after-collect chid=" + ch._chid.toString() + " count=" + ch.count.toString() + " ch2count=" + ch2.count.toString() )
        object v1 = ch2.recv()
        Console.println( "ctrl recv1=" + ( v1 == null ? "null" : v1.toString() ) )
        object v2 = ch2.recv()
        Console.println( "ctrl recv2=" + ( v2 == null ? "null" : v2.toString() ) )
        ckpt( "P0-baseline" )

        churn( 100, 500 )
        Console.println( "diag after-churn count=" + ch.count.toString() + " closed=" + ch.isClosed.toString() + " cancelled=" + acc.toString() )
        Console.println( "diag pre-collect chid=" + ch._chid.toString() )
        Int32 freed = Memory.collect()
        Console.println( "diag post-collect chid=" + ch._chid.toString() + " count=" + ch.count.toString() + " closed=" + ch.isClosed.toString() + " freed=" + freed.toString() )
        ckpt( "P1-churned-50k" )

        churn( 100, 500 )
        freed = Memory.collect()
        Console.println( "collect freed=" + freed.toString() )
        ckpt( "P2-churned-100k" )

        churnShell( 100, 500 )
        freed = Memory.collect()
        Console.println( "collect freed=" + freed.toString() )
        ckpt( "P4-shell-churned-50k" )

        Console.println( "channel count=" + ch.count.toString() + " cancelled=" + acc.toString() )

        ch.close()
        ckpt( "P3-closed" )

        Console.println( "===== LeakChanProbe end acc=" + acc.toString() + " =====" )
    }
}
