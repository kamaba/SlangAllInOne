import Std;

# ============================================================================
# AttrProbe.sl — P6b 契约形态 C 探针（独立最小工程，绕开 ExpendTest 既有崩溃）
#
# 目的：在契约 AOP 全量实现前取证两点（ATTRIBUTE_DESIGN.md P6b）：
#   ① enter 钩子时点，宿主方法的绑定实参是否可达（requires 读形参）；
#   ② exit 钩子时点，宿主方法的返回值是否可达（ensures 读返回值）。
#
# C 侧探针由 SL_ATTR_PROBE=1 打开，在 vm_runtime_attribute.c 的
# method_enter / method_exit 钩子里只读 dump：
#   - enter：runtime_arg_objs[] 绑定实参（名/类型/值）+ return_list 类型；
#   - exit：求值栈顶（kind + 解码值）+ 返回槽行指针（证 callee 返回槽已释放）。
# 本 SL 侧只负责触发带标签的宿主方法；判定以 C 侧 stderr dump 为准。
# ============================================================================

# ── Runtime/Method 触发型标签（复用 P7 触发通道）──
public class ProbeTag extends Attribute
{
    _init_()
    {
        this._attributeStage = EAttributeStage.Runtime
        this._attributeTargets = EAttributeTarget.Method
    }

    public override ProbeTag _enter_()
    {
        # C2 通道：按位置取宿主绑定实参（0 基：a=17, b=2.5, c="hello"）
        object lvPA = this.hostArgAt( 0 )
        object lvPB = this.hostArgAt( 1 )
        object lvPC = this.hostArgAt( 2 )
        # 越界（实参只有 3 个）/ 负位置：应返 null
        object lvPRange = this.hostArgAt( 3 )
        object lvPNeg = this.hostArgAt( -1 )
        if lvPA != null && lvPB != null && lvPC != null
        {
            Int32 lvPAInt = lvPA as Int32
            double lvPBDbl = lvPB as double
            string lvPCStr = lvPC as string
            if lvPAInt == 17
            {
                if lvPBDbl == 2.5
                {
                    if lvPCStr == "hello"
                    {
                        if lvPRange == null && lvPNeg == null
                        {
                            Console.println( "[AttrProbe] enter argsAt OK" )
                        }
                    }
                }
            }
        }
        ret this
    }

    public override void _exit_()
    {
        # C2 通道：取宿主返回值（void 方法返 null，跳过转型）
        object lvR = this.hostResult()
        if lvR != null
        {
            double lvRDbl = lvR as double
            if lvRDbl == 19.5
            {
                Console.println( "[AttrProbe] exit result OK" )
            }
        }
    }
}

# ── 探针宿主：三类型实参 + double 返回；另有 void 返回对照 ──
public class AttrProbeHost
{
    # Int32 / double / string 三类型实参，double 返回 17 + 2.5 = 19.5
    @ProbeTag()
    public double probeEnter( Int32 a, double b, string c )
    {
        double lvSum = a.toFloat64() + b
        ret lvSum
    }

    # void 返回：exit 栈顶应无返回值
    @ProbeTag()
    public void probeVoid( Int32 a )
    {
    }

    _init_()
    {
    }
}

public class AttrProbeTest
{
    static fun()
    {
        AttrProbeHost lvHost = AttrProbeHost()
        double lvGot = lvHost.probeEnter( 17, 2.5, "hello" )
        if lvGot == 19.5
        {
            Console.println( "[AttrProbe] return OK" )
        }
        else
        {
            Console.println( "[AttrProbe] return FAIL" )
        }
        lvHost.probeVoid( 9 )
    }
}
