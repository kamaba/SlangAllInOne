import Std;
import Math;

# 契约硬中止·未捕获探针：验证 abort 未被 try/catch 捕获时
#   1) 宿主方法体不执行（bodyRuns 保持 0）
#   2) 异常按既有未捕获链终止运行（error_code=-90 / is_running=0），不崩溃
#   3) 调用点之后的语句不再执行
class AbortHost
{
    static Int32 bodyRuns = 0

    @Require("a > 0")
    public Int32 mustPositive( Int32 a )
    {
        AbortHost.bodyRuns = AbortHost.bodyRuns + 1
        ret a
    }
}

class ContractAbortProbe
{
    static fun()
    {
        Console.println( "before abort" )
        Contract.hardAbort = true
        AbortHost lvH = AbortHost()
        Int32 lvNeg = 0 - 1
        Int32 lvR = lvH.mustPositive( lvNeg )
        Console.println( "AFTER abort (must not print) bodyRuns=" + AbortHost.bodyRuns.toString() + " r=" + lvR.toString() )
    }
}
