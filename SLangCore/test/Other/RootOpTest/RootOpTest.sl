import Std;

# ============================================================================
#  RootOpTest.sl —— 开方运算符（//）功能测试
#  a // b = a 的 b 次方根；与 ** 同优先级（Level2_Hight_PowOp）、左结合。
#  整数域精确整数根（floor）；浮点域 pow(fa, 1.0/fb)。
#  VM：OpCode_ROOT=128，二元派发 sign=11；Front：ETokenType.Root / EIROpCode.Root。
# ============================================================================

RNum
{
    int v = 0

    _init_( int x )
    {
        this.v = x
    }

    # 类类型开方：左操作数类上的 _root_ 内置 operator 方法（镜像 _pow_ 通道）
    override int _root_( int n )
    {
        ret this.v // n
    }
}

RootOpTest
{
    static run()
    {
        Console.println( "===== // root operator test =====" )

        # ── 整数域：精确整数根 ──
        Console.println( "16 // 2 = " + ( 16 // 2 ) )
        Console.println( "8 // 3 = " + ( 8 // 3 ) )
        Console.println( "1000000 // 3 = " + ( 1000000 // 3 ) )
        Console.println( "7 // 2 = " + ( 7 // 2 ) )
        Console.println( "5 // 1 = " + ( 5 // 1 ) )
        Console.println( "1 // 9 = " + ( 1 // 9 ) )
        Console.println( "0 // 5 = " + ( 0 // 5 ) )
        Console.println( "5 // 0 = " + ( 5 // 0 ) )
        Console.println( "10 // 999999999999 = " + ( 10 // 999999999999 ) )

        # 负底：奇次根保留符号，偶次根得 0
        Console.println( "-8 // 3 = " + ( -8 // 3 ) )
        Console.println( "-1000000 // 3 = " + ( -1000000 // 3 ) )
        Console.println( "-16 // 2 = " + ( -16 // 2 ) )

        # ── 优先级与结合性（与 ** 同级、左结合）──
        Console.println( "100 // 2 // 2 = " + ( 100 // 2 // 2 ) )
        Console.println( "9 // 2 + 1 = " + ( 9 // 2 + 1 ) )
        Console.println( "2 ** 10 // 10 = " + ( 2 ** 10 // 10 ) )

        # ── Int64 域 ──
        Console.println( "max64 // 2 = " + ( 9223372036854775807L // 2 ) )
        Console.println( "2^62 // 62 = " + ( 4611686018427387904L // 62 ) )

        # ── 浮点域 ──
        Console.println( "4.0 // 2 == 2.0 : " + ( 4.0 // 2 == 2.0 ) )
        Console.println( "9 // 2.0 == 3.0 : " + ( 9 // 2.0 == 3.0 ) )
        Console.println( "2.0 // 2 in (1.414, 1.415) : " + ( ( 2.0 // 2 ) > 1.414 && ( 2.0 // 2 ) < 1.415 ) )
        Console.println( "27.0 // 3 in (2.9999, 3.0001) : " + ( ( 27.0 // 3 ) > 2.9999 && ( 27.0 // 3 ) < 3.0001 ) )

        # ── 循环回归：立方根回环 1..1000（Int32 域）──
        bool ok1 = true
        int i = 1
        while ( i <= 1000 )
        {
            int c = i * i * i
            if ( c // 3 != i )
            {
                ok1 = false
            }
            i = i + 1
        }
        Console.println( "cube roundtrip 1..1000 : " + ok1 )

        # ── 循环回归：平方根回环（Int64 域，步进 97）──
        bool ok2 = true
        long k = 97
        while ( k <= 40000 )
        {
            long sq = k * k
            if ( sq // 2 != k )
            {
                ok2 = false
            }
            k = k + 97
        }
        Console.println( "sqrt roundtrip step97 : " + ok2 )

        # ── 类类型魔法方法 _root_ ──
        RNum r = RNum( 64 )
        Console.println( "RNum(64) // 2 = " + ( r // 2 ) )

        Console.println( "===== // root operator test done =====" )
    }
}
