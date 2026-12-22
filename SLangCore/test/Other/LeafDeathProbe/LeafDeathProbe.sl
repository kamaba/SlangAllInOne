import Std;
import Core;

# LeafDeathProbe — f12b/f12c 判决探针（2026-12-18 泄漏审计第四轮）
# 场景 1（catch 索引空间错配，f12c）：try 块内调用 leaf 直执行方法，其被调者
#   抛异常 → 帧弹出恢复 leaf 语境 → catch 跳转按 leaf 的 offsets 解析。
#   修前：catch 静默丢失（caughtCount=0）或错位执行；修后：catch 正常命中。
# 场景 2（协程死亡 leaf 行泄漏，f12b/f12c）：spawn 闭包调 leaf 方法（其被调者
#   抛未捕获异常）→ 协程死亡 → leaf 行（arg/loc/ret 三块+缓冲）无人释放。
#   差分基线：同形状但 throw 方法非 leaf（死亡路径无 leaf 行）。修前 leaf 波
#   增量显著高于基线波；修后两者收敛。
# leaf 判据：leafThrowMix 全白名单 opcode + 3 槽全直标量 + 小体。
enum LeafDeathError extends Error
{
    Boom = { code = 901, message = "leaf-death" }
}

LeafDeathProbe
{
    static Int32 acc = 0
    static Int32 caughtCount = 0
    static Int32 diedCount = 0

    static Int32 leafThrowMix( Int32 a )
    {
        Int32 b = boomHelper( a )
        Int32 c = a * 3
        ret b + c
    }

    static Int32 boomHelper( Int32 x ) throws
    {
        throw LeafDeathError.Boom
        ret 0
    }

    # 基线：throw 方法非 leaf（Throw 不在白名单），死亡路径无 leaf 行
    static Int32 boomDirect( Int32 x ) throws
    {
        throw LeafDeathError.Boom
        ret 0
    }

    static void ckpt( string name )
    {
        Memory.mimallocCollect( false )
        Console.println( "[CKPT " + name + "] objs=" + Memory.objectCount().toString()
            + " totA=" + Memory.totalAllocated().toString()
            + " totF=" + Memory.totalFreed().toString()
            + " miCur=" + Memory.mimallocCurrentBytes().toString()
            + " miCom=" + Memory.mimallocCommittedBytes().toString() )
    }

    # 场景 1：try 内调 leaf，被调者抛异常 → catch 必须命中
    static void caughtLeafCase( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            label t1
            {
                acc = acc + leafThrowMix( 5 )
            }
            catch
            {
                caughtCount = caughtCount + 1
            }
            i = i + 1
        }
        Console.println( "caughtLeaf caught=" + caughtCount.toString()
            + " of " + n.toString() )
    }

    # 场景 2a 基线波：spawn 闭包直接调非 leaf throw 方法
    static void baseWave( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            Coroutine.spawnClosure0( function()
            {
                acc = acc + boomDirect( 5 )
            } )
            i = i + 1
        }
        Coroutine.delay( 50 )
    }

    # 场景 2b leaf 波：spawn 闭包调 leaf 方法（其被调者抛）→ 死亡路径带 leaf 行
    static void leafWave( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            Coroutine.spawnClosure0( function()
            {
                acc = acc + leafThrowMix( 5 )
            } )
            i = i + 1
        }
        Coroutine.delay( 50 )
    }

    static void fun()
    {
        Console.println( "===== LeafDeathProbe start =====" )
        caughtLeafCase( 200 )
        ckpt( "p0" )
        baseWave( 10000 )
        ckpt( "b1" )
        baseWave( 10000 )
        ckpt( "b2" )
        leafWave( 10000 )
        ckpt( "l1" )
        leafWave( 10000 )
        ckpt( "l2" )
        leafWave( 10000 )
        ckpt( "l3" )
        Console.println( "LeafDeathProbe acc=" + acc.toString() )
    }
}
