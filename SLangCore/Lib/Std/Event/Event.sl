import Std;
import Core;

#!
 * Std/Event/Event.sl
 * 全局事件门面：不创建实例，直接以类名注册/触发全局事件
 * （全局共享一个 EventEmitter 单例）。
 *
 *   Event.on( "connection", handler )            # 全局注册
 *   Event.emit( "connection", "参数1", 2 )       # 全局触发
 *   EventEmitter g = Event.globalEmitter()       # 取全局发射器实例
 *
 * 与实例用法（EventEmitter）互不干扰：Event.* 只作用于全局单例。
 * 注意：SLang 不允许同一类内同名 static 与实例方法并存（会被静默
 * 合并），因此全局 API 集中在本门面类、实例 API 集中在 EventEmitter。
!#

public class Event extends Object
{
    #! 全局共享发射器（首次访问时惰性创建）。 !#
    static EventEmitter _shared = null

    #! 取全局发射器：同进程内恒为同一实例，可直接在其上注册/触发。 !#
    static EventEmitter globalEmitter()
    {
        if Event._shared == null
        {
            Event._shared = EventEmitter()
        }
        ret Event._shared
    }

    #! 全局注册持久监听器（等价 globalEmitter().on）。 !#
    static void on( string key, Function listener )
    {
        EventEmitter g = Event.globalEmitter()
        g.on( key, listener )
    }

    #! 全局注册单次监听器（等价 globalEmitter().once）。 !#
    static void once( string key, Function listener )
    {
        EventEmitter g = Event.globalEmitter()
        g.once( key, listener )
    }

    #! 全局移除一个监听器（等价 globalEmitter().removeListener）。 !#
    static bool removeListener( string key, Function listener )
    {
        EventEmitter g = Event.globalEmitter()
        ret g.removeListener( key, listener )
    }

    #! removeListener 的短名别名。 !#
    static bool off( string key, Function listener )
    {
        EventEmitter g = Event.globalEmitter()
        ret g.removeListener( key, listener )
    }

    #!
     * 全局移除指定 key 的全部监听器；不带 key（keys 为空）时清空全局。
     * keys 为 params 变长形参（string 不可为 null，可省略语义用变长收集表达）。
     * 转发须逐元素调用：params 调用点会把传入的数组整体包成单个实参，
     * 直接 g.removeAllListeners(keys) 会把 keys 嵌套成 string[1]。
    !#
    static void removeAllListeners( params string[] keys )
    {
        EventEmitter g = Event.globalEmitter()
        if keys == null || keys.length == 0
        {
            g.removeAllListeners()
            ret
        }
        for i = 0, i < keys.length, i++
        {
            g.removeAllListeners( keys[i] )
        }
    }

    #! 全局触发事件（等价 globalEmitter().emit），返回是否有监听器被调用。 !#
    static bool emit( string key, params object[] args )
    {
        # 转发必须走 emitArgs：SLang 的 params 调用点会把传入的数组整体
        # 包成单个实参（emit(key, args) 会给监听器传 1 个数组参数）。
        EventEmitter g = Event.globalEmitter()
        ret g.emitArgs( key, args )
    }

    #! 全局指定 key 的监听器总数。 !#
    static int listenerCount( string key )
    {
        EventEmitter g = Event.globalEmitter()
        ret g.listenerCount( key )
    }
}
