# =========================================================================
# SimStatsPlotTest —— 合并入 SimGameEngine 的 StatsPlot 端到端测试（无头，纯断言）
#
# 原独立模块 66 项断言整建制迁入统一测试入口（第 24 套），源码零改动。
# 覆盖：
#   1.  Stats：sum/mean/median/min/max/quantile(type-7)/sd/var/cor/cov/order
#   2.  DataFrame：fromCsv 解析 / names/column/rowCount / head/tail / filter /
#       sortBy / summary（6 行统计量）/ groupBy+summarise / tableOf +
#       pandas 优化扩展（mutate / applyColumn·applyMap 族 / locIndex·locRow /
#       copy·setValue·setWhere / fromCsvRange 分块 / merge / codesOf·levelsOf）
#   3.  PlotCanvas：create/fillRect/line/circle/polygon/text 与 pixel 断言
#   4.  Plot：barplot / lineplot / scatter(拟合线) / histogram / pie / boxplot
#        的像素级冒烟（nonWhiteCount / pixelIs）
#   5.  PlotIo：ascii 预览非空
#
# 运行：dotnet run --no-launch-profile --project Project\CSimpleVMTest\CSimpleVMTest.csproj --
#       SLangCore\test\Other\StatsPlotTest\ProjectTest.jsonc
# =========================================================================

import Std;
import SimGameEngine;
import Math;

class SimStatsPlotTest
{
    static int s_pass = 0
    static int s_fail = 0

    public static Int32 passCount()
    {
        ret s_pass
    }

    public static Int32 failCount()
    {
        ret s_fail
    }

    public static void run()
    {
        SimStatsPlotTest.fun()
    }

    static void check( string name, bool ok )
    {
        if ok
        {
            s_pass = s_pass + 1
        }
        else
        {
            s_fail = s_fail + 1
            Console.println( "[FAIL] " + name )
        }
    }

    # 容差范围断言（统计浮点）
    static bool near( Float32 v, Float32 expect, Float32 eps )
    {
        Float32 d = v - expect
        if d < 0.0f
        {
            d = 0.0f - d
        }
        ret d <= eps
    }

    # 简易子串查找（SL String 无 indexOf）
    static Int32 indexOf( string s, string sub )
    {
        Int32 n = s.length
        Int32 m = sub.length
        if m == 0 || n < m
        {
            ret -1
        }
        Int32 i = 0
        while i <= n - m
        {
            Int32 j = 0
            while j < m
            {
                if SystemStringCharCodeAt( s, i + j ) != SystemStringCharCodeAt( sub, j )
                {
                    j = m + 1
                }
                j = j + 1
            }
            if j == m
            {
                ret i
            }
            i = i + 1
        }
        ret -1
    }

    static void fun()
    {
        Console.println( "=== StatsPlotTest begin ===" )

        # ── 1 统计函数（手算基准）────────────────────────────
        List<Float32> v = List<Float32>()
        v.add( 1.0f )
        v.add( 2.0f )
        v.add( 3.0f )
        v.add( 4.0f )
        check( "sum(1..4)=10", StatsPlot.Stats.sum( v ) == 10.0f )
        check( "mean(1..4)=2.5", near( StatsPlot.Stats.mean( v ), 2.5f, 0.0001f ) )
        check( "median(1..4)=2.5", near( StatsPlot.Stats.median( v ), 2.5f, 0.0001f ) )
        check( "min(1..4)=1", StatsPlot.Stats.minValue( v ) == 1.0f )
        check( "max(1..4)=4", StatsPlot.Stats.maxValue( v ) == 4.0f )
        check( "quantile(1..4,0.25)=1.75", near( StatsPlot.Stats.quantile( v, 0.25f ), 1.75f, 0.0001f ) )

        List<Float32> w = List<Float32>()
        w.add( 2.0f )
        w.add( 4.0f )
        w.add( 4.0f )
        w.add( 4.0f )
        w.add( 5.0f )
        w.add( 5.0f )
        w.add( 7.0f )
        w.add( 9.0f )
        check( "median(w)=4.5", near( StatsPlot.Stats.median( w ), 4.5f, 0.0001f ) )
        check( "quantile(w,0.25)=4", near( StatsPlot.Stats.quantile( w, 0.25f ), 4.0f, 0.0001f ) )
        check( "quantile(w,0.75)=5.5", near( StatsPlot.Stats.quantile( w, 0.75f ), 5.5f, 0.0001f ) )
        Float32 sdw = StatsPlot.Stats.sd( w )
        check( "sd(w)~2.138", sdw > 2.13f && sdw < 2.15f )
        Float32 vw = StatsPlot.Stats.variance( w )
        check( "var(w)~4.571", vw > 4.55f && vw < 4.60f )

        List<Float32> x1 = List<Float32>()
        x1.add( 1.0f )
        x1.add( 2.0f )
        x1.add( 3.0f )
        List<Float32> y1 = List<Float32>()
        y1.add( 2.0f )
        y1.add( 4.0f )
        y1.add( 6.0f )
        check( "cor=1 (perfect)", near( StatsPlot.Stats.correlation( x1, y1 ), 1.0f, 0.0001f ) )
        check( "cov==2", near( StatsPlot.Stats.covariance( x1, y1 ), 2.0f, 0.0001f ) )
        List<Int32> ord = StatsPlot.Stats.order( v, false )
        Int32 o0 = 0
        Int32 o3 = 3
        check( "order asc idx", ord._getItem_( o0 ) == 0 && ord._getItem_( o3 ) == 3 )
        List<Int32> ordD = StatsPlot.Stats.order( v, true )
        check( "order desc idx", ordD._getItem_( o0 ) == 3 && ordD._getItem_( o3 ) == 0 )

        # ── 1b Matrix 输入统计重载（2×3：行0 [1,2,3] / 行1 [4,5,6]）──
        Matrix mtx = Matrix( 2, 3 )
        mtx.setValue( 0, 0, 1.0f )
        mtx.setValue( 0, 1, 2.0f )
        mtx.setValue( 0, 2, 3.0f )
        mtx.setValue( 1, 0, 4.0f )
        mtx.setValue( 1, 1, 5.0f )
        mtx.setValue( 1, 2, 6.0f )
        check( "mtx flat count=6", MathStatsF.flat( mtx ).length == 6 )
        check( "mtx sum=21", near( MathStatsF.sum( mtx ), 21.0f, 0.0001f ) )
        check( "mtx mean=3.5", near( MathStatsF.mean( mtx ), 3.5f, 0.0001f ) )
        check( "mtx min=1", MathStatsF.minValue( mtx ) == 1.0f )
        check( "mtx max=6", MathStatsF.maxValue( mtx ) == 6.0f )
        check( "mtx median=3.5", near( MathStatsF.median( mtx ), 3.5f, 0.0001f ) )
        check( "mtx q25=2.25", near( MathStatsF.quantile( mtx, 0.25f ), 2.25f, 0.0001f ) )
        List<Float32> rs = MathStatsF.rowSums( mtx )
        check( "mtx rowSums=[6,15]", near( rs._getItem_( 0 ), 6.0f, 0.0001f ) && near( rs._getItem_( 1 ), 15.0f, 0.0001f ) )
        List<Float32> cs = MathStatsF.colSums( mtx )
        check( "mtx colSums=[5,7,9]", near( cs._getItem_( 0 ), 5.0f, 0.0001f ) && near( cs._getItem_( 1 ), 7.0f, 0.0001f ) && near( cs._getItem_( 2 ), 9.0f, 0.0001f ) )
        List<Float32> rm = MathStatsF.rowMeans( mtx )
        check( "mtx rowMeans=[2,5]", near( rm._getItem_( 0 ), 2.0f, 0.0001f ) && near( rm._getItem_( 1 ), 5.0f, 0.0001f ) )
        List<Float32> cm = MathStatsF.colMeans( mtx )
        check( "mtx colMeans=[2.5,3.5,4.5]", near( cm._getItem_( 0 ), 2.5f, 0.0001f ) && near( cm._getItem_( 1 ), 3.5f, 0.0001f ) && near( cm._getItem_( 2 ), 4.5f, 0.0001f ) )
        List<Float32> r0 = MathStatsF.row( mtx, 0 )
        check( "mtx row(0)=[1,2,3]", near( r0._getItem_( 0 ), 1.0f, 0.0001f ) && near( r0._getItem_( 1 ), 2.0f, 0.0001f ) && near( r0._getItem_( 2 ), 3.0f, 0.0001f ) )
        List<Float32> c1 = MathStatsF.col( mtx, 1 )
        check( "mtx col(1)=[2,5]", near( c1._getItem_( 0 ), 2.0f, 0.0001f ) && near( c1._getItem_( 1 ), 5.0f, 0.0001f ) )

        # ── 2 DataFrame ──────────────────────────────────────
        string csv = "city,sales,profit\n1,10,2.5\n2,20,3.0\n1,15,4.5"
        StatsPlot.DataFrame df = StatsPlot.DataFrame.fromCsv( csv )
        check( "csv rowCount=3", df.rowCount() == 3 )
        check( "csv colCount=3", df.colCount() == 3 )
        check( "csv names[0]=city", df.nameAt( 0 ) == "city" )
        check( "has(sales)", df.has( "sales" ) )
        check( "!has(nope)", df.has( "nope" ) == false )
        List<Float32> sales = df.column( "sales" )
        Int32 s0 = 0
        Int32 s1 = 1
        Int32 s2 = 2
        check( "sales 10/20/15", sales._getItem_( s0 ) == 10.0f && sales._getItem_( s1 ) == 20.0f && sales._getItem_( s2 ) == 15.0f )

        StatsPlot.DataFrame h2 = df.head( 2 )
        check( "head(2) rows=2", h2.rowCount() == 2 )
        StatsPlot.DataFrame tl = df.tail( 1 )
        check( "tail(1) rows=1", tl.rowCount() == 1 )
        List<Float32> tlSales = tl.column( "sales" )
        check( "tail(1) sales=15", tlSales._getItem_( s0 ) == 15.0f )

        List<bool> which = List<bool>()
        which.add( false )
        which.add( true )
        which.add( true )
        StatsPlot.DataFrame big = df.filter( which )
        check( "filter rows=2", big.rowCount() == 2 )
        check( "filter colCount=3", big.colCount() == 3 )
        List<Float32> bigSales = big.column( "sales" )
        check( "filter first sales=20", bigSales._getItem_( s0 ) == 20.0f )

        StatsPlot.DataFrame srt = df.sortBy( "sales", true )
        List<Float32> srtSales = srt.column( "sales" )
        check( "sort desc sales 20/15/10", srtSales._getItem_( s0 ) == 20.0f && srtSales._getItem_( s2 ) == 10.0f )

        StatsPlot.DataFrame sm = df.summary()
        check( "summary rows=6", sm.rowCount() == 6 )
        check( "summary colCount=3", sm.colCount() == 3 )
        check( "summary labels 6", sm.summaryLabels().length == 6 )
        List<Float32> ss = sm.column( "sales" )
        check( "summary sales min=10", ss._getItem_( s0 ) == 10.0f )
        check( "summary sales median=15", near( ss._getItem_( 2 ), 15.0f, 0.0001f ) )
        check( "summary sales mean=15", near( ss._getItem_( 3 ), 15.0f, 0.0001f ) )
        check( "summary sales max=20", ss._getItem_( 5 ) == 20.0f )

        StatsPlot.StatsGroup g = df.groupBy( "city" )
        check( "group keyCount=2", g.keyCount() == 2 )
        check( "group key[0]=1", g.keyAt( 0 ) == 1.0f )
        check( "group size[0]=2", g.sizeOf( 0 ) == 2 )
        check( "group size[1]=1", g.sizeOf( 1 ) == 1 )
        check( "group mean[0] sales=12.5", near( g.mean( 0, "sales" ), 12.5f, 0.0001f ) )
        check( "group sum[1] sales=20", g.sum( 1, "sales" ) == 20.0f )
        StatsPlot.DataFrame gs = g.summarise( "sales", "mean" )
        check( "summarise rows=2", gs.rowCount() == 2 )
        List<Float32> gsMean = gs.column( "mean" )
        check( "summarise mean[0]=12.5", near( gsMean._getItem_( s0 ), 12.5f, 0.0001f ) )
        StatsPlot.DataFrame gs2 = g.summarise( "sales", "sum" )
        List<Float32> gsSum = gs2.column( "sum" )
        check( "summarise sum[1]=20", gsSum._getItem_( s1 ) == 20.0f )
        StatsPlot.DataFrame gs3 = g.summarise( "sales", "count" )
        List<Float32> gsCnt = gs3.column( "count" )
        check( "summarise count[0]=2", gsCnt._getItem_( s0 ) == 2.0f )

        StatsPlot.DataFrame tb = df.tableOf( "city" )
        check( "table rows=2", tb.rowCount() == 2 )
        List<Float32> tbVal = tb.column( "value" )
        List<Float32> tbCnt = tb.column( "count" )
        check( "table value[0]=1", tbVal._getItem_( s0 ) == 1.0f )
        check( "table count[0]=2", tbCnt._getItem_( s0 ) == 2.0f )
        check( "table count[1]=1", tbCnt._getItem_( s1 ) == 1.0f )

        # ── 2b DataFrame pandas 优化扩展（runoob pandas-optimization）──
        # 向量化派生列（网页 df['C'] = df['A'] + df['B']）：total = sales + profit
        StatsPlot.DataFrame dmut = df.mutate( "total", "sales", "add", "profit" )
        check( "mutate colCount=4", dmut.colCount() == 4 )
        List<Float32> mutTotal = dmut.column( "total" )
        check( "mutate total=[12.5,23,19.5]", near( mutTotal._getItem_( s0 ), 12.5f, 0.0001f ) && near( mutTotal._getItem_( s1 ), 23.0f, 0.0001f ) && near( mutTotal._getItem_( s2 ), 19.5f, 0.0001f ) )
        # apply 列级（网页 df['A'].apply(lambda x: x**2)）
        StatsPlot.DataFrame dac = df.applyColumn( "sq", "sales", "square" )
        check( "applyColumn colCount=4", dac.colCount() == 4 )
        List<Float32> acSq = dac.column( "sq" )
        check( "applyColumn sq=[100,400,225]", acSq._getItem_( s0 ) == 100.0f && acSq._getItem_( s1 ) == 400.0f && acSq._getItem_( s2 ) == 225.0f )
        List<Float32> acv = df.applyColumnValues( "profit", "sqrt" )
        check( "applyValues sqrt(2.5)~1.58", acv._getItem_( s0 ) > 1.58f && acv._getItem_( s0 ) < 1.59f )
        # applyMap 全表元素级（网页 df.applymap(lambda x: x*10) / df.applymap(f)）
        StatsPlot.DataFrame damw = df.applyMapWith( "mul", 10.0f )
        List<Float32> amwSales = damw.column( "sales" )
        check( "applyMapWith sales*10", amwSales._getItem_( s0 ) == 100.0f && amwSales._getItem_( s2 ) == 150.0f )
        List<Float32> amwProfit = damw.column( "profit" )
        check( "applyMapWith profit*10", near( amwProfit._getItem_( s0 ), 25.0f, 0.001f ) )
        StatsPlot.DataFrame damn = df.applyMap( "neg" )
        List<Float32> amnProfit = damn.column( "profit" )
        check( "applyMap neg profit", near( amnProfit._getItem_( s1 ), -3.0f, 0.0001f ) )
        # 索引快查（网页 set_index + df.loc[2]）
        check( "locIndex city=2 -> 1", df.locIndex( "city", 2.0f ) == 1 )
        check( "locIndex miss -> -1", df.locIndex( "city", 9.0f ) == -1 )
        List<Float32> lrow = df.locRow( "city", 2.0f )
        check( "locRow len=3", lrow.length == 3 )
        check( "locRow sales=20", lrow._getItem_( 1 ) == 20.0f )
        # copy + setValue/setWhere（网页 df.loc[mask,'A']=0 免链式赋值）
        StatsPlot.DataFrame dcp = df.copy()
        dcp.setValue( 0, "sales", 99.0f )
        List<Float32> cpSales = dcp.column( "sales" )
        check( "copy setValue cp[0]=99", cpSales._getItem_( s0 ) == 99.0f )
        check( "copy keeps original intact", sales._getItem_( s0 ) == 10.0f )
        StatsPlot.DataFrame dsw = df.copy()
        dsw.setWhere( "sales", which, 0.0f )
        List<Float32> swSales = dsw.column( "sales" )
        check( "setWhere [10,0,0]", swSales._getItem_( s0 ) == 10.0f && swSales._getItem_( s1 ) == 0.0f && swSales._getItem_( s2 ) == 0.0f )
        # 分块加载（网页 pd.read_csv(chunksize=)）
        string bigCsv = "a,b\n1,10\n2,20\n3,30\n4,40\n5,50"
        StatsPlot.DataFrame ch1 = StatsPlot.DataFrame.fromCsvRange( bigCsv, 0, 2 )
        check( "chunk1 rows=2", ch1.rowCount() == 2 )
        List<Float32> ch1a = ch1.column( "a" )
        check( "chunk1 a=[1,2]", ch1a._getItem_( s0 ) == 1.0f && ch1a._getItem_( s1 ) == 2.0f )
        StatsPlot.DataFrame ch3 = StatsPlot.DataFrame.fromCsvRange( bigCsv, 4, 2 )
        check( "chunk3 rows=1 (tail row)", ch3.rowCount() == 1 )
        List<Float32> ch3a = ch3.column( "a" )
        check( "chunk3 a=5", ch3a._getItem_( s0 ) == 5.0f )
        StatsPlot.DataFrame ch4 = StatsPlot.DataFrame.fromCsvRange( bigCsv, 6, 2 )
        check( "chunk4 past-end rows=0", ch4.rowCount() == 0 )
        # merge（网页 pd.merge(df1, df2, on='ID', how='inner')）
        string m1csv = "ID,V1\n1,10\n2,20\n3,30\n4,40"
        string m2csv = "ID,V1\n1,100\n2,200\n5,500"
        StatsPlot.DataFrame dfa = StatsPlot.DataFrame.fromCsv( m1csv )
        StatsPlot.DataFrame dfb = StatsPlot.DataFrame.fromCsv( m2csv )
        StatsPlot.DataFrame mi = dfa.merge( dfb, "ID", "inner" )
        check( "merge inner rows=2", mi.rowCount() == 2 )
        List<Float32> miId = mi.column( "ID" )
        check( "merge inner ID=[1,2]", miId._getItem_( s0 ) == 1.0f && miId._getItem_( s1 ) == 2.0f )
        check( "merge suffix _x/_y", mi.nameAt( 1 ) == "V1_x" && mi.nameAt( 2 ) == "V1_y" )
        List<Float32> miY = mi.column( "V1_y" )
        check( "merge inner V1_y[0]=100", miY._getItem_( s0 ) == 100.0f )
        StatsPlot.DataFrame ml = dfa.merge( dfb, "ID", "left" )
        check( "merge left rows=4", ml.rowCount() == 4 )
        List<Float32> mlY = ml.column( "V1_y" )
        check( "merge left unmatched fills 0", mlY._getItem_( 2 ) == 0.0f && mlY._getItem_( 3 ) == 0.0f )
        StatsPlot.DataFrame mr = dfa.merge( dfb, "ID", "right" )
        check( "merge right rows=3", mr.rowCount() == 3 )
        List<Float32> mrX = mr.column( "V1_x" )
        List<Float32> mrId = mr.column( "ID" )
        check( "merge right last row key=5 left=0", mrId._getItem_( 2 ) == 5.0f && mrX._getItem_( 2 ) == 0.0f )
        StatsPlot.DataFrame mo = dfa.merge( dfb, "ID", "outer" )
        check( "merge outer rows=5", mo.rowCount() == 5 )
        # category 编码（网页 astype('category')）
        List<Float32> codes = df.codesOf( "city" )
        check( "codesOf=[0,1,0]", codes._getItem_( s0 ) == 0.0f && codes._getItem_( s1 ) == 1.0f && codes._getItem_( s2 ) == 0.0f )
        List<Float32> lvls = df.levelsOf( "city" )
        check( "levelsOf=[1,2]", lvls._getItem_( s0 ) == 1.0f && lvls._getItem_( s1 ) == 2.0f )

        List<Float32> brk = StatsPlot.Stats.histBreaks( w, 0 )
        List<Int32> cnt = StatsPlot.Stats.histCounts( w, 0 )
        check( "hist breaks=5 (n=8 sturges k=4)", brk.length == 5 )
        Int32 csum = cnt._getItem_( 0 ) + cnt._getItem_( 1 ) + cnt._getItem_( 2 ) + cnt._getItem_( 3 )
        check( "hist counts sum=8", csum == 8 )
        check( "hist counts[1]=5", cnt._getItem_( 1 ) == 5 )

        # ── 3/4 图表画布像素冒烟 ─────────────────────────────
        StatsPlot.PlotCanvas cBar = StatsPlot.Plot.barplot( sales, null, "Sales by city" )
        check( "barplot canvas 720x480", cBar.width() == 720 && cBar.height() == 480 )
        check( "barplot painted >1000", cBar.nonWhiteCount( 0, 0, 720, 480 ) > 1000 )
        Int32 barZone = cBar.nonWhiteCount( 60, 200, 700, 440 )
        check( "barplot bars zone >200", barZone > 200 )
        check( "barplot title zone >0", cBar.nonWhiteCount( 300, 5, 430, 26 ) > 0 )
        StatsPlot.PlotCanvas cb2 = StatsPlot.Plot.barplot( sales )
        check( "barplot overload painted", cb2.nonWhiteCount( 0, 0, 720, 480 ) > 1000 )

        List<Float32> trend = List<Float32>()
        trend.add( 1.0f )
        trend.add( 2.5f )
        trend.add( 2.0f )
        trend.add( 4.0f )
        trend.add( 3.5f )
        StatsPlot.PlotCanvas cLine = StatsPlot.Plot.lineplot( trend, "Trend" )
        check( "lineplot painted >300", cLine.nonWhiteCount( 0, 0, 720, 480 ) > 300 )

        List<Float32> xs = List<Float32>()
        xs.add( 1.0f )
        xs.add( 2.0f )
        xs.add( 3.0f )
        xs.add( 4.0f )
        xs.add( 5.0f )
        List<Float32> ys = List<Float32>()
        ys.add( 2.0f )
        ys.add( 4.1f )
        ys.add( 5.9f )
        ys.add( 8.2f )
        ys.add( 10.0f )
        StatsPlot.PlotCanvas cSc = StatsPlot.Plot.scatter( xs, ys, "xy" )
        check( "scatter painted >200", cSc.nonWhiteCount( 0, 0, 720, 480 ) > 200 )
        Int32 redCnt = 0
        Int32 sx = 56
        Int32 red = StatsPlot.PlotCanvas.rgb( 220, 0, 0 )
        while sx < 706
        {
            Int32 sy = 30
            while sy < 440
            {
                if cSc.pixelAt( sx, sy ) == red
                {
                    redCnt = redCnt + 1
                }
                sy = sy + 3
            }
            sx = sx + 3
        }
        check( "scatter fit-line red >10", redCnt > 10 )

        StatsPlot.PlotCanvas cHist = StatsPlot.Plot.histogram( w, 4, "Hist" )
        check( "histogram painted >200", cHist.nonWhiteCount( 0, 0, 720, 480 ) > 200 )

        List<Float32> pieV = List<Float32>()
        pieV.add( 10.0f )
        pieV.add( 20.0f )
        pieV.add( 30.0f )
        List<string> pieL = List<string>()
        pieL.add( "A" )
        pieL.add( "B" )
        pieL.add( "C" )
        StatsPlot.PlotCanvas cPie = StatsPlot.Plot.pie( pieV, pieL, "Share" )
        check( "pie painted >2000", cPie.nonWhiteCount( 0, 0, 720, 480 ) > 2000 )
        check( "pie center zone dark", cPie.nonWhiteCount( 241, 225, 261, 245 ) > 10 )

        # boxplot：两箱（扁平向量 + 分组计数）
        List<Float32> flat = List<Float32>()
        Int32 fi = 0
        while fi < v.length
        {
            flat.add( v._getItem_( fi ) )
            fi = fi + 1
        }
        fi = 0
        while fi < w.length
        {
            flat.add( w._getItem_( fi ) )
            fi = fi + 1
        }
        List<Int32> sizes = List<Int32>()
        sizes.add( v.length )
        sizes.add( w.length )
        List<string> glab = List<string>()
        glab.add( "V" )
        glab.add( "W" )
        StatsPlot.PlotCanvas cBox = StatsPlot.Plot.boxplot( flat, sizes, glab, "Groups" )
        check( "boxplot painted >500", cBox.nonWhiteCount( 0, 0, 720, 480 ) > 500 )

        # ── mpl 会话 grid 参数：axis / color / linestyle / linewidth ──
        StatsPlot.PlotMpl.figure( 320, 240 )
        StatsPlot.PlotMpl.plot( xs, ys, "s" )
        StatsPlot.PlotMpl.grid( true, DrawTypes.GRID_AXIS_Y )
        StatsPlot.PlotMpl.gridStyle( DrawTypes.red(), DrawTypes.LTY_DASHED, 2 )
        StatsPlot.PlotCanvas mplC = StatsPlot.PlotMpl.render()
        check( "mpl grid session canvas non-null", mplC != null )
        if mplC != null
        {
            check( "mpl grid paints >50", mplC.nonWhiteCount( 0, 0, 320, 240 ) > 50 )
        }
        StatsPlot.PlotMpl.close()

        # ── mpl 会话 scatter：大小/透明度 + 逐点大小/颜色数组 ──
        StatsPlot.PlotMpl.figure( 320, 240 )
        StatsPlot.PlotMpl.scatter( xs, ys, 6, 0.6f )
        List<Float32> ssz = List<Float32>()
        ssz.add( 2.0f )
        ssz.add( 5.0f )
        ssz.add( 3.0f )
        ssz.add( 6.0f )
        ssz.add( 3.0f )
        List<Int32> sco = List<Int32>()
        sco.add( DrawTypes.red() )
        sco.add( DrawTypes.green() )
        sco.add( DrawTypes.blue() )
        sco.add( DrawTypes.red() )
        sco.add( DrawTypes.blue() )
        StatsPlot.PlotMpl.scatter( xs, ys, ssz, sco )
        StatsPlot.PlotCanvas mplSc = StatsPlot.PlotMpl.render()
        check( "mpl scatter session canvas non-null", mplSc != null )
        if mplSc != null
        {
            check( "mpl scatter paints >50", mplSc.nonWhiteCount( 0, 0, 320, 240 ) > 50 )
        }
        StatsPlot.PlotMpl.close()

        # ── mpl 会话 hist：range / weights / density / cumulative / log ──
        List<Float32> hv = List<Float32>()
        hv.add( 0.0f )
        hv.add( 1.0f )
        hv.add( 2.0f )
        hv.add( 3.0f )
        hv.add( 4.0f )
        List<Float32> hw = List<Float32>()
        hw.add( 1.0f )
        hw.add( 2.0f )
        hw.add( 3.0f )
        hw.add( 4.0f )
        hw.add( 5.0f )
        StatsPlot.HistParams hp = StatsPlot.HistParams()
        hp.setBins( 2 )
        hp.setRange( 0.0f, 4.0f )
        hp.setWeights( hw )
        HistData hd = StatsPlot.PlotMpl.histData( hv, hp )
        check( "mpl hist range breaks", hd.breaks.length == 3 )
        Float32 br0 = hd.breaks._getItem_( 0 )
        Float32 br2 = hd.breaks._getItem_( 2 )
        check( "mpl hist range lo", br0 == 0.0f )
        check( "mpl hist range hi", br2 == 4.0f )
        Float32 cnt0 = hd.counts._getItem_( 0 )
        Float32 cnt1 = hd.counts._getItem_( 1 )
        check( "mpl hist weights bin0", cnt0 == 3.0f )
        check( "mpl hist weights bin1", cnt1 == 12.0f )
        hp.setDensity( true )
        hd = StatsPlot.PlotMpl.histData( hv, hp )
        Float32 d0 = hd.counts._getItem_( 0 )
        Float32 d1 = hd.counts._getItem_( 1 )
        Float32 densSum = ( d0 + d1 ) * 2.0f
        check( "mpl hist density sums to 1", densSum > 0.99f && densSum < 1.01f )
        hp.setCumulative( true )
        hd = StatsPlot.PlotMpl.histData( hv, hp )
        Float32 cum0 = hd.counts._getItem_( 0 )
        Float32 cum1 = hd.counts._getItem_( 1 )
        check( "mpl hist cumulative last", cum1 > 0.49f && cum1 < 0.51f )
        hp.setLog( true )
        hd = StatsPlot.PlotMpl.histData( hv, hp )
        Float32 lg0 = hd.counts._getItem_( 0 )
        Float32 lg1 = hd.counts._getItem_( 1 )
        check( "mpl hist log positive", lg0 > 0.0f && lg1 > lg0 )

        # ── mpl 会话 hist：bottom / stacked / histtype / align / rwidth / color / alpha ──
        StatsPlot.PlotMpl.figure( 320, 240 )
        StatsPlot.HistParams hp2 = StatsPlot.HistParams()
        hp2.setBins( 3 )
        hp2.setBottom( 1.0f )
        hp2.setStacked( true )
        hp2.setHistType( DrawTypes.HIST_BARSTACKED )
        hp2.setAlign( DrawTypes.HIST_ALIGN_LEFT )
        hp2.setRwidth( 0.5f )
        hp2.setColor( DrawTypes.red() )
        hp2.setAlpha( 0.6f )
        hp2.setLabel( "STACK" )
        StatsPlot.PlotMpl.hist( hv, hp2 )
        StatsPlot.PlotMpl.hist( hv, hp2 )
        StatsPlot.PlotMpl.legend( true )
        StatsPlot.PlotCanvas mplHist = StatsPlot.PlotMpl.render()
        check( "mpl hist stacked canvas non-null", mplHist != null )
        if mplHist != null
        {
            check( "mpl hist stacked paints >50", mplHist.nonWhiteCount( 0, 0, 320, 240 ) > 50 )
        }
        StatsPlot.PlotMpl.close()

        # ── mpl 会话 hist：orientation=horizontal ──
        StatsPlot.PlotMpl.figure( 320, 240 )
        StatsPlot.HistParams hp3 = StatsPlot.HistParams()
        hp3.setBins( 4 )
        hp3.setOrientation( DrawTypes.HIST_HORIZONTAL )
        hp3.setAlign( DrawTypes.HIST_ALIGN_RIGHT )
        hp3.setRwidth( 0.7f )
        StatsPlot.PlotMpl.hist( hv, hp3 )
        StatsPlot.PlotCanvas mplHistH = StatsPlot.PlotMpl.render()
        check( "mpl hist horizontal canvas non-null", mplHistH != null )
        if mplHistH != null
        {
            check( "mpl hist horizontal paints >50", mplHistH.nonWhiteCount( 0, 0, 320, 240 ) > 50 )
        }
        StatsPlot.PlotMpl.close()

        # ── 5 PlotIo ─────────────────────────────────────────
        string asciiBar = StatsPlot.PlotIo.ascii( cBar )
        check( "ascii bar non-empty", asciiBar.length > 20 )
        check( "ascii bar has @", SimStatsPlotTest.indexOf( asciiBar, "@" ) >= 0 )

        # ── 6 r5 新图族：grouped/stacked bar · area · heatmap · table grid ──
        List<Float32> qFlat = List<Float32>()
        qFlat.add( 1.0f )
        qFlat.add( 2.0f )
        qFlat.add( 3.0f )
        qFlat.add( 4.0f )
        List<Int32> qSizes = List<Int32>()
        qSizes.add( 2 )
        qSizes.add( 2 )
        List<string> qSer = List<string>()
        qSer.add( "A" )
        qSer.add( "B" )
        List<string> qLab = List<string>()
        qLab.add( "G1" )
        qLab.add( "G2" )
        StatsPlot.PlotCanvas qGrp = StatsPlot.Plot.barplotGrouped( qFlat, qSizes, qSer, qLab, "Grouped" )
        check( "barplotGrouped painted >500", qGrp.nonWhiteCount( 0, 0, 720, 480 ) > 500 )
        StatsPlot.PlotCanvas qStk = StatsPlot.Plot.barplotStacked( qFlat, qSizes, qSer, qLab, "Stacked" )
        check( "barplotStacked painted >500", qStk.nonWhiteCount( 0, 0, 720, 480 ) > 500 )
        List<Float32> qXs = List<Float32>()
        qXs.add( 0.0f )
        qXs.add( 1.0f )
        qXs.add( 2.0f )
        qXs.add( 3.0f )
        StatsPlot.PlotCanvas qArea = StatsPlot.Plot.areaplot( qXs, qFlat, qSizes, qSer, "Area" )
        check( "areaplot painted >300", qArea.nonWhiteCount( 0, 0, 720, 480 ) > 300 )

        List<Float32> qHmVals = List<Float32>()
        qHmVals.add( 0.0f )
        qHmVals.add( 1.0f )
        qHmVals.add( 1.0f )
        qHmVals.add( 0.0f )
        List<string> qHmR = List<string>()
        qHmR.add( "r1" )
        qHmR.add( "r2" )
        List<string> qHmC = List<string>()
        qHmC.add( "c1" )
        qHmC.add( "c2" )
        StatsPlot.PlotCanvas qHm = StatsPlot.Plot.heatmap( qHmVals, 2, 2, qHmR, qHmC, "Heat" )
        check( "heatmap painted >2000", qHm.nonWhiteCount( 0, 0, 720, 480 ) > 2000 )
        Int32 qMultiColor = 0
        Int32 qFirstPix = 0
        Int32 qY = 40
        while qY < 460
        {
            Int32 qP = qHm.pixelAt( 200, qY )
            if qP != 0xFFFFFFFF
            {
                if qFirstPix == 0
                {
                    qFirstPix = qP
                }
                else
                {
                    if qP != qFirstPix
                    {
                        qMultiColor = 1
                        qY = 100000
                    }
                }
            }
            qY = qY + 8
        }
        check( "heatmap paints more than one color", qMultiColor == 1 )

        StatsPlot.PlotCanvas qGrid = StatsPlot.Plot.tableGridCsv( csv, 10, "Grid" )
        check( "tableGridCsv painted >150", qGrid.nonWhiteCount( 0, 0, 720, 480 ) > 150 )

        # ── 7 r5 PlotMpl df 族 + PyPlot 门面转发 ──
        StatsPlot.PlotMpl.figure( 320, 240 )
        StatsPlot.PlotMpl.plotDf( df, "sales", "profit", "sp" )
        StatsPlot.PlotCanvas qDfLine = StatsPlot.PlotMpl.render()
        check( "mpl plotDf canvas non-null", qDfLine != null )
        if qDfLine != null
        {
            check( "mpl plotDf paints >50", qDfLine.nonWhiteCount( 0, 0, 320, 240 ) > 50 )
        }
        StatsPlot.PlotMpl.close()

        StatsPlot.PlotMpl.figure( 320, 240 )
        StatsPlot.PlotMpl.plotDfAll( df )
        StatsPlot.PlotCanvas qDfAll = StatsPlot.PlotMpl.render()
        check( "mpl plotDfAll canvas non-null", qDfAll != null )
        StatsPlot.PlotMpl.close()

        StatsPlot.PlotMpl.figure( 320, 240 )
        StatsPlot.PlotMpl.barDf( df )
        StatsPlot.PlotCanvas qDfBar = StatsPlot.PlotMpl.render()
        check( "mpl barDf canvas non-null", qDfBar != null )
        StatsPlot.PlotMpl.close()

        StatsPlot.PlotMpl.figure( 320, 240 )
        StatsPlot.PlotMpl.histDf( df, 4 )
        StatsPlot.PlotCanvas qDfHist = StatsPlot.PlotMpl.render()
        check( "mpl histDf canvas non-null", qDfHist != null )
        StatsPlot.PlotMpl.close()

        StatsPlot.PlotMpl.figure( 320, 240 )
        StatsPlot.PlotMpl.pieDf( df, "city" )
        StatsPlot.PlotCanvas qDfPie = StatsPlot.PlotMpl.render()
        check( "mpl pieDf canvas non-null", qDfPie != null )
        StatsPlot.PlotMpl.close()

        StatsPlot.PlotCanvas qDfBox = StatsPlot.PlotMpl.boxplotDf( df )
        check( "boxplotDf canvas non-null", qDfBox != null )
        if qDfBox != null
        {
            check( "boxplotDf paints >50", qDfBox.nonWhiteCount( 0, 0, 320, 240 ) > 50 )
        }

        PyPlot.figure( 320, 240 )
        PyPlot.plotDf( df, "sales", "profit", "py" )
        StatsPlot.PlotCanvas qPyDf = StatsPlot.PlotMpl.render()
        check( "PyPlot facade routes plotDf", qPyDf != null )
        PyPlot.close()

        # ── 8 r5 CSV 桥：plotCsvColumns 与手工拆列 Plot.scatter 像素一致 ──
        List<Float32> qIdx = List<Float32>()
        qIdx.add( 0.0f )
        qIdx.add( 1.0f )
        qIdx.add( 2.0f )
        List<Float32> qSales = List<Float32>()
        qSales.add( 10.0f )
        qSales.add( 20.0f )
        qSales.add( 15.0f )
        DrawCanvas qCsvA = RDataChart.plotCsvColumns( csv, "", "sales", "t" )
        StatsPlot.PlotCanvas qCsvB = StatsPlot.Plot.scatter( qIdx, qSales, "t" )
        check( "plotCsvColumns total whites match manual scatter", qCsvA.nonWhiteCount( 0, 0, 720, 480 ) == qCsvB.nonWhiteCount( 0, 0, 720, 480 ) )
        Int32 qGridDiff = 0
        Int32 qgy = 0
        while qgy < 480
        {
            Int32 qgx = 0
            while qgx < 720
            {
                if qCsvA.nonWhiteCount( qgx, qgy, 72, 48 ) != qCsvB.nonWhiteCount( qgx, qgy, 72, 48 )
                {
                    qGridDiff = qGridDiff + 1
                }
                qgx = qgx + 72
            }
            qgy = qgy + 48
        }
        check( "plotCsvColumns grid blocks identical (diff=" + qGridDiff + ")", qGridDiff == 0 )
        DrawCanvas qCsvXY = RDataChart.plotCsvColumns( csv, "sales", "profit", "xy" )
        check( "plotCsvColumns x/y mode painted", qCsvXY.nonWhiteCount( 0, 0, 720, 480 ) > 100 )
        DrawCanvas qCsvNull = RDataChart.plotCsvColumns( "", "sales", "sales", "empty" )
        check( "plotCsvColumns empty text guarded", qCsvNull != null )

        qGrp.free()
        qStk.free()
        qArea.free()
        qHm.free()
        qGrid.free()
        qDfLine.free()
        qDfAll.free()
        qDfBar.free()
        qDfHist.free()
        qDfPie.free()
        qDfBox.free()
        qPyDf.free()
        qCsvA.free()
        qCsvB.free()
        qCsvXY.free()
        qCsvNull.free()

        cBar.free()
        cb2.free()
        cLine.free()
        cSc.free()
        cHist.free()
        cPie.free()
        cBox.free()

        Console.println( "SimStatsPlotTest PASS=" + SimStatsPlotTest.passCount() + " FAIL=" + SimStatsPlotTest.failCount() )
    }
}