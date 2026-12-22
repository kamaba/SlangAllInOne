import Std;
import Core;

# LeafLeakProbe — f12 leaf 直执行体行缓冲泄漏判决探针（2026-12-18）
# 机理：leaf 行模板 memcpy 进入（member_data_buffer=NULL），执行期首写经
# ensure_member_data_slice 惰性 base_malloc0（owns=1）；vm_execute_leaf_return
# 三行不 destroy 直接还池 → 缓冲指针被下一次 take 的 memset / 模板 memcpy
# 覆盖 → 每次 leaf 调用泄 (arg+loc+ret) 组小分配，线性无稳态。
# 判据：两波等量调用，修前 miCom 逐波单调上涨（~64B/调用）；修后同水位。
# leafTwist 全白名单 opcode + 5 槽全直标量 + 小体 → CallStatic 路径 leaf 直执行。
LeafLeakProbe
{
    static Int32 acc = 0

    static Int32 leafTwist( Int32 a, Int32 b )
    {
        Int32 c = a * b + 7
        Int32 d = c - a
        ret d + c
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

    static void wave( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            acc = acc + leafTwist( i, i + 3 )
            i = i + 1
        }
    }

    static void fun()
    {
        Console.println( "===== LeafLeakProbe start =====" )
        ckpt( "p0" )
        wave( 200000 )
        ckpt( "p1" )
        wave( 200000 )
        ckpt( "p2" )
        wave( 200000 )
        ckpt( "p3" )
        Console.println( "LeafLeakProbe acc=" + acc.toString() )
    }
}
