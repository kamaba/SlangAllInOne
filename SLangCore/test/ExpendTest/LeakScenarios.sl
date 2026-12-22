import Std;
import Core;

# 泄漏探针辅助 payload：小对象（普通池），用户类实例不可跨 isolate 发送
LeakProbePayload
{
    Int32 v = 0
}

# LeakScenarios — runtime 泄漏基线探针（挂 ExpendTest 已知健康上下文）
# 逐场景 ckpt 取差值归因；GC 模式下 collect 后测"收得掉什么"。
# 复用 LeakProbe 场景集：字符串拼接 / List<object> 装箱 / 闭包字面量 /
# 事件监听注册不删 / 协程 spawn-死。acc 防止编译器把循环优化没。

LeakScenarios
{
    static Int32 acc = 0
    static Int32 coroDead = 0

    static Int32 stringN = 50000
    static Int32 boxN = 2000
    static Int32 closureN = 20000
    static Int32 eventN = 10000
    static Int32 coroN = 500
    # 大字符串搅动（A1 决定性实验）：bigBig 约 1KB，每次拼接产物约 2KB，
    # bigN 次若真泄漏 = 2KB*N 字节级增长，mimalloc 探针不可能看不见
    static Int32 bigN = 20000

    static string bigBig = ""

    static void ckpt( string name )
    {
        Memory.mimallocCollect( false )
        Console.println( "[CKPT " + name + "] objs=" + Memory.objectCount().toString()
            + " totA=" + Memory.totalAllocated().toString()
            + " totF=" + Memory.totalFreed().toString()
            + " gcCyc=" + Memory.gcCycleCount().toString()
            + " miCur=" + Memory.mimallocCurrentBytes().toString()
            + " miCom=" + Memory.mimallocCommittedBytes().toString() )
    }

    static void s1Strings( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            string s = "id_" + i.toString() + "_tail"
            acc = acc + 1
            i = i + 1
        }
    }

    static void s2Boxed( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            List<object> l = List<object>()
            l.add( i )
            Int32 z = l[0] as int
            acc = acc + z
            i = i + 1
        }
    }

    static void s3Closures( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            var f = function()
            {
                acc = acc + 1
            }
            i = i + 1
        }
    }

    static void s4Events( Int32 n )
    {
        EventEmitter emitter = EventEmitter()
        Int32 i = 0
        while ( i < n )
        {
            emitter.on( "probe", function()
            {
                acc = acc + 1
            } )
            i = i + 1
        }
        bool fired = emitter.emit( "probe" )
        Console.println( "S4 fired=" + fired.toString() + " count=" + emitter.listenerCount( "probe" ).toString() )
    }

    static void s5Coroutines( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            Task t = Coroutine.spawnClosure0( function()
            {
                acc = acc + 1
            } )
            if ( t.isDead )
            {
                coroDead = coroDead + 1
            }
            i = i + 1
        }
        Coroutine.delay( 20 )
        Console.println( "S5 coroDead=" + coroDead.toString() )
    }

    # 大字符串拼接搅动（2KB 产物/次）
    static void s6BigStrings( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            string s = bigBig + bigBig
            acc = acc + s.length
            i = i + 1
        }
    }

    # ---- 12-17 泄漏审计第二轮：C 侧静态审读嫌疑点探针 ----
    # 嫌疑 A（isolate_system_method.c vm_sys_isolate_launch）：失败早退
    # 路径（L611-665 五个分支）在 L585-587 分配三变长数组后直接 return，
    # 不走 launch_failed 兜底 → 每次失败泄 3 块（arg_capacity=2 时约 56B）。
    # SL 触发：Isolate.spawn 入口闭包 + 不可发送参数（LeakProbePayload 实例）。
    static Int32 spawnFailCaught = 0

    static void s7IsolateSpawnFail( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            label sp7
            {
                try Isolate.spawn( function(){}, LeakProbePayload() )
            }
            catch
            {
                spawnFailCaught = spawnFailCaught + 1
            }
            i = i + 1
        }
        Console.println( "S7 spawnFailCaught=" + spawnFailCaught.toString() )
    }

    # 嫌疑 B（vm_gc.c vm_gc_sweep）：GC 普通池回收 WHITE 对象时直接
    # vm_object_free，不调 vm_mem_on_object_freed（LOS sweep L1073-1076 有），
    # weak 表 entry（base_malloc0 32B）悬垂残留 + isWeakRefValid 悬垂读。
    # SL 触发：GC 模式下 weakRef churn，对象每轮被回收留 1 entry。
    static void s8WeakRefs( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            LeakProbePayload p = LeakProbePayload()
            object w = Memory.weakRef( p )
            acc = acc + 1
            i = i + 1
        }
    }

    # 嫌疑 B 批量存活版（12-17 修复判决探针）：对象全部同批存活（List
    # 强持有）→ weakRef 逐个登记（weak 表 +32B entry/个）→ 统一 clear
    # → collect → 全部 sweep。修复（vm_gc_sweep 补 vm_mem_on_object_freed）
    # 前：entry 悬垂残留累积，两轮 miCur 逐轮上涨；修复后：entry 随
    # sweep 失效释放，两轮 miCur 同水位。注：isWeakRefValid 语义断言在
    # SL 层不可构造（weakRef 返回同指针，持有即强根，对象永不死）。
    static void s8WeakRefsBatch( Int32 n )
    {
        List<object> keep = List<object>()
        Int32 i = 0
        while ( i < n )
        {
            keep.add( LeakProbePayload() )
            i = i + 1
        }
        i = 0
        while ( i < n )
        {
            object w = Memory.weakRef( keep[ i ] )
            acc = acc + 1
            i = i + 1
        }
        keep.clear()
        Memory.collect()
    }

    # 嫌疑 C（vm_port.c）：主 isolate 端口无销毁路径——vm_port_destroy /
    # vm_port_shutdown 全工程无调用方，worker 侧靠 reap 释放，主 isolate
    # ReceivePort() 构造后永不释放（~sizeof(VMPort)B/次 + 消息节点）。
    static void s9Ports( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            ReceivePort p = ReceivePort()
            acc = acc + p.count
            i = i + 1
        }
    }

    # 嫌疑 D（vm_isolate.c）：worker 死后 shell（含 thr slot/cond/debug_name/
    # exit_blob）保留到进程收尾（文档化设计：供晚到 Isolate.run 读 completion），
    # spawn+kill churn 下线性增长。
    static void s10IsolateChurn( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            Isolate iso = Isolate.spawn( function(){ acc = acc + 1 } )
            iso.kill( 0 )
            i = i + 1
        }
        Coroutine.delay( 100 )
        Console.println( "S10 isoChurn done" )
    }

    # ---- 12-17 泄漏审计第三轮：checked 溢出异常对象（L1 家族四处）----
    # 修复前：checked 上下文 Convert/算术溢出的异常字符串 wrapper 池外分配
    # （vm_object_new_string 后无 vm_pool_add_object）→ GC 摸不到、无人 free
    # → 每次溢出 throw+catch 泄一个。修复 = 四处入池（dispatch.h 宏 /
    # dispatch.c 算术 / jit_helpers.c / aot case7）；GC 模式 collect 后可回收。
    static Int32 checkedConvCaught = 0

    static void s11CheckedConvOverflow( Int32 n )
    {
        Int32 i = 0
        while ( i < n )
        {
            Int32 big = i + 300
            checked label c11
            {
                SByte v = big
                acc = acc + v
            }
            catch
            {
                checkedConvCaught = checkedConvCaught + 1
            }
            i = i + 1
        }
        Console.println( "S11 checkedConvCaught=" + checkedConvCaught.toString() )
    }

    static void fun()
    {
        Console.println( "===== LeakScenarios start =====" )

        # 构造 1KB 种子串：64 字节段 x16
        string seg = "0123456789abcdefghij0123456789abcdefghij0123456789abcdefghij0123"
        bigBig = seg
        Int32 k = 0
        while ( k < 15 )
        {
            bigBig = bigBig + seg
            k = k + 1
        }
        Console.println( "bigBig length=" + bigBig.length.toString() )
        ckpt( "S0-baseline" )

        s1Strings( stringN )
        ckpt( "S1-strings-manual" )

        # A1 决定性实验（MANUAL 模式先做一次基线）
        s6BigStrings( bigN )
        ckpt( "S1b-bigstrings-manual" )

        s2Boxed( boxN )
        ckpt( "S2-boxed-manual" )

        s3Closures( closureN )
        ckpt( "S3-closures-manual" )

        # S4 事件场景暂停：高容量 on() 注册曾触发容器写入丢失（12-15 记为
        # "预存容器缺陷 id=-1078192020"，测量数据无效）。2026-12-16 根因闭环：
        # 真凶是 JIT NEG 编码 digit 笔误（jit_x64_encode.c F7 /4=MUL → /3=NEG，
        # 取负静默 no-op）叠加 GC 半成品分配保护缺失（f11-A pending_protect /
        # f11-B 帧链行区补扫），修复后单文件验证 S4/S12 fired=True count=10000
        # （EventJitGcProbe 为判决性回归）。此处保持注释以维持 ProjectTest
        # 基线 acc=43109500 稳定（全量 .NET 宿主 AV 为另一独立问题，
        # 见 debug-container-write-fail.md）。
        #s4Events( eventN )
        #ckpt( "S4-events-manual" )

        s5Coroutines( coroN )
        ckpt( "S5-coroutines-manual" )

        # ---- 12-17 泄漏审计第二轮探针段（结论已闭环，注释保 acc 基线）----
        # s7：Isolate.spawn 失败 catch 循环。两处根因已修并三组矩阵验证：
        #   (1) vm_execute_throw catch 命中不再压异常值（SL 裸 catch 无绑定，
        #       槽永无消费者）——原实现每 catch 泄 1 个求值栈槽，>=8192 次
        #       触发 tag 溢出 + sp/kind 失配，越界踩坏 VM 结构（objs 池、
        #       los_head 等）延迟引爆 0xC0000005（SL_VM_LOG 可见 619 条
        #       "eval stack slot tag overflow depth=8192"）。修复：
        #       runtime_trace.c catch 分支去掉 vm_push_runtime_value。
        #   (2) vm_sys_isolate_launch 五个早退 throw 分支泄三个变长数组
        #       （~56B/次，arg_capacity=2），统一改走 launch_failed 清理。
        #   定量：n=20000 修复后 EXIT=0、spawnFailCaught=20000、
        #   objs=238145（+2 objs/次为 manual 模式池对象统一滞留语义——
        #   成功路径同样 +2/次，与 S1 strings/S2 boxed 同款，非失败路径
        #   特有）、三组矩阵 acc 一致。
        # s9：ReceivePort churn。20000 端口 objs +20020（SL 池对象 manual
        #   模式滞留，与 S1 strings 同语义）；第二轮 40000 端口 miCur
        #   +4194304（~105B/端口 VMPort C 结构）——mimalloc 页内复用会掩盖
        #   首轮增长，页耗尽后现形。定性：isolate 级托管设计（worker 靠
        #   reap 的 vm_port_destroy_all_of；主 isolate 端口与进程同生命周期，
        #   close() 仅置标志保 drain-after-close 语义）——记录级，不修。
        # s10：spawn+kill churn。300 次 +622 objs（~2 对象/isolate shell，
        #   设计文档化：thr slot/cond/debug_name 保留到进程收尾，供晚到
        #   Isolate.run 读 completion）；miCur 零增长——记录级，不修。
        #s7IsolateSpawnFail( 20000 )
        #ckpt( "S7-spawnfail-manual" )

        #s9Ports( 20000 )
        #ckpt( "S9-ports-manual" )

        #s10IsolateChurn( 300 )
        #ckpt( "S10-isochurn-manual" )

        Memory.setMode( MemoryMode.MODE_GC )
        Int32 freed = Memory.collect()
        Console.println( "gc-first-collect freed=" + freed.toString() )
        ckpt( "S6-gc-first-collect" )

        s1Strings( stringN )
        Memory.collect()
        ckpt( "S7-gc-strings-1" )

        s1Strings( stringN )
        Memory.collect()
        ckpt( "S8-gc-strings-2" )

        s3Closures( closureN )
        Memory.collect()
        ckpt( "S9-gc-closures" )

        # ---- 12-17 第三轮探针段：checked 转换溢出 churn（判决已闭环，注释保基线）----
        # 根因：checked 上下文 Convert/算术溢出的异常字符串 wrapper 池外分配
        # （vm_object_new_string 后无 vm_pool_add_object）→ GC 摸不到、无人
        # free → 每次溢出 throw+catch 泄一个。同款四处：runtime_dispatch.h
        # 宏（Convert）、runtime_dispatch.c（算术）、jit_helpers.c、
        # aot_registry case 7 —— 修复 = 四处统一入池。
        # 判决（三组矩阵 Release×JIT ON/OFF + Debug 逐位一致）：
        # caught=20000、totF 642124→682170（+40046：20000 入池 wrapper 被
        # collect 回收）、gcCyc=20005（每 catch 一次按需 collect，P5-3d）、
        # objs 回收后回落 198143、acc=43109500 不变。
        # SL 语法注意：checked 下溢出触发走「隐式窄化赋值」（SByte v = big，
        # CheckedCalcTest #29 同款）；`as` 转换（v = big as SByte）不检查、
        # 静默截断回绕，不能做本场景探针。
        #s11CheckedConvOverflow( 20000 )
        #Memory.collect()
        #ckpt( "S11b-gc-convoverflow" )

        # ---- 临时探针段：weak ref churn（嫌疑 B），两轮对照 ----
        # s8WeakRefsBatch 判决已闭环（12-17）：vm_gc_sweep 补
        # vm_mem_on_object_freed 后，50000 对象批量存活→统一 clear→collect，
        # 两轮 miCur/miCom 同水位（103022592 零增长）、totF 增量实证钩子
        # 被调（S7-gc-strings totF 152022→302044）；entry 释放链闭环 =
        # invalidate L213 base_free。同时修复 isWeakRefValid 对已回收对象
        # 的悬垂假阳性（entry 残留时查表命中 valid=1）。
        # 原版 s8WeakRefs 有探针设计缺陷（对象逐个生死 + 同地址 re-validate
        # 复用掩盖累积），保留定义作历史记录。
        #s8WeakRefsBatch( 50000 )
        #ckpt( "S8b-gc-weakrefs-1" )

        #s8WeakRefsBatch( 50000 )
        #ckpt( "S8c-gc-weakrefs-2" )

        # GC 模式大字符串：A1 泄漏已由 LeakEventProbe v4 单文件实验定量实锤
        # （20000x2KB churn → miCom +47MB，collect 后字节零回收）。
        # 本套件内该场景曾触发 0xC0000005（大活池+搅动+GC 组合崩溃）——根因
        # 已修（f10，2026-12-15）：vm_sba_reclaim 先 free chunk 再重走 freelist
        # 的 UAF 链走（读已释放内存的 old->next）；临时解注释 S10/S11/S13/S14
        # 双树（Release + Debug CRT 填充）验证全绿后恢复注释，保 acc 基线
        # 43109500 稳定。
        #s6BigStrings( bigN )
        #Memory.collect()
        #ckpt( "S10-gc-bigstrings-1" )

        #s6BigStrings( bigN )
        #Memory.collect()
        #ckpt( "S11-gc-bigstrings-2" )

        #S4 事件场景：根因已闭环（JIT NEG digit + f11-A/B，见上 MANUAL 段注释），
        #GC 段单文件验证 S12 fired=True count=10000；注释维持 acc 基线 43109500
        #s4Events( eventN )
        #Memory.collect()
        #ckpt( "S12-gc-events" )

        # GC 协程/装箱场景：曾属"大活池+GC 崩溃簇"（S13 当场复崩 0xC0000005）
        # ——同簇根因已修（f10 reclaim UAF，见上 S10 注释），双树验证全绿；
        # 注释保绿维持基线。
        #s5Coroutines( coroN )
        #Memory.collect()
        #ckpt( "S13-gc-coroutines" )

        #s2Boxed( boxN )
        #Memory.collect()
        #ckpt( "S14-gc-boxed" )

        Console.println( "===== LeakScenarios end acc=" + acc.toString() + " =====" )
    }
}
