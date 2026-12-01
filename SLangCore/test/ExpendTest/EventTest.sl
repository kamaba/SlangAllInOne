import Std;
import Core;

# EventTest.sl - Std/Event 事件系统验证（Node.js EventEmitter 风格发布/订阅）
# 覆盖：on 匿名函数注册 / 成员函数引用注册 / 多监听器顺序触发 / emit 多参数 /
#       once 单次 / off(removeListener) / removeAllListeners（带 key 与清空）/
#       listenerCount / listeners / eventNames / 全局 Event 门面与实例隔离 /
#       emit 无监听返回 false / 监听器参数个数与 emit 实参对齐（补 null/丢弃）

EventConnHandler
{
    int hitCount = 0
    string lastWho = ""

    void onConn( string who )
    {
        this.hitCount = this.hitCount + 1
        this.lastWho = who
    }
}

EventOnceHandler
{
    int hitCount = 0

    void onTick()
    {
        this.hitCount = this.hitCount + 1
    }
}

# 自移除模式持有器：闭包体内不直接自引用（selfFn 自捕获不支持），
# 经 holder.fn 间接读取自身引用再 off。
EventRefHolder
{
    Function fn = null
}

EventTest
{
    static check( string title, bool ok )
    {
        if ok
        {
            Console.println( "[PASS] " + title )
        }
        else
        {
            Console.println( "[FAIL] " + title )
        }
    }

    static fun()
    {
        Console.println( "===== EventTest start =====" )

        # ── 1. 基本注册与触发（runoob 主例）─────────────────
        EventEmitter eventEmitter = EventEmitter()
        eventEmitter.on( "some_event", function()
        {
            Console.println( "  some_event 事件触发" )
        } )
        bool fired = eventEmitter.emit( "some_event" )
        check( "on + emit 触发匿名监听器", fired )

        # ── 2. 同一事件多个监听器 + emit 带参数（runoob 双监听器例）──
        EventEmitter emitter = EventEmitter()
        emitter.on( "someEvent", function( object arg1, object arg2 )
        {
            Console.println( "  listener1 " + arg1.toString() + " " + arg2.toString() )
        } )
        emitter.on( "someEvent", function( object arg1, object arg2 )
        {
            Console.println( "  listener2 " + arg1.toString() + " " + arg2.toString() )
        } )
        emitter.emit( "someEvent", "arg1 参数", "arg2 参数" )
        check( "双监听器按序触发（listenerCount=2）", emitter.listenerCount( "someEvent" ) == 2 )

        # ── 3. 成员函数引用注册（实例引用携带 receiver）──────
        EventEmitter conn = EventEmitter()
        EventConnHandler handler = EventConnHandler()
        conn.on( "connection", handler.onConn )
        conn.emit( "connection", "runoob" )
        conn.emit( "connection", "nodejs" )
        check( "成员函数引用注册：触发 2 次且收到参数", handler.hitCount == 2 && handler.lastWho == "nodejs" )

        # ── 4. emit 多参数（int/string/浮点混合）────────────
        EventEmitter dataBus = EventEmitter()
        int dataSum = 0
        dataBus.on( "data", function( object v1, object v2, object v3 )
        {
            Console.println( "  data " + v1.toString() + "," + v2.toString() + "," + v3.toString() )
            dataSum = dataSum + ( v2 as int )
        } )
        dataBus.emit( "data", "Node.js", 42, 2.5 )
        check( "emit 3 个参数（跨类型实参）", dataSum == 42 )

        # ── 5. once 单次语义 ─────────────────────────────────
        EventEmitter onceE = EventEmitter()
        EventOnceHandler onceHandler = EventOnceHandler()
        onceE.once( "tick", onceHandler.onTick )
        onceE.once( "tick", function()
        {
            Console.println( "  [once anon] tick fired" )
        } )
        onceE.emit( "tick" )
        onceE.emit( "tick" )
        check( "once 触发一次后自动移除", onceHandler.hitCount == 1 && onceE.listenerCount( "tick" ) == 0 )
        check( "无监听器 emit 返回 false", onceE.emit( "tick" ) == false )

        # ── 6. off / removeListener（引用相等语义）──────────
        # 注：lambda 需经 var 接住再使用（显式 Function 类型局部接 lambda
        # 的定义语句当前解析为空），var 推断出的类型同样是 Function 基类。
        EventEmitter offE2 = EventEmitter()
        var shared = function()
        {
            Console.println( "  shared fired" )
        }
        offE2.on( "k", shared )
        offE2.on( "k", function()
        {
            Console.println( "  other fired" )
        } )
        bool removed = offE2.off( "k", shared )
        offE2.emit( "k" )
        check( "off 移除指定监听器（同引用）", removed && offE2.listenerCount( "k" ) == 1 )
        check( "off 未找到返回 false", offE2.off( "k", shared ) == false )

        # ── 7. removeAllListeners ────────────────────────────
        EventEmitter ra = EventEmitter()
        ra.on( "a", function()
        {
            Console.println( "  a fired" )
        } )
        ra.on( "b", function()
        {
            Console.println( "  b fired" )
        } )
        ra.removeAllListeners( "a" )
        check( "removeAllListeners(key) 只清该 key", ra.listenerCount( "a" ) == 0 && ra.listenerCount( "b" ) == 1 )
        ra.removeAllListeners()
        check( "removeAllListeners() 清空全部", ra.listenerCount( "b" ) == 0 )

        # ── 8. listeners / eventNames ────────────────────────
        EventEmitter meta = EventEmitter()
        var keep = function()
        {
            Console.println( "  keep fired" )
        }
        meta.on( "x", keep )
        meta.once( "y", function()
        {
            Console.println( "  y fired" )
        } )
        List<Function> ls = meta.listeners( "x" )
        List<string> names = meta.eventNames()
        check( "listeners 返回监听器副本", ls != null && ls.length == 1 && ls[0] == keep )
        check( "eventNames 含 x/y", names != null && names.length == 2 && names.contains( "x" ) && names.contains( "y" ) )

        # ── 9. 全局门面 Event ────────────────────────────────
        int globalHit = 0
        Event.on( "connection", function( object who )
        {
            Console.println( "  [全局] connection from " + who.toString() )
            globalHit = globalHit + 1
        } )
        bool globalFired = Event.emit( "connection", "全局" )
        Event.emit( "connection", "再次" )
        check( "Event.on / Event.emit 全局注册触发", globalFired && globalHit == 2 )

        EventEmitter g1 = Event.globalEmitter()
        EventEmitter g2 = Event.globalEmitter()
        check( "globalEmitter 单例身份", g1 == g2 && g1.listenerCount( "connection" ) == 1 )
        check( "全局与实例互不干扰", eventEmitter.listenerCount( "connection" ) == 0 )

        # ── 10. 参数个数对齐（监听器声明少于/多于 emit 实参）──
        EventEmitter arity = EventEmitter()
        string gotA = ""
        string gotB = ""
        arity.on( "less", function( object a )
        {
            gotA = a.toString()
        } )
        arity.emit( "less", "first", "extra" )
        check( "监听器参数少于实参（对齐丢弃多余）", gotA == "first" )
        arity.on( "more", function( object a, object b )
        {
            gotA = a.toString()
            if b == null
            {
                gotB = "null"
            }
            else
            {
                gotB = b.toString()
            }
        } )
        arity.emit( "more", "only" )
        check( "监听器参数多于实参（缺参补 null）", gotA == "only" && gotB == "null" )

        # ── 11. emit 期间移除自身（空位跳过不崩）────────────
        EventEmitter selfRm = EventEmitter()
        EventRefHolder holder = EventRefHolder()
        var selfFn = function()
        {
            Console.println( "  selfRm fired once" )
            Function f = holder.fn
            selfRm.off( "k", f )
        }
        holder.fn = selfFn
        selfRm.on( "k", selfFn )
        selfRm.on( "k", function()
        {
            Console.println( "  selfRm other fired" )
        } )
        selfRm.emit( "k" )
        check( "emit 期间 off 自身（快照容错）", selfRm.listenerCount( "k" ) == 1 )

        Console.println( "===== EventTest end =====" )
    }
}
