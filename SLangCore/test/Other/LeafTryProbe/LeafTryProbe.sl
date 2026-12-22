import Std;
import Core;

enum LeafTryError extends Error
{
    Boom = { code = 901, message = "leaf-try" }
}

LeafTryProbe
{
    static Int32 acc = 0
    static Int32 caughtCount = 0

    static Int32 leafThrowMix( Int32 a )
    {
        Int32 b = boomHelper( a )
        Int32 c = a * 3
        ret b + c
    }

    static Int32 boomHelper( Int32 x ) throws
    {
        throw LeafTryError.Boom
        ret 0
    }

    static void fun()
    {
        Console.println( "===== LeafTryProbe start =====" )
        Int32 i = 0
        Int32 n = 3
        while ( i < n )
        {
            label t1
            {
                acc = acc + leafThrowMix( 5 )
            }
            catch
            {
                caughtCount = caughtCount + 1
            }
            i = i + 1
        }
        Console.println( "LeafTryProbe caught=" + caughtCount.toString()
            + " acc=" + acc.toString() )
    }
}
