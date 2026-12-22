import Std;
import Core;

# DbgShapeProbe - r10 minimal verdict probe (2026-12-21)
# Bisect the --debug-leg empty-toString family: which call shape
# produces an empty render while others in the same run stay fine.

DbgShapeProbe
{
    static Int32 s_zero()
    {
        ret 0
    }

    static Int32 s_viaSys()
    {
        ret SystemMemoryGetGcCycleCount()
    }

    static Int32 s_viaSysLocal()
    {
        Int32 t = SystemMemoryGetGcCycleCount()
        ret t + 1
    }

    static Int32 s_argEcho( Int32 v )
    {
        ret v + 2
    }

    static string s_takeStr( string k )
    {
        ret k + "!"
    }

    static Int32 i_field = 0

    static Int32 s_retField()
    {
        ret i_field
    }

    static void show( string tag, Int32 v )
    {
        Console.println( tag + "=" + v.toString() )
    }

    static void fun()
    {
        Console.println( "===== DbgShapeProbe start =====" )

        show( "a1 local-ret", s_zero() )
        show( "a2 sys-ret", s_viaSys() )
        show( "a3 wrap gcCyc", Memory.gcCycleCount() )
        show( "a4 wrap objCount", Memory.objectCount() )
        show( "a5 wrap gcFreed", Memory.gcFreedCount() )

        Int32 v = Memory.gcCycleCount()
        show( "a6 stored", v )

        Console.println( "a7 direct=" + Memory.gcCycleCount() )
        Console.println( "a8 arith=" + ( Memory.gcCycleCount() + 7 ).toString() )

        show( "a9 arg-echo", s_argEcho( 40 ) )
        Console.println( "a10 strarg=" + s_takeStr( "xy" ) )

        i_field = 33
        show( "a11 ret-field", s_retField() )

        Int32 w = 5
        show( "a12 loop-field", s_argEcho( w ) )

        Console.println( "===== DbgShapeProbe end =====" )
    }
}
