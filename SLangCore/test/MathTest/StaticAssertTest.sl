import Std;

# ── static_assert 编译期常量断言（P5 验证 L2）────────────────────────────
# 类体内声明，MetaCore 期求值：条件折叠为 Bool 常量且为 true 才能通过编译。
# 覆盖：static const 成员引用 / 纯字面量 / 常量运算 / 带消息与无消息。
class StaticAssertHost
{
    static const Int32 MAX_PLAYERS = 8
    static const Int32 MIN_PLAYERS = 1

    static_assert((MAX_PLAYERS >= MIN_PLAYERS) && (MAX_PLAYERS <= 64), "玩家数区间")
    static_assert(1 < 2)
    static_assert(MAX_PLAYERS * 2 == 16)
    static_assert(MAX_PLAYERS != MIN_PLAYERS)

    static Int32 total()
    {
        ret MAX_PLAYERS
    }
}

class StaticAssertTest
{
    static Int32 pass = 0
    static Int32 fail = 0

    static void th( string pName, bool pOk )
    {
        if pOk
        {
            StaticAssertTest.pass = StaticAssertTest.pass + 1
        }
        else
        {
            StaticAssertTest.fail = StaticAssertTest.fail + 1
            Console.println( "FAIL " + pName )
        }
    }

    static void fun()
    {
        # 编译期断言全部通过才能走到这里；运行期验证常量语义不受影响
        StaticAssertTest.th( "static_assert compile passed", true )
        StaticAssertTest.th( "const value usable at runtime", StaticAssertHost.total() == 8 )

        Console.println( "StaticAssert pass=" + StaticAssertTest.pass.toString() + " fail=" + StaticAssertTest.fail.toString() )
    }
}
