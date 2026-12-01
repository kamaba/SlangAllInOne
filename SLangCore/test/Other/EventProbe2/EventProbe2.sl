import Std;
import Core;

# EventProbe2 - 冷进程 Map/List 泛型组合诊断矩阵
# 背景：ExpendTest 全套（含 EventTest 18 项 PASS）正常，但本独立探针
# 进程中 Std.EventEmitter.on() 注册后 listenerCount 恒 0；EventProbe
# bisect2（局部 Map<string, List<Function>> 写后读 null）同样失败。
# 本探针在“冷进程”（无任何前置容器热身）下逐组合定位失效边界：
#   p1 Map<string,int>          基线（标量 value）
#   p2 Map<string,List<int>>    嵌套泛型 value
#   p3 Map<string,List<Function>> 事件系统实际形态
#   p4 Map<string,Function>     直接函数 value
#   p5 containsKey 交替读路径
# 每组同时打印 get 读值与 keys 数量（区分“写入失效” vs “读取失效”）。

namespace EventProbeNS2
{
    class EventProbe2
    {
        static fun()
        {
            Console.println( "===== EventProbe2 start =====" )

            # q1: int key map（判别 key 类型影响）
            Map<int, int> q1m = Map<int, int>()
            q1m[1] = 41
            int q1v = q1m[1]
            Console.println( "q1 map<int,int> get=" + q1v.toString()
                + " keys=" + q1m.keys.length.toString()
                + " length=" + q1m.length.toString() )

            # q2: string key 经 .add() 显式调用（判别 _setItem_ vs add）
            Map<string, int> q2m = Map<string, int>()
            bool q2r = q2m.add( "a", 41 )
            Console.println( "q2 add ret=" + q2r.toString()
                + " keys=" + q2m.keys.length.toString() )

            # q3: 容量构造 + string key（判别首插 grow 路径）
            Map<string, int> q3m = Map<string, int>( 4 )
            q3m["a"] = 41
            Console.println( "q3 cap-map get=" + q3m["a"].toString()
                + " keys=" + q3m.keys.length.toString() )

            # q4: hashCode getter 直调（string / int 接收者）
            string q4s = "abc"
            int q4h = q4s.hashCode
            Console.println( "q4 str hashCode=" + q4h.toString() )
            int q4i = 41
            int q4h2 = q4i.hashCode
            Console.println( "q4 int hashCode=" + q4h2.toString() )

            # q5: SystemObjectGetHashCode 直调系统调用（object 实参）
            object q5o = "xyz"
            int q5h = SystemObjectGetHashCode( q5o )
            Console.println( "q5 sys hash=" + q5h.toString() )

            # q6: 控制组 List<Function> 往返直调（冷进程已知可用）
            List<Function> q6l = List<Function>()
            var q6fn = function()
            {
                Console.println( "  q6 fired" )
                ret 7
            }
            q6l.add( q6fn )
            Function q6back = q6l[0]
            Console.println( "q6 list<Function> back=" + ( q6back == null ? "null" : "fn" ) )
            if q6back != null
            {
                object r = SystemClosureInvoke( q6back, Array<object>( 0 ) )
                Console.println( "q6 invoke ret=" + r.toString() )
            }

            Console.println( "===== EventProbe2 end =====" )
        }
    }
}
