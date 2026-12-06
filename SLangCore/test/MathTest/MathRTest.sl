import Std;
import Math;

# MathRTest —— Math 库 R base 风格四类扩展的冒烟断言
# 覆盖 MathRBasic / MathStats / MathDist / MathVec 的主要入口。
class MathRTest
{
    static Int32 pass = 0
    static Int32 fail = 0

    static check( string name, bool cond )
    {
        if cond
        {
            Console.println( "  [PASS] " + name )
            MathRTest.pass = MathRTest.pass + 1
        }
        else
        {
            Console.println( "  [FAIL] " + name )
            MathRTest.fail = MathRTest.fail + 1
        }
    }

    static bool near( Float64 a, Float64 b )
    {
        Float64 d = a - b
        if d < 0.0d
        {
            d = 0.0d - d
        }
        ret d < 0.0001d
    }

    # Float32 版近似判定（跨模块默认参方法 approximately 在消费方解析不到，
    # 测试侧自足实现）
    static bool nearF( Float32 a, Float32 b )
    {
        Float32 d = a - b
        if d < 0.0f
        {
            d = 0.0f - d
        }
        ret d < 0.001f
    }

    static List<Float64> oneToFour()
    {
        List<Float64> v = List<Float64>()
        v.add( 1.0d )
        v.add( 2.0d )
        v.add( 3.0d )
        v.add( 4.0d )
        ret v
    }

    static testBasic()
    {
        Console.println( "===== MathRTest.testBasic =====" )
        List<Float64> v = MathRTest.oneToFour()
        MathRTest.check( "basic.sum", MathRBasic.sum( v ) == 10.0d )
        MathRTest.check( "basic.prod", MathRBasic.prod( v ) == 24.0d )
        MathRTest.check( "basic.minOf", MathRBasic.minOf( v ) == 1.0d )
        MathRTest.check( "basic.maxOf", MathRBasic.maxOf( v ) == 4.0d )
        MathRTest.check( "basic.rangeOf", MathRBasic.rangeOf( v ) == 3.0d )
        List<Float64> cs = MathRBasic.cumsum( v )
        MathRTest.check( "basic.cumsum", cs.length == 4 && cs._getItem_( 3 ) == 10.0d )
        List<Float64> df = MathRBasic.diff( v )
        MathRTest.check( "basic.diff", df.length == 3 && df._getItem_( 2 ) == 1.0d )
        MathRTest.check( "basic.factorial", MathRBasic.factorial( 5 ) == 120.0d )
        MathRTest.check( "basic.choose", MathRBasic.choose( 5, 2 ) == 10.0d )
        MathRTest.check( "basic.roundDigits", MathRBasic.roundDigits( 1.23456d, 2 ) == 1.23d )
        MathRTest.check( "basic.ceiling", MathRBasic.ceiling( 1.2d ) == 2.0d )
        MathRTest.check( "basic.floor", MathRBasic.floor( 1.8d ) == 1.0d )
    }

    static testStats()
    {
        Console.println( "===== MathRTest.testStats =====" )
        List<Float64> v = MathRTest.oneToFour()
        MathRTest.check( "stats.mean", MathStats.mean( v ) == 2.5d )
        MathRTest.check( "stats.median", MathStats.median( v ) == 2.5d )
        MathRTest.check( "stats.variance", MathRTest.near( MathStats.variance( v ), 1.6666667d ) )
        MathRTest.check( "stats.sd", MathRTest.near( MathStats.sd( v ), 1.2909944d ) )
        MathRTest.check( "stats.quantile", MathStats.quantile( v, 0.25d ) == 1.75d )
        MathRTest.check( "stats.covariance", MathStats.covariance( v, v ) > 1.6d )
        MathRTest.check( "stats.correlation", MathRTest.near( MathStats.correlation( v, v ), 1.0d ) )
        List<Float64> z = MathStats.scale( v )
        MathRTest.check( "stats.scale", z.length == 4 && MathRTest.near( MathStats.mean( z ), 0.0d ) )
        string s = MathStats.summary( v )
        MathRTest.check( "stats.summary", s.length > 10 )

        List<Float64> x = List<Float64>()
        List<Float64> y = List<Float64>()
        x.add( 1.0d )
        x.add( 2.0d )
        x.add( 3.0d )
        y.add( 3.0d )
        y.add( 5.0d )
        y.add( 7.0d )
        MathRTest.check( "stats.lm.slope", MathRTest.near( MathStats.lmSlope( x, y ), 2.0d ) )
        MathRTest.check( "stats.lm.intercept", MathRTest.near( MathStats.lmIntercept( x, y ), 1.0d ) )
        MathRTest.check( "stats.tTest", MathStats.tTest( v, 0.0d ) > 3.0d )

        List<Float64> obs = List<Float64>()
        List<Float64> exp = List<Float64>()
        obs.add( 12.0d )
        obs.add( 8.0d )
        exp.add( 10.0d )
        exp.add( 10.0d )
        MathRTest.check( "stats.chisqTest", MathRTest.near( MathStats.chisqTest( obs, exp ), 0.8d ) )

        List<Float64> g1 = List<Float64>()
        List<Float64> g2 = List<Float64>()
        g1.add( 1.0d )
        g1.add( 2.0d )
        g1.add( 3.0d )
        g2.add( 4.0d )
        g2.add( 5.0d )
        g2.add( 6.0d )
        MathRTest.check( "stats.aov", MathStats.aov( g1, g2 ) > 1.0d )
    }

    static testDist()
    {
        Console.println( "===== MathRTest.testDist =====" )
        MathDist.setSeed( 42 )
        Float64 u = MathDist.uniform01()
        MathRTest.check( "dist.uniform01", u >= 0.0d && u < 1.0d )
        MathDist.setSeed( 42 )
        Float64 u2 = MathDist.uniform01()
        MathRTest.check( "dist.setSeed", u == u2 )
        Float64 ru = MathDist.runif( 5.0d, 10.0d )
        MathRTest.check( "dist.runif", ru >= 5.0d && ru <= 10.0d )
        MathRTest.check( "dist.dnorm", MathRTest.near( MathDist.dnorm( 0.0d, 0.0d, 1.0d ), 0.3989423d ) )
        MathRTest.check( "dist.pnorm", MathRTest.near( MathDist.pnorm( 0.0d, 0.0d, 1.0d ), 0.5d ) )
        Float64 q975 = MathDist.qnorm( 0.975d, 0.0d, 1.0d )
        MathRTest.check( "dist.qnorm", MathRTest.near( q975, 1.959964d ) )
        MathDist.setSeed( 7 )
        Float64 n1 = MathDist.rnorm( 0.0d, 1.0d )
        MathDist.setSeed( 7 )
        Float64 n2 = MathDist.rnorm( 0.0d, 1.0d )
        MathRTest.check( "dist.rnorm", n1 == n2 )
        Float64 rb = MathDist.rbinom( 10, 5, 0.5d )
        MathRTest.check( "dist.rbinom", rb >= 0.0d && rb <= 50.0d )
        Float64 rp = MathDist.rpois( 3.0d )
        MathRTest.check( "dist.rpois", rp >= 0.0d )
        Float64 re = MathDist.rexp( 2.0d )
        MathRTest.check( "dist.rexp", re >= 0.0d )
        List<Float64> pool = MathRTest.oneToFour()
        List<Float64> picked = MathDist.sample( pool, 2 )
        MathRTest.check( "dist.sample", picked.length == 2 )
    }

    static testVec()
    {
        Console.println( "===== MathRTest.testVec =====" )
        List<Float64> seqv = MathVec.seq( 1.0d, 5.0d, 1.0d )
        MathRTest.check( "vec.seq", seqv.length == 5 && seqv._getItem_( 4 ) == 5.0d )
        List<Float64> repv = MathVec.rep( 2.0d, 3 )
        MathRTest.check( "vec.rep", repv.length == 3 && repv._getItem_( 2 ) == 2.0d )
        List<Float64> raw = List<Float64>()
        raw.add( 3.0d )
        raw.add( 1.0d )
        raw.add( 2.0d )
        raw.add( 1.0d )
        List<Float64> sorted = MathVec.sort( raw )
        MathRTest.check( "vec.sort", sorted._getItem_( 0 ) == 1.0d && sorted._getItem_( 3 ) == 3.0d )
        List<Int32> ord = MathVec.order( raw )
        MathRTest.check( "vec.order", ord._getItem_( 0 ) == 1 )
        List<Float64> reversed = MathVec.rev( sorted )
        MathRTest.check( "vec.rev", reversed._getItem_( 0 ) == 3.0d )
        List<Float64> uniq = MathVec.unique( raw )
        MathRTest.check( "vec.unique", uniq.length == 3 )
        List<Int32> weq = MathVec.whichEqual( raw, 1.0d )
        MathRTest.check( "vec.whichEqual", weq.length == 2 )
        List<Int32> wgt = MathVec.whichGreater( raw, 2.0d )
        MathRTest.check( "vec.whichGreater", wgt.length == 1 )
        MathRTest.check( "vec.matchIndex", MathVec.matchIndex( 2.0d, raw ) == 2 )
        List<Float64> app = MathVec.append( raw, 9.0d )
        MathRTest.check( "vec.append", app.length == 5 && app._getItem_( 4 ) == 9.0d )
        List<Float64> br = List<Float64>()
        br.add( 0.0d )
        br.add( 2.0d )
        br.add( 5.0d )
        MathRTest.check( "vec.cutIndex", MathVec.cutIndex( 3.0d, br ) == 1 )
        List<Int32> mask = List<Int32>()
        mask.add( 1 )
        mask.add( 0 )
        mask.add( 1 )
        mask.add( 0 )
        List<Float64> condResult = MathVec.ifelse( mask, 10.0d, 0.0d )
        MathRTest.check( "vec.ifelse", condResult.length == 4 && condResult._getItem_( 0 ) == 10.0d && condResult._getItem_( 1 ) == 0.0d )
        List<Int32> counts = MathVec.tableCounts( raw )
        MathRTest.check( "vec.tableCounts", counts.length == 3 && counts._getItem_( 0 ) == 2 )
        MathRTest.check( "vec.modeValue", MathVec.modeValue( raw ) == 1.0d )
    }

    static testVectorize()
    {
        Console.println( "===== MathRTest.testVectorize =====" )
        # ── Mathd（Float64 通道）────────────────────────────
        List<Float64> v = MathRTest.oneToFour()
        List<Float64> s = Mathd.sin( v )
        MathRTest.check( "vec64.sin len", s.length == 4 )
        MathRTest.check( "vec64.sin[0]", MathRTest.near( s._getItem_( 0 ), 0.84147d ) )
        List<Float64> sq = Mathd.sqrt( v )
        MathRTest.check( "vec64.sqrt[3]", MathRTest.near( sq._getItem_( 3 ), 2.0d ) )
        List<Float64> pw = Mathd.pow( v, 2.0d )
        MathRTest.check( "vec64.pow x^2", MathRTest.near( pw._getItem_( 2 ), 9.0d ) )
        List<Float64> ne = Mathd.abs( Mathd.log( Mathd.exp( v ) ) )
        MathRTest.check( "vec64.exp/log/abs", MathRTest.near( ne._getItem_( 1 ), 2.0d ) )
        List<Float64> fr = Mathd.floor( Mathd.round( Mathd.ceil( v ) ) )
        MathRTest.check( "vec64.ceil/round/floor", MathRTest.near( fr._getItem_( 1 ), 2.0d ) )
        # 入参不被修改（返回新 List）
        MathRTest.check( "vec64.no mutation", MathRTest.near( v._getItem_( 2 ), 3.0d ) )
        # null 入参返回空列表
        List<Float64> nl = null
        MathRTest.check( "vec64.null -> empty", Mathd.sin( nl ).length == 0 )

        # ── Mathf（Float32 通道）────────────────────────────
        List<Float32> f = List<Float32>()
        f.add( 1.0f )
        f.add( 4.0f )
        List<Float32> fsq = Mathf.sqrt( f )
        MathRTest.check( "vec32.sqrt[1]", fsq._getItem_( 1 ) == 2.0f )
        # 注：跨模块静态调用的返回值链式 ._getItem_() 直接作另一调用的实参时，
        # 前端解析链会失败（既有限制，MathVec.seq 等旧方法同样复现），
        # 故取值先落局部变量再传入（比较表达式内的链式取值不受影响）
        List<Float32> fcos = Mathf.cos( f )
        MathRTest.check( "vec32.cos[0]", MathRTest.nearF( fcos._getItem_( 0 ), 0.5403f ) )
        MathRTest.check( "vec32.pow", Mathf.pow( f, 2.0f )._getItem_( 1 ) == 16.0f )

        # ── Mathf（Int32 通道：用户示例 sin(List<int>)）──────
        List<Int32> ints = List<Int32>()
        ints.add( 0 )
        ints.add( 1 )
        ints.add( 2 )
        List<Float32> isin = Mathf.sin( ints )
        MathRTest.check( "vecInt.sin len==3", isin.length == 3 )
        MathRTest.check( "vecInt.sin[0]==0", isin._getItem_( 0 ) == 0.0f )
        MathRTest.check( "vecInt.sin[1]", MathRTest.nearF( isin._getItem_( 1 ), 0.8415f ) )
        MathRTest.check( "vecInt.sqrt[1]", Mathf.sqrt( ints )._getItem_( 1 ) == 1.0f )
        List<Float32> iexp = Mathf.exp( ints )
        MathRTest.check( "vecInt.exp[1]", MathRTest.nearF( iexp._getItem_( 1 ), 2.7183f ) )
        List<Float32> icos = Mathf.cos( ints )
        MathRTest.check( "vecInt.cos[0]", MathRTest.nearF( icos._getItem_( 0 ), 1.0f ) )

        # ── Array<T> 直操作重载（Mathd/Mathf：入参/返回均为 Array，返回新数组）──
        # 与 List 版同一底层通道（SystemMathVec*），仅入口免 List 包装；
        # 链式 .toArray() 直接作另一调用实参仍受上方既有限制，故先落局部变量。
        Array<Float64> a64 = MathRTest.oneToFour().toArray()
        Array<Float64> sinA64 = Mathd.sin( a64 )
        MathRTest.check( "arr64.sin len", sinA64.length == 4 )
        MathRTest.check( "arr64.sin[0]", MathRTest.near( sinA64._getItem_( 0 ), 0.84147d ) )
        Array<Float64> sqrtA64 = Mathd.sqrt( a64 )
        MathRTest.check( "arr64.sqrt[3]", MathRTest.near( sqrtA64._getItem_( 3 ), 2.0d ) )
        Array<Float64> powA64 = Mathd.pow( a64, 2.0d )
        MathRTest.check( "arr64.pow x^2", MathRTest.near( powA64._getItem_( 2 ), 9.0d ) )
        MathRTest.check( "arr64.no mutation", a64._getItem_( 2 ) == 3.0d )

        List<Float32> fl = List<Float32>()
        fl.add( 1.0f )
        fl.add( 4.0f )
        Array<Float32> a32 = fl.toArray()
        Array<Float32> sqrtA32 = Mathf.sqrt( a32 )
        MathRTest.check( "arr32.sqrt[1]", sqrtA32._getItem_( 1 ) == 2.0f )
        MathRTest.check( "arr32.pow[1]", Mathf.pow( a32, 2.0f )._getItem_( 1 ) == 16.0f )
        MathRTest.check( "arr32.no mutation", a32._getItem_( 1 ) == 4.0f )
        Array<Float32> zero32 = Array<Float32>( 0 )
        MathRTest.check( "arr32.empty -> len 0", Mathf.sin( zero32 ).length == 0 )

        List<Int32> il = List<Int32>()
        il.add( 0 )
        il.add( 1 )
        il.add( 2 )
        Array<Int32> ai32 = il.toArray()
        Array<Float32> sinAI32 = Mathf.sin( ai32 )
        MathRTest.check( "arrInt.sin len==3", sinAI32.length == 3 )
        MathRTest.check( "arrInt.sin[0]==0", sinAI32._getItem_( 0 ) == 0.0f )
        MathRTest.check( "arrInt.sin[1]", MathRTest.nearF( sinAI32._getItem_( 1 ), 0.8415f ) )
        MathRTest.check( "arrInt.sqrt[1]", Mathf.sqrt( ai32 )._getItem_( 1 ) == 1.0f )
    }

    static fun()
    {
        Console.println( "===== MathRTest: R base 扩展四类函数 =====" )
        MathRTest.testBasic()
        MathRTest.testStats()
        MathRTest.testDist()
        MathRTest.testVec()
        MathRTest.testVectorize()
        string result = "===== MathRTest PASS=" + MathRTest.pass.toString() + " FAIL=" + MathRTest.fail.toString() + " ====="
        Console.println( result )
    }
}
