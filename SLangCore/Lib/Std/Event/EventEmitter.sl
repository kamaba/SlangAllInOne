import Std;
import Core;

#!
 * Std/Event/EventEmitter.sl
 * 事件发射器（Node.js events.EventEmitter 风格的发布/订阅容器）。
 *
 * 用法对齐 Node.js：
 *   var eventEmitter = EventEmitter()
 *   eventEmitter.on( "connection", function(){ ... } )   # 匿名函数
 *   eventEmitter.on( "connection", obj.memberFn )         # 成员函数引用
 *   eventEmitter.emit( "connection", "参数1", 2 )          # emit 可带任意个参数
 *
 * 监听器类型为 Function：匿名闭包、静态/实例方法引用均可（实例引用
 * 自动携带 receiver，按其运行时类虚分派）。
 *
 * 与 Node.js 的差异（语义边界）：
 *   - removeListener/off 返回 bool（是否找到并移除），Node 返回发射器自身；
 *   - removeAllListeners 不带 key（变长形参为空）时清空全部，可一次传多个 key；
 *   - 无 maxListeners 上限（不设 setMaxListeners）；
 *   - 监听器实参按「声明参数个数」对齐（Node.js 语义）：实参多出的丢弃
 *     （取前 N 个），不足的尾部参数补 null，建议监听器参数个数与 emit
 *     实参个数一致；
 *   - emit 期间新增的监听器本轮不触发（快照语义）；once 监听器在整轮
 *     触发后统一移除——emit 过程中新增的同 key once 监听器会被一并移除。
!#

public class EventEmitter extends Object
{
    #! key -> 持久监听器列表 !#
    Map<string, List<Function>> _listeners = Map<string, List<Function>>()

    #! key -> 一次性监听器列表（emit 后整表清空） !#
    Map<string, List<Function>> _onces = Map<string, List<Function>>()

    public void _init_()
    {
        this._listeners = Map<string, List<Function>>()
        this._onces = Map<string, List<Function>>()
    }

    #! 注册持久监听器：同名 key 可重复注册多个，按注册顺序依次触发。 !#
    public void on( string key, Function listener )
    {
        if listener == null
        {
            ret
        }
        List<Function> list = this._listeners[key]
        if list == null
        {
            list = List<Function>()
            this._listeners[key] = list
        }
        list.add( listener )
    }

    #! 注册单次监听器：触发一次后自动移除（Node.js once 语义）。 !#
    public void once( string key, Function listener )
    {
        if listener == null
        {
            ret
        }
        List<Function> onceList = this._onces[key]
        if onceList == null
        {
            onceList = List<Function>()
            this._onces[key] = onceList
        }
        onceList.add( listener )
    }

    #!
     * 移除一个监听器：在 key 的持久/一次性两张表中查找与 listener
     * 相同的注册并移除一个（引用相等，须与注册时传入同一函数值）。
     * 找到并移除返回 true，未找到返回 false。
    !#
    public bool removeListener( string key, Function listener )
    {
        if listener == null
        {
            ret false
        }
        List<Function> list = this._listeners[key]
        if list != null
        {
            int idx = list.indexOf( listener )
            if idx >= 0
            {
                list.removeAt( idx )
                ret true
            }
        }
        List<Function> onceList = this._onces[key]
        if onceList != null
        {
            int onceIdx = onceList.indexOf( listener )
            if onceIdx >= 0
            {
                onceList.removeAt( onceIdx )
                ret true
            }
        }
        ret false
    }

    #! removeListener 的 Node.js 短名别名。 !#
    public bool off( string key, Function listener )
    {
        ret this.removeListener( key, listener )
    }

    #!
     * 移除指定 key 的全部监听器（持久 + 一次性）；
     * 不带 key（keys 为空）时清空整个发射器。
     * keys 为 params 变长形参：SLang string 不可为 null（默认参数
     * null 跨模块会退化为 ""），可省略 key 的语义用变长收集表达
     * （同 Core.Path.combine(params string[]) 先例）。
    !#
    public void removeAllListeners( params string[] keys )
    {
        if keys == null || keys.length == 0
        {
            this._listeners.clear()
            this._onces.clear()
            ret
        }
        for i = 0, i < keys.length, i++
        {
            this._listeners.remove( keys[i] )
            this._onces.remove( keys[i] )
        }
    }

    #!
     * 触发事件：按注册顺序调用 key 的全部监听器，实参逐个传给监听器。
     * 返回是否至少有一个监听器被调用（无监听器返回 false）。
     * 监听器执行顺序：先持久监听器，后一次性监听器；一次性监听器
     * 在本轮全部触发后统一移除。
    !#
    public bool emit( string key, params object[] args )
    {
        ret this.emitArgs( key, args )
    }

    #!
     * emit 的数组实参形态：args 直接作为监听器实参序列（不再包一层）。
     * 供程序化触发（实参数组已构造好的场景）与 Event 门面转发使用；
     * 注意调用 emit(key, args) 会把 args 整体当成一个参数（SLang 的
     * params 调用点总是把尾参收进新数组），转发必须走本方法。
    !#
    public bool emitArgs( string key, object[] args )
    {
        List<Function> list = this._listeners[key]
        List<Function> onceList = this._onces[key]

        int total = 0
        if list != null
        {
            total = total + list.length
        }
        if onceList != null
        {
            total = total + onceList.length
        }
        if total == 0
        {
            ret false
        }

        # 快照语义：按注册时刻的个数取前 n 个；emit 过程中的移除以
        # 空位跳过（bounds/null 双守卫），新增的下一轮才可见。
        if list != null
        {
            int n = list.length
            for i = 0, i < n, i++
            {
                Function fn = null
                if i < list.length
                {
                    fn = list[i]
                }
                if fn != null
                {
                    SystemClosureInvoke( fn, args )
                }
            }
        }
        if onceList != null && onceList.length > 0
        {
            int m = onceList.length
            for i = 0, i < m, i++
            {
                Function fn = null
                if i < onceList.length
                {
                    fn = onceList[i]
                }
                if fn != null
                {
                    SystemClosureInvoke( fn, args )
                }
            }
            onceList.clear()
        }
        ret true
    }

    #! 指定 key 的监听器总数（持久 + 一次性）。 !#
    public int listenerCount( string key )
    {
        int total = 0
        List<Function> list = this._listeners[key]
        if list != null
        {
            total = total + list.length
        }
        List<Function> onceList = this._onces[key]
        if onceList != null
        {
            total = total + onceList.length
        }
        ret total
    }

    #! 指定 key 的监听器列表副本（持久在前、一次性在后）。 !#
    public List<Function> listeners( string key )
    {
        List<Function> all = List<Function>()
        List<Function> list = this._listeners[key]
        if list != null
        {
            for i = 0, i < list.length, i++
            {
                all.add( list[i] )
            }
        }
        List<Function> onceList = this._onces[key]
        if onceList != null
        {
            for i = 0, i < onceList.length, i++
            {
                all.add( onceList[i] )
            }
        }
        ret all
    }

    #! 有监听器的事件名列表（持久与一次性去重合并）。 !#
    public List<string> eventNames()
    {
        List<string> names = List<string>()
        List<string> ks = this._listeners.keys
        for i = 0, i < ks.length, i++
        {
            string k = ks[i]
            List<Function> list = this._listeners[k]
            if list != null && list.length > 0
            {
                names.add( k )
            }
        }
        List<string> ks2 = this._onces.keys
        for i = 0, i < ks2.length, i++
        {
            string k = ks2[i]
            if names.contains( k )
            {
                continue
            }
            List<Function> onceList = this._onces[k]
            if onceList != null && onceList.length > 0
            {
                names.add( k )
            }
        }
        ret names
    }

    override string toString()
    {
        int total = 0
        List<string> ks = this._listeners.keys
        for i = 0, i < ks.length, i++
        {
            string k = ks[i]
            List<Function> list = this._listeners[k]
            if list != null
            {
                total = total + list.length
            }
        }
        List<string> ks2 = this._onces.keys
        for i = 0, i < ks2.length, i++
        {
            string k = ks2[i]
            List<Function> onceList = this._onces[k]
            if onceList != null
            {
                total = total + onceList.length
            }
        }
        ret "EventEmitter(listeners=" + total.toString() + ")"
    }
}
