import Std;
import Core;

ThrowProbe
{
    static main() throws
    {
        Console.println( "----- ThrowProbe start -----" )
        label lab1
        {
            throw Net.HttpError.UriFormat
        }
        catch e
        {
            Console.println( "caught type: " + e.type.toString() )
            Console.println( "caught toString: " + e.toString() )
            Error te = e as Error
            Console.println( "e as Error == null: " + ( te == null ).toString() )
            if te != null
            {
                Console.println( "te.code = " + te.code.toString() )
                Console.println( "te.message = " + te.message )
            }
        }

        # 对照：Core.Error 的既有枚举成员
        label lab2
        {
            throw Core.MemoryError.OOM
        }
        catch e2
        {
            Error te2 = e2 as Error
            Console.println( "core enum as Error null: " + ( te2 == null ).toString() )
            if te2 != null
            {
                Console.println( "core enum te2.code = " + te2.code.toString() )
            }
        }
        Console.println( "----- ThrowProbe end -----" )
    }
}
