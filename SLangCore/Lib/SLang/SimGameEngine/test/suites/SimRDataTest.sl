# =========================================================================
# SimRDataTest —— Std.RData 统计数据结构 + 引擎映射/chart 接口（第 25 套）
#
# 覆盖：RVector（含 NA）/ RFactor / RTimeSeries / RForecast / RTable（CSV）
# + RDataChart 五个映射接口与画布→RenderTexture 通道。全部离屏断言。
# =========================================================================

import Std;
import SimGameEngine;

public class SimRDataTest
{
    static Int32 _pass = 0
    static Int32 _fail = 0

    static void check( bool cond, string msg )
    {
        if cond
        {
            _pass = _pass + 1
        }
        else
        {
            _fail = _fail + 1
            Console.println( "[FAIL] " + msg )
        }
    }

    static Int32 passCount()
    {
        ret _pass
    }

    static Int32 failCount()
    {
        ret _fail
    }

    static List<Float32> nums()
    {
        List<Float32> v = List<Float32>()
        v.add( 1.0f )
        v.add( 2.0f )
        v.add( 3.0f )
        v.add( 4.0f )
        ret v
    }

    static List<string> cats()
    {
        List<string> l = List<string>()
        l.add( "A" )
        l.add( "B" )
        l.add( "A" )
        l.add( "C" )
        l.add( "B" )
        ret l
    }

    # 简易子串查找（SL String 无 indexOf；同 SimStatsPlotTest 模式）
    static Int32 indexOfSub( string s, string sub )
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

    public static void run()
    {
        Console.println( "  [RData] RVector: NA / statistics / slice / diff" )
        RData.RVector v = RData.RVector.create( SimRDataTest.nums() )
        check( v.length() == 4, "RVector length" )
        check( v.at( 0 ) == 1.0f && v.at( 3 ) == 4.0f, "RVector at" )
        check( v.at( 20 ) == 0.0f, "RVector out-of-range reads 0" )
        check( v.sum() == 10.0f, "RVector sum" )
        check( v.mean() == 2.5f, "RVector mean" )
        check( v.minValue() == 1.0f && v.maxValue() == 4.0f, "RVector min/max" )
        check( v.countNA() == 0 && !v.isNA( 1 ), "RVector no NA initially" )
        v.setNA( 2, true )
        check( v.isNA( 2 ) && v.countNA() == 1, "RVector setNA" )
        check( v.at( 2 ) == 0.0f, "RVector NA reads 0" )
        check( v.sum() == 7.0f, "RVector sum skips NA" )
        v.setNA( 2, false )
        check( v.slice( 1, 2 ).length() == 2, "RVector slice" )
        check( v.diff().at( 0 ) == 1.0f && v.diff().length() == 3, "RVector diff" )
        List<string> names = List<string>()
        names.add( "a" )
        names.add( "b" )
        names.add( "c" )
        names.add( "d" )
        RData.RVector nv = RData.RVector.createNamed( SimRDataTest.nums(), names )
        check( nv.hasNames() && nv.nameAt( 2 ) == "c", "RVector names" )

        Console.println( "  [RData] RFactor: levels / counts / labels" )
        RData.RFactor f = RData.RFactor.fromStrings( SimRDataTest.cats() )
        check( f.length() == 5, "RFactor length" )
        check( f.levelCount() == 3, "RFactor distinct levels" )
        check( f.levelAt( 0 ) == "A" && f.levelAt( 2 ) == "C", "RFactor level order by first appearance" )
        check( f.codeAt( 0 ) == 0 && f.codeAt( 1 ) == 1, "RFactor codes" )
        check( f.labelAt( 4 ) == "B", "RFactor labelAt" )
        check( f.countOf( 0 ) == 2 && f.countOf( 2 ) == 1, "RFactor countOf" )
        check( f.counts().length() == 3, "RFactor counts vector" )
        check( f.levels().length() == 3, "RFactor levels copy" )

        Console.println( "  [RData] RTimeSeries: time / lag / diff / window" )
        RData.RTimeSeries ts = RData.RTimeSeries.fromList( SimRDataTest.nums(), 2020.0f, 4.0f )
        check( ts.length() == 4 && ts.at( 2 ) == 3.0f, "RTimeSeries values" )
        check( ts.start() == 2020.0f && ts.frequency() == 4.0f, "RTimeSeries start/frequency" )
        check( ts.timeAt( 0 ) == 2020.0f && ts.timeAt( 4 ) == 2021.0f, "RTimeSeries timeAt" )
        check( ts.lag( 1 ).length() == 4 && ts.lag( 1 ).at( 1 ) == 1.0f, "RTimeSeries lag" )
        check( ts.diff().length() == 3 && ts.diff().at( 0 ) == 1.0f, "RTimeSeries diff" )
        check( ts.window( 1, 2 ).length() == 2 && ts.window( 1, 2 ).start() == 2020.25f, "RTimeSeries window" )

        Console.println( "  [RData] RForecast: band / residuals" )
        List<Float32> mean = List<Float32>()
        mean.add( 2.0f )
        mean.add( 3.0f )
        mean.add( 4.0f )
        List<Float32> lower = List<Float32>()
        lower.add( 1.0f )
        lower.add( 1.5f )
        lower.add( 2.0f )
        List<Float32> upper = List<Float32>()
        upper.add( 3.0f )
        upper.add( 4.5f )
        upper.add( 6.0f )
        RData.RForecast fc = RData.RForecast.fromLists( mean, lower, upper )
        check( fc.count() == 3, "RForecast count" )
        check( fc.meanAt( 1 ) == 3.0f && fc.lowerAt( 1 ) == 1.5f, "RForecast point values" )
        check( fc.upperAt( 2 ) == 6.0f && fc.coverageWidth( 1 ) == 3.0f, "RForecast band width" )
        check( fc.meanValues().length() == 3 && fc.lowerValues().length() == 3, "RForecast vectors" )
        check( fc.residuals( ts ).length() == 3, "RForecast residuals length" )
        check( fc.residuals( ts ).at( 0 ) == -1.0f, "RForecast residual value" )

        Console.println( "  [RData] RTable: CSV text / columns / factor" )
        string csv = "city,sales,profit\n1,10,2.5\n2,20,3.0\n1,15,4.5\n"
        RData.RTable table = RData.RTable.fromCsvText( csv )
        check( table.rowCount() == 3 && table.columnCount() == 3, "RTable shape" )
        check( table.nameAt( 0 ) == "city" && table.nameAt( 2 ) == "profit", "RTable column names" )
        check( table.has( "sales" ) && !table.has( "missing" ), "RTable has" )
        check( table.columnIndex( "profit" ) == 2, "RTable columnIndex" )
        check( table.columnByName( "sales" ).length() == 3, "RTable numeric column" )
        check( table.columnByName( "sales" ).sum() == 45.0f, "RTable column sum" )
        check( table.stringAt( 0, 1 ) == "2", "RTable stringAt" )
        check( table.stringsOf( 0 ).length() == 3, "RTable stringsOf" )
        check( table.factorByName( "city" ).levelCount() == 2, "RTable factor levels" )
        check( table.factorByName( "city" ).counts().length() == 2, "RTable factor counts" )
        check( table.head( 2 ).rowCount() == 2, "RTable head" )
        check( table.columnByName( "nope" ) == null, "RTable missing column returns null" )

        Console.println( "  [RData] RTable r5: frame / matrix / cell edit / insert" )
        RData.RTable fr = RData.RTable.frame()
        check( fr.columnCount() == 0 && fr.rowCount() == 0, "frame starts empty" )
        List<Float32> fx = List<Float32>()
        fx.add( 1.0f )
        fx.add( 2.0f )
        fx.add( 3.0f )
        List<string> fg = List<string>()
        fg.add( "a" )
        fg.add( "b" )
        fr.addNumericColumn( "x", fx )
        fr.addFactorColumn( "g", fg )
        check( fr.rowCount() == 3 && fr.columnCount() == 2, "frame grows to longest column" )
        check( fr.cell( 2, 0 ) == 3.0f, "addNumericColumn full column" )
        check( fr.cell( 2, 1 ) == 0.0f, "short factor column reads 0 numerically" )
        check( fr.stringAt( 1, 2 ) == "", "short factor column pads empty text" )
        check( fr.has( "x" ) && fr.has( "g" ), "frame column names registered" )

        List<Float32> flat6 = List<Float32>()
        Int32 m6 = 0
        while m6 < 6
        {
            flat6.add( SystemConvertFloat32( m6 + 1 ) )
            m6 = m6 + 1
        }
        RData.RTable byRow = RData.RTable.matrix( flat6, 2, 3, true )
        check( byRow.rowCount() == 2 && byRow.columnCount() == 3, "matrix shape" )
        check( byRow.nameAt( 1 ) == "V2", "matrix default names" )
        check( byRow.cell( 0, 0 ) == 1.0f && byRow.cell( 0, 2 ) == 3.0f && byRow.cell( 1, 0 ) == 4.0f, "matrix byRow fill" )
        RData.RTable byCol = RData.RTable.matrix( flat6, 2, 3, false )
        check( byCol.cell( 1, 0 ) == 2.0f && byCol.cell( 0, 1 ) == 3.0f && byCol.cell( 1, 2 ) == 6.0f, "matrix byCol fill" )

        RData.RTable ce = RData.RTable.fromCsvText( "a,b,c\n1,2,3\n4,5,6\n" )
        ce.setCell( 0, 1, 12.5f )
        check( ce.cell( 0, 1 ) == 12.5f, "setCell numeric readback" )
        check( ce.cellStr( 0, 1 ) == SystemConvertString( 12.5f ), "setCell string readback self-consistent" )
        check( ce.columnByName( "b" ).at( 0 ) == 12.5f, "setCell refreshes column projection" )
        ce.setCellStr( 1, 2, "9" )
        check( ce.cell( 1, 2 ) == 9.0f && ce.cellStr( 1, 2 ) == "9", "setCellStr dual channel" )

        RData.RTable ir = RData.RTable.fromCsvText( "a,b,c\n1,2,3\n" )
        check( ir.insertCellRight( 0, 1, "X" ), "insertCellRight in-range ok" )
        check( ir.columnCount() == 3, "insertCellRight keeps column count" )
        check( ir.cellStr( 0, 0 ) == "1" && ir.cellStr( 0, 1 ) == "X" && ir.cellStr( 0, 2 ) == "2", "insertCellRight shifts right, drops tail" )
        check( !ir.insertCellRight( 5, 0, "z" ), "insertCellRight out-of-range rejected" )

        RData.RTable idn = RData.RTable.fromCsvText( "a,b\n1,2\n3,4\n5,6\n" )
        check( idn.insertCellDown( 0, 0, "9" ), "insertCellDown in-range ok" )
        check( idn.rowCount() == 3, "insertCellDown keeps row count" )
        check( idn.cellStr( 0, 0 ) == "9" && idn.cellStr( 1, 0 ) == "1" && idn.cellStr( 2, 0 ) == "3", "insertCellDown shifts down, drops tail" )
        check( idn.cellStr( 2, 1 ) == "6", "insertCellDown leaves other columns" )

        RData.RTable live = RData.RTable.fromCsvText( "city,sales,profit\n1,10,2.5\n2,20,3.0\n1,15,4.5\n" )
        Int32 liveSum = 0
        Int32 li = 0
        while li < 1000
        {
            liveSum = liveSum + live.stringAt( 2, 2 ).length
            li = li + 1
        }
        check( liveSum == 3000, "stringAt x1000 live-reference stable" )
        live.setCell( 0, 1, 99.0f )
        check( live.cell( 0, 1 ) == 99.0f && live.stringAt( 1, 0 ).length >= 2, "stringAt sees setCell writes" )

        string tricky = "name,note\nalice,\"hello, world\"\nbob,\"two words\"\n"
        RData.RTable t1 = RData.RTable.fromCsvText( tricky )
        check( t1.stringAt( 1, 0 ) == "hello, world", "csv quoted comma field" )
        string rtText = t1.toCsvText()
        RData.RTable t2 = RData.RTable.fromCsvText( rtText )
        check( t2.rowCount() == 2 && t2.stringAt( 1, 0 ) == "hello, world", "csv roundtrip preserves quoted field" )
        # 数值通道 roundtrip：纯数值列经 toCsvText → fromCsvText 后 cell 保真
        #（tricky 表全文本列，cell 走 NA 语义，不承担数值断言）
        RData.RTable nt1 = RData.RTable.fromCsvText( "v\n7.5\n" )
        RData.RTable nt2 = RData.RTable.fromCsvText( nt1.toCsvText() )
        check( nt2.cell( 0, 0 ) == 7.5f, "csv roundtrip numeric channel" )

        RData.RTable sv = RData.RTable.fromCsvText( "a,b\n1,2\n3,4\n" )
        check( sv.saveCsv( "tmp_sim_rdata_rt.csv" ), "saveCsv writes file" )
        RData.RTable sv2 = RData.RTable.fromCsvFile( "tmp_sim_rdata_rt.csv" )
        check( sv2.rowCount() == 2 && sv2.cell( 1, 0 ) == 3.0f && sv2.cell( 1, 1 ) == 4.0f, "saveCsv + fromCsvFile roundtrip" )
        SystemFileDelete( "tmp_sim_rdata_rt.csv" )

        Console.println( "  [RData] r5 CSV text exports: ofCsv / toCsvText / toLists" )
        RData.RVector oc = RData.RVector.ofCsv( "1,2,3.5" )
        check( oc.length() == 3 && oc.at( 2 ) == 3.5f, "RVector ofCsv" )
        RData.RVector ocNA = RData.RVector.create( SimRDataTest.nums() )
        ocNA.setNA( 1, true )
        check( RData.RVector.ofCsv( ocNA.toCsvText() ).length() == 4, "RVector toCsvText NA as empty field" )
        check( oc.head( 2 ).length() == 2 && oc.tail( 2 ).at( 0 ) == 2.0f, "RVector head/tail" )
        check( v.variance() > 1.66f && v.variance() < 1.68f, "RVector variance (n-1)" )
        check( v.sd() > 1.28f && v.sd() < 1.30f, "RVector sd" )
        check( v.median() == 2.5f, "RVector median" )

        RData.RFactor fc2 = RData.RFactor.ofCsv( "a,b,a" )
        check( fc2.length() == 3 && fc2.levelCount() == 2, "RFactor ofCsv" )
        check( fc2.asStrings()._getItem_( 1 ) == "b", "RFactor asStrings" )
        RData.RTable ft = fc2.table()
        check( ft.rowCount() == 2 && ft.nameAt( 0 ) == "level" && ft.nameAt( 1 ) == "count", "RFactor table columns" )
        check( ft.cell( 0, 1 ) == 2.0f && ft.cell( 1, 1 ) == 1.0f, "RFactor table counts" )
        check( SimRDataTest.indexOfSub( fc2.toCsvText(), "count" ) > 0, "RFactor toCsvText exports table" )

        check( SimRDataTest.indexOfSub( ts.toCsvText(), "value" ) == 0, "RTimeSeries toCsvText header" )
        List<Float32> tsOut = List<Float32>()
        ts.toLists( tsOut )
        check( tsOut.length == 4 && tsOut._getItem_( 2 ) == 3.0f, "RTimeSeries toLists" )

        check( SimRDataTest.indexOfSub( fc.toCsvText(), "mean,lower,upper" ) == 0, "RForecast toCsvText header" )
        List<Float32> fMean = List<Float32>()
        List<Float32> fLower = List<Float32>()
        List<Float32> fUpper = List<Float32>()
        fc.toLists( fMean, fLower, fUpper )
        check( fMean.length == 3 && fLower._getItem_( 1 ) == 1.5f && fUpper._getItem_( 2 ) == 6.0f, "RForecast toLists" )

        Console.println( "  [RData] RDataChart: mapping + RenderTexture" )
        DrawCanvas c1 = RDataChart.plotVector( v.values(), "vector" )
        check( c1.nonWhiteCount( 0, 0, 480, 320 ) > 50, "plotVector painted" )
        c1.free()

        List<Float32> countsF = List<Float32>()
        countsF.add( 2.0f )
        countsF.add( 2.0f )
        countsF.add( 1.0f )
        DrawCanvas c2 = RDataChart.barFactor( countsF, f.levels(), "factor" )
        check( c2.nonWhiteCount( 0, 0, 480, 320 ) > 50, "barFactor painted" )
        c2.free()

        DrawCanvas c3 = RDataChart.plotSeries( v.values(), 2020.0f, 4.0f, "series" )
        check( c3.nonWhiteCount( 0, 0, 480, 320 ) > 50, "plotSeries painted" )
        c3.free()

        List<Float32> salesVals = SimRDataTest.nums()
        DrawCanvas c4 = RDataChart.plotCsvColumn( salesVals, "sales", "csv" )
        check( c4.nonWhiteCount( 0, 0, 480, 320 ) > 50, "plotCsvColumn painted" )
        List<Float32> nullVals = null
        DrawCanvas c4b = RDataChart.plotCsvColumn( nullVals, "nope", "blank" )
        check( c4b.nonWhiteCount( 0, 0, 480, 320 ) > 0, "plotCsvColumn null guard paints message" )
        c4.free()
        c4b.free()

        DrawCanvas c5 = RDataChart.plotForecast( mean, lower, upper, "forecast" )
        Int32 fcHits = c5.nonWhiteCount( 0, 0, 560, 360 )
        check( fcHits > 200, "plotForecast band + lines painted (got " + fcHits + ")" )
        var tex = c5.toTexture()
        check( c5.isReady(), "canvas survives toTexture() (GPU texture created)" )
        c5.free()

        Console.println( "SimRDataTest PASS=" + passCount() + " FAIL=" + failCount() )
    }
}
