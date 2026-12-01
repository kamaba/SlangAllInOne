import Std;
import Core;

# Event 系统语言特性探针：
#   P1: 同名 static + instance 方法共存（Event.on 全局注册 vs 实例 on 注册）
#   P2: Function 字段存储匿名函数/成员函数引用，延后调用
#   P3: params object[] 变长收集
#   P4: 直接以固定 arity 调用存储的 Function

namespace EventProbeNS
{
    class Emitter
    {
        Map<string, List<Function>> _map = Map<string, List<Function>>()

        static Emitter _global = null

        # 实例方法 on
        public void on( string key, Function listener )
        {
            Console.println( "  [on] enter key=" + key )
            List<Function> list = this._map[key]
            Console.println( "  [on] fetched list" )
            if list == null
            {
                Console.println( "  [on] list null, creating" )
                list = List<Function>()
                this._map[key] = list
                Console.println( "  [on] stored new list" )
            }
            list.add( listener )
            Console.println( "  [on] added" )
        }

        public int listenerCount( string key )
        {
            List<Function> list = this._map[key]
            if list == null
            {
                ret 0
            }
            ret list.length
        }

        # 以 0/1/2 arity 直调存储的监听器
        public bool emit0( string key )
        {
            List<Function> list = this._map[key]
            if list == null
            {
                ret false
            }
            for i = 0, i < list.length, i++
            {
                Function fn = list[i]
                fn()
            }
            ret true
        }

        public bool emit1( string key, object arg )
        {
            List<Function> list = this._map[key]
            if list == null
            {
                ret false
            }
            for i = 0, i < list.length, i++
            {
                Function fn = list[i]
                fn( arg )
            }
            ret true
        }

        public bool emit2( string key, object arg1, object arg2 )
        {
            List<Function> list = this._map[key]
            if list == null
            {
                ret false
            }
            for i = 0, i < list.length, i++
            {
                Function fn = list[i]
                fn( arg1, arg2 )
            }
            ret true
        }

        # 变长收集
        public bool emitV( string key, params object[] args )
        {
            Console.println( "emitV key=" + key + " argc=" + args.length.toString() )
            ret true
        }

        static Emitter globalEmitter()
        {
            if Emitter._global == null
            {
                Emitter._global = Emitter()
            }
            ret Emitter._global
        }
    }

    class Handler
    {
        int m_base = 100

        int instanceAdd( int a, int b )
        {
            ret this.m_base + a + b
        }

        void onConn( string who )
        {
            Console.println( "  [member fn] connection from " + who + ", base=" + this.m_base.toString() )
        }
    }

    class EventProbe
    {
        static check( string title, bool ok )
        {
            Console.println( "[" + (ok ? "PASS" : "FAIL") + "] " + title )
        }

        static fun()
        {
            Console.println( "===== EventProbe start =====" )

            # bisect 1: List<Function> + 闭包回捞直调
            List<Function> fns = List<Function>()
            fns.add( function()
            {
                Console.println( "  [bisect1] closure fired" )
            } )
            Function fn1 = fns[0]
            fn1()
            Console.println( "bisect1 done" )

            # bisect 2: Map<string, List<Function>> 嵌套泛型
            Map<string, List<Function>> m = Map<string, List<Function>>()
            List<Function> fl = List<Function>()
            fl.add( function()
            {
                Console.println( "  [bisect2] map closure fired" )
            } )
            m["k"] = fl
            Console.println( "bisect2 stored" )
            List<Function> fl2 = m["k"]
            Console.println( "bisect2 fetched " + (fl2 == null ? "null" : "ok") )
            Function fn2 = fl2[0]
            fn2()
            Console.println( "bisect2 done" )

            var e = Emitter()
            Console.println( "bisect3 emitter built" )
            e.on( "connection", function()
            {
                Console.println( "  [anon fn] connection fired" )
            } )
            Console.println( "bisect3 registered" )
            bool fired0 = e.emit0( "connection" )
            check( "anon fn emit0", fired0 )

            # P2: 带参数匿名函数
            e.on( "data", function( object a, object b )
            {
                Console.println( "  [anon fn] data a=" + a.toString() + " b=" + b.toString() )
            } )
            e.emit2( "data", "Node.js", "EventEmitter" )

            # P2: 成员函数引用
            var h = Handler()
            e.on( "conn2", h.onConn )
            e.emit1( "conn2", "runoob" )


            # P3: params 变长收集
            e.emitV( "many", "a", 1, 2.5 )
            e.emitV( "none" )

            # P5: 数组直传 params 形参（展开 or 包装？）
            object[] spread = Array<object>( 3 )
            spread[0] = "x"
            spread[1] = "y"
            spread[2] = "z"
            e.emitV( "spread", spread )

            # 实例与全局互不干扰
            int eCount = e.listenerCount( "connection" )
            check( "instance emitter isolated", eCount == 1 )

            Console.println( "===== EventProbe end =====" )
        }
    }
}
