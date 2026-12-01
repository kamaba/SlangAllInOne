import Std;
import Core;

MapProbe
{
    static fun()
    {
        Console.println( "===== MapProbe start =====" )

        # w1: List<int> 暖身（套件中 ListTest 先于 MapTest 执行）
        List<int> warm = List<int>()
        warm.add( 7 )
        int wv = warm[0]
        Console.println( "w1 warm list get=" + wv.toString() )

        Core.Map<int,string> map = new()
        map.add( 1, "one" )
        Console.println( "length = " + map.length )
        Console.println( "map[1] = " + map._getItem_( 1 ) )

        Map<string,int> smap = new()
        smap["a"] = 41
        Console.println( "smap keys=" + smap.keys.length.toString() )
        Console.println( "smap[a] = " + smap._getItem_( "a" ).toString() )

        string s = "abc"
        Console.println( "str hashCode=" + s.hashCode.toString() )

        Console.println( "===== MapProbe end =====" )
    }
}
