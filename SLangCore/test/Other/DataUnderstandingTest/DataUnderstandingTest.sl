# =========================================================================
# DataUnderstandingTest —— 菜鸟教程《数据理解》用例（SLang 版）
# https://www.runoob.com/ml/ml-data-understanding.html
#
# 三步：
#   步骤一 加载与概览：CSV 加载 / head / info / shape
#   步骤二 质量检查：isnull / 缺失比例 / describe / 异常值线索
#   步骤三 分布与关系：直方图 / 箱线图 / 散点图 / 类别分布 / 相关性矩阵
#
# 数据：Resources/iris.csv（150 行，4 数值特征 + 1 类别标签）
# 图表：out/ 下 4 张 PNG，终端同步打印 ASCII 预览。
# 协议：[PASS]/[FAIL] 逐条输出，[SKIP] 表示当前引擎尚未提供同名 API。
# =========================================================================

import Std;
import Math;
import SimGameEngine;

public class DataUnderstandingTest
{
    static Int32 s_pass = 0
    static Int32 s_fail = 0

    static void check( string name, bool ok )
    {
        if ok
        {
            Console.println( "[PASS] " + name )
            s_pass = s_pass + 1
        }
        else
        {
            Console.println( "[FAIL] " + name )
            s_fail = s_fail + 1
        }
    }

    static void skip( string name, string why )
    {
        Console.println( "[SKIP] " + name + " -- " + why )
    }

    # 当前 VM 下外部模块调用 Stats/MathStatsF 链会崩溃或返回空值，
    # 描述统计在本工程内直算；绘图仍复用引擎 StatsPlot.Plot 工厂。
    static Float32 localMin( List<Float32> v )
    {
        if v == null || v.length == 0 { ret 0.0f }
        Float32 m = v._getItem_( 0 )
        Int32 i = 1
        while i < v.length
        {
            Float32 x = v._getItem_( i )
            if x < m { m = x }
            i = i + 1
        }
        ret m
    }

    static Float32 localMax( List<Float32> v )
    {
        if v == null || v.length == 0 { ret 0.0f }
        Float32 m = v._getItem_( 0 )
        Int32 i = 1
        while i < v.length
        {
            Float32 x = v._getItem_( i )
            if x > m { m = x }
            i = i + 1
        }
        ret m
    }

    static Float32 localMean( List<Float32> v )
    {
        if v == null || v.length == 0 { ret 0.0f }
        Float32 acc = 0.0f
        Int32 i = 0
        while i < v.length
        {
            acc = acc + v._getItem_( i )
            i = i + 1
        }
        ret acc / SystemConvertFloat32( v.length )
    }

    static List<Float32> sortedCopy( List<Float32> v )
    {
        List<Float32> s = List<Float32>()
        if v == null { ret s }
        Int32 i = 0
        while i < v.length
        {
            Float32 x = v._getItem_( i )
            Int32 pos = 0
            while pos < s.length && s._getItem_( pos ) <= x
            {
                pos = pos + 1
            }
            s.insert( pos, x )
            i = i + 1
        }
        ret s
    }

    static Float32 localQuantile( List<Float32> v, Float32 p )
    {
        List<Float32> s = sortedCopy( v )
        Int32 n = s.length
        if n == 0 { ret 0.0f }
        if n == 1 { ret s._getItem_( 0 ) }
        Float32 h = SystemConvertFloat32( n - 1 ) * p
        Int32 lo = h as Int32
        if lo >= n - 1 { ret s._getItem_( n - 1 ) }
        Float32 f = h - SystemConvertFloat32( lo )
        ret s._getItem_( lo ) + f * ( s._getItem_( lo + 1 ) - s._getItem_( lo ) )
    }

    static Float32 localSd( List<Float32> v )
    {
        Int32 n = 0
        if v != null { n = v.length }
        if n < 2 { ret 0.0f }
        Float32 mean = localMean( v )
        Float32 acc = 0.0f
        Int32 i = 0
        while i < n
        {
            Float32 d = v._getItem_( i ) - mean
            acc = acc + d * d
            i = i + 1
        }
        ret Mathf.sqrt( acc / SystemConvertFloat32( n - 1 ) )
    }

    static Float32 localCov( List<Float32> x, List<Float32> y )
    {
        if x == null || y == null || x.length < 2 { ret 0.0f }
        Int32 n = x.length
        if y.length < n { n = y.length }
        if n < 2 { ret 0.0f }
        Float32 mx = localMean( x )
        Float32 my = localMean( y )
        Float32 acc = 0.0f
        Int32 i = 0
        while i < n
        {
            acc = acc + ( x._getItem_( i ) - mx ) * ( y._getItem_( i ) - my )
            i = i + 1
        }
        ret acc / SystemConvertFloat32( n - 1 )
    }

    static Float32 corr( List<Float32> x, List<Float32> y )
    {
        ret localCov( x, y ) / ( localSd( x ) * localSd( y ) )
    }

    # CSV 数值列直取：外部模块调用 DataFrame 的实例方法返回值不可用，
    # 因此统计与绘图全部基于 Text.Csv 已解析好的列，不重复读文件。
    static List<Float32> csvFloats( Text.Csv csv, string name )
    {
        List<Float32> col = List<Float32>()
        Int32 r = 0
        while r < csv.rowCount
        {
            col.add( SystemConvertFloat32( csv.getFloatByName( r, name, 0.0d ) ) )
            r = r + 1
        }
        ret col
    }

    # slang <工程目录> 时 cwd=Other；slang run 且 cwd=工程目录时走第二个候选。
    static string findIris()
    {
        if File.exists( "DataUnderstandingTest/Resources/iris.csv" )
        {
            ret "DataUnderstandingTest/Resources/iris.csv"
        }
        if File.exists( "Resources/iris.csv" )
        {
            ret "Resources/iris.csv"
        }
        ret ""
    }

    static bool inked( StatsPlot.PlotCanvas c )
    {
        List<Int32> tops = StatsPlot.PlotIo.heightProfile( c, 8 )
        Int32 i = 0
        while i < tops.length
        {
            Int32 top = tops._getItem_( i )
            if top < c.height() { ret true }
            i = i + 1
        }
        ret false
    }

    # ── 步骤一：加载与概览 ───────────────────────────────────
    static void step1( Text.Csv csv )
    {
        Console.println( "===== 步骤一：加载与概览 =====" )

        check( "read_csv: 文件加载成功", csv != null && csv.rowCount == 150 && csv.columnCount == 5 )
        check( "read_csv: 表头 5 列",
               csv.getColumnName( 0 ) == "sepal_length" &&
               csv.getColumnName( 1 ) == "sepal_width" &&
               csv.getColumnName( 2 ) == "petal_length" &&
               csv.getColumnName( 3 ) == "petal_width" &&
               csv.getColumnName( 4 ) == "species" )
        check( "首行数值与标签",
               Mathf.approximately(SystemConvertFloat32( csv.getFloat( 0, 0, 0.0d ) ), 5.1f, 0.001f ) &&
               csv.getStrByName( 0, "species", "" ) == "setosa" )

        string pv = csv.preview( 5 )
        check( "head(): preview(5) 返回前 5 行文本", pv != null && pv.length > 20 )
        Console.println( pv )

        check( "shape(): 150 条样本、5 个字段", csv.rowCount == 150 && csv.columnCount == 5 )
        List<Float32> hSl = csvFloats( csv, "sepal_length" )
        check( "head(5): 首行 sepal_length=5.1",
               hSl.length >= 5 && Mathf.approximately( hSl._getItem_( 0 ), 5.1f, 0.001f ) )

        skip( "df.info(): 数据体检报告", "引擎无 DataFrame.info()，改用等价检查" )
        List<Float32> infoPl = csvFloats( csv, "petal_length" )
        check( "info 等价: 列名/尺寸/数值列可解析",
               csv.columnCount == 5 &&
               infoPl.length == 150 &&
               Mathf.approximately( infoPl._getItem_( 149 ), 5.1f, 0.001f ) )
    }

    # ── 步骤二：质量检查 ─────────────────────────────────────
    static void step2( Text.Csv csv )
    {
        Console.println( "===== 步骤二：质量检查 =====" )

        List<Float32> sl = csvFloats( csv, "sepal_length" )

        # df.isnull().sum()：逐单元格检查空值
        Int32 missing = 0
        Int32 r = 0
        while r < csv.rowCount
        {
            Int32 c = 0
            while c < csv.columnCount
            {
                Object cell = csv.getValue( r, c )
                if cell == null { missing = missing + 1 }
                c = c + 1
            }
            r = r + 1
        }
        check( "isnull().sum(): 全表 0 个缺失值", missing == 0 )

        Float64 ratio = SystemConvertFloat64( missing ) / SystemConvertFloat64( csv.rowCount ) * 100.0d
        check( "缺失比例 = 0%", Mathd.approximately( ratio, 0.0d, 0.0001d ) )

        List<Float32> probe = List<Float32>(){ 1.0f, 2.0f, 3.0f };
        RData.RVector rv = RData.RVector.create( probe )
        rv.setNA( 1, true )
        check( "缺失判定: RVector.isNA/countNA", rv.isNA( 1 ) && rv.countNA() == 1 )

        # df.describe()：本工程 CSV 列直算（跨模块 Stats 链不可用）
        check( "describe: count=150", sl.length == 150 )
        check( "describe: min=4.3", Mathf.approximately( localMin( sl ), 4.3f, 0.05f ) )
        check( "describe: 25%=5.1", Mathf.approximately( localQuantile( sl, 0.25f ), 5.1f, 0.05f ) )
        check( "describe: 50%=5.8", Mathf.approximately( localQuantile( sl, 0.5f ), 5.8f, 0.05f ) )
        check( "describe: mean=5.843", Mathf.approximately( localMean( sl ), 5.843f, 0.02f ) )
        check( "describe: 75%=6.4", Mathf.approximately( localQuantile( sl, 0.75f ), 6.4f, 0.05f ) )
        check( "describe: max=7.9", Mathf.approximately( localMax( sl ), 7.9f, 0.05f ) )
        check( "describe: std=0.825", Mathf.approximately( localSd( sl ), 0.825f, 0.02f ) )
        skip( "DataFrame.summary()", "跨模块实例方法返回值不可用，已用 CSV 列直算六项统计替代" )
        check( "summary 等价: 六项统计与直算一致",
               Mathf.approximately( localMin( sl ), 4.3f, 0.05f ) &&
               Mathf.approximately( localQuantile( sl, 0.25f ), 5.1f, 0.05f ) &&
               Mathf.approximately( localQuantile( sl, 0.5f ), 5.8f, 0.05f ) &&
               Mathf.approximately( localMean( sl ), 5.843f, 0.02f ) &&
               Mathf.approximately( localQuantile( sl, 0.75f ), 6.4f, 0.05f ) &&
               Mathf.approximately( localMax( sl ), 7.9f, 0.05f ) )

        check( "异常值线索: min/max 均在 0~10 之间",
               localMin( sl ) > 0.0f && localMax( sl ) < 10.0f )

        # 类别分布（species 是文本列）
        Int32 nSetosa = 0
        Int32 nVersicolor = 0
        Int32 nVirginica = 0
        Float64 sumSetosa = 0.0d
        Float64 sumVersicolor = 0.0d
        Float64 sumVirginica = 0.0d
        r = 0
        while r < csv.rowCount
        {
            string sp = csv.getStrByName( r, "species", "" )
            Float64 pl = csv.getFloatByName( r, "petal_length", 0.0d )
            if sp == "setosa"
            {
                nSetosa = nSetosa + 1
                sumSetosa = sumSetosa + pl
            }
            elif sp == "versicolor"
            {
                nVersicolor = nVersicolor + 1
                sumVersicolor = sumVersicolor + pl
            }
            elif sp == "virginica"
            {
                nVirginica = nVirginica + 1
                sumVirginica = sumVirginica + pl
            }
            r = r + 1
        }
        check( "类别分布: 各品种 50 条", nSetosa == 50 && nVersicolor == 50 && nVirginica == 50 )
        Float64 mSetosa = sumSetosa / SystemConvertFloat64( nSetosa )
        Float64 mVersicolor = sumVersicolor / SystemConvertFloat64( nVersicolor )
        Float64 mVirginica = sumVirginica / SystemConvertFloat64( nVirginica )
        check( "数据洞察: 花瓣长度按品种明显分层",
               Mathd.approximately( mSetosa, 1.46d, 0.05d ) &&
               Mathd.approximately( mVersicolor, 4.26d, 0.05d ) &&
               Mathd.approximately( mVirginica, 5.55d, 0.05d ) )
        Console.println( "petal_length 均值: setosa=" + mSetosa.toString()
                         + " versicolor=" + mVersicolor.toString()
                         + " virginica=" + mVirginica.toString() )
    }

    # 单组箱线：直接在画布上画须/箱/中位数，绕开跨模块 PlotData 链。
    static void drawBox( StatsPlot.PlotCanvas c, Int32 cx, List<Float32> v,
                         Float32 ylo, Float32 yhi, Int32 bottom, Int32 ph,
                         string name, Int32 black, Int32 blue, Int32 red )
    {
        Float32 span = yhi - ylo
        if span <= 0.0f { span = 1.0f }
        Float32 fMin = ( localMin( v ) - ylo ) * ph / span
        Float32 fMax = ( localMax( v ) - ylo ) * ph / span
        Float32 fQ1 = ( localQuantile( v, 0.25f ) - ylo ) * ph / span
        Float32 fQ3 = ( localQuantile( v, 0.75f ) - ylo ) * ph / span
        Float32 fMed = ( localQuantile( v, 0.5f ) - ylo ) * ph / span
        Int32 yMin = ( bottom - fMin ) as Int32
        Int32 yMax = ( bottom - fMax ) as Int32
        Int32 yQ1 = ( bottom - fQ1 ) as Int32
        Int32 yQ3 = ( bottom - fQ3 ) as Int32
        Int32 yMed = ( bottom - fMed ) as Int32
        c.line( cx, yMin, cx, yMax, black )
        c.line( cx - 12, yMin, cx + 12, yMin, black )
        c.line( cx - 12, yMax, cx + 12, yMax, black )
        c.rect( cx - 24, yQ3, 48, yQ1 - yQ3, blue )
        c.line( cx - 24, yMed, cx + 24, yMed, red )
        c.text( cx - 24, bottom + 18, name, black )
    }

    # ── 步骤三：分布与关系可视化 ────────────────────────────
    static void step3( Text.Csv csv, string outDir )
    {
        Console.println( "===== 步骤三：分布与关系可视化 =====" )

        List<Float32> sl = csvFloats( csv, "sepal_length" )
        List<Float32> sw = csvFloats( csv, "sepal_width" )
        List<Float32> pl = csvFloats( csv, "petal_length" )
        List<Float32> pw = csvFloats( csv, "petal_width" )

        Int32 left = 60
        Int32 top = 40
        Int32 right = 700
        Int32 bottom = 430
        Int32 pwPx = right - left
        Int32 phPx = bottom - top
        Int32 black = DrawTypes.black()
        Int32 blue = DrawTypes.rgb( 70, 110, 200 )
        Int32 red = DrawTypes.rgb( 210, 50, 50 )
        Int32 i = 0

        # 1. 直方图：CSV 列本地分箱 + 画布柱状绘制
        StatsPlot.PlotCanvas hist = StatsPlot.Plot.blank()
        hist.line( left, top, left, bottom, black )
        hist.line( left, bottom, right, bottom, black )
        Float32 lo = localMin( sl )
        Float32 hi = localMax( sl )
        if hi <= lo { hi = lo + 1.0f }
        Int32 bins = 20
        List<Int32> binCounts = List<Int32>()
        i = 0
        while i < bins { binCounts.add( 0 ); i = i + 1 }
        i = 0
        while i < sl.length
        {
            Int32 bi = ( ( sl._getItem_( i ) - lo ) * bins / ( hi - lo ) ) as Int32
            if bi < 0 { bi = 0 }
            if bi >= bins { bi = bins - 1 }
            binCounts._setItem_( bi, binCounts._getItem_( bi ) + 1 )
            i = i + 1
        }
        Int32 maxBin = 1
        i = 0
        while i < bins
        {
            if binCounts._getItem_( i ) > maxBin { maxBin = binCounts._getItem_( i ) }
            i = i + 1
        }
        Int32 bw = pwPx / bins
        i = 0
        while i < bins
        {
            Int32 bh = binCounts._getItem_( i ) * phPx / maxBin
            hist.fillRect( left + i * bw + 1, bottom - bh, bw - 2, bh, blue )
            i = i + 1
        }
        hist.text( left, 20, "sepal_length distribution", black )
        check( "直方图: 720x480 画布且有着墨像素",
               hist != null && hist.width() == 720 && hist.height() == 480 && inked( hist ) )
        Console.println( "----- sepal_length 直方图预览 -----" )
        Console.println( StatsPlot.PlotIo.ascii( hist ) )
        string histPath = outDir + "/sepal_length_hist.png"
        check( "直方图 PNG 落盘", plt.savefigCanvas( hist, histPath ) && File.exists( histPath ) )

        # 2. 箱线图：四特征本地五数 + 手绘箱体
        StatsPlot.PlotCanvas box = StatsPlot.Plot.blank()
        box.line( left, top, left, bottom, black )
        box.line( left, bottom, right, bottom, black )
        Float32 ylo = localMin( sl )
        Float32 yhi = localMax( sl )
        Float32 tMin = localMin( sw )
        Float32 tMax = localMax( sw )
        if tMin < ylo { ylo = tMin }
        if tMax > yhi { yhi = tMax }
        tMin = localMin( pl ); tMax = localMax( pl )
        if tMin < ylo { ylo = tMin }
        if tMax > yhi { yhi = tMax }
        tMin = localMin( pw ); tMax = localMax( pw )
        if tMin < ylo { ylo = tMin }
        if tMax > yhi { yhi = tMax }
        drawBox( box, 150, sl, ylo, yhi, bottom, phPx, "sepal_length", black, blue, red )
        drawBox( box, 330, sw, ylo, yhi, bottom, phPx, "sepal_width", black, blue, red )
        drawBox( box, 510, pl, ylo, yhi, bottom, phPx, "petal_length", black, blue, red )
        drawBox( box, 660, pw, ylo, yhi, bottom, phPx, "petal_width", black, blue, red )
        box.text( left, 20, "boxplot of 4 features", black )
        check( "箱线图: 4 组数据渲染成功",
               box != null && box.width() == 720 && box.height() == 480 && inked( box ) )
        Console.println( "----- 四特征箱线图预览 -----" )
        Console.println( StatsPlot.PlotIo.ascii( box ) )
        string boxPath = outDir + "/feature_boxplot.png"
        check( "箱线图 PNG 落盘", plt.savefigCanvas( box, boxPath ) && File.exists( boxPath ) )

        # 3. 散点图：手绘点 + 本地最小二乘拟合线
        StatsPlot.PlotCanvas scatter = StatsPlot.Plot.blank()
        scatter.line( left, top, left, bottom, black )
        scatter.line( left, bottom, right, bottom, black )
        Float32 xlo = localMin( pl )
        Float32 xhi = localMax( pl )
        Float32 yloS = localMin( pw )
        Float32 yhiS = localMax( pw )
        if xhi <= xlo { xhi = xlo + 1.0f }
        if yhiS <= yloS { yhiS = yloS + 1.0f }
        i = 0
        while i < pl.length
        {
            Float32 pxf = left + ( pl._getItem_( i ) - xlo ) * pwPx / ( xhi - xlo )
            Float32 pyf = bottom - ( pw._getItem_( i ) - yloS ) * phPx / ( yhiS - yloS )
            Int32 px = pxf as Int32
            Int32 py = pyf as Int32
            scatter.fillRect( px, py, 4, 4, blue )
            i = i + 1
        }
        Float32 varX = localSd( pl ) * localSd( pl )
        if varX > 0.0f
        {
            Float32 slope = localCov( pl, pw ) / varX
            Float32 intercept = localMean( pw ) - slope * localMean( pl )
            Int32 fx0 = left
            Int32 fx1 = right
            Int32 fy0 = ( bottom - ( slope * xlo + intercept - yloS ) * phPx / ( yhiS - yloS ) ) as Int32
            Int32 fy1 = ( bottom - ( slope * xhi + intercept - yloS ) * phPx / ( yhiS - yloS ) ) as Int32
            scatter.line( fx0, fy0, fx1, fy1, red )
        }
        scatter.text( left, 20, "petal_length vs petal_width", black )
        check( "散点图: 花瓣长宽关系渲染成功",
               scatter != null && scatter.width() == 720 && scatter.height() == 480 && inked( scatter ) )
        Console.println( "----- petal_length vs petal_width 散点图预览 -----" )
        Console.println( StatsPlot.PlotIo.ascii( scatter ) )
        string scatterPath = outDir + "/petal_scatter.png"
        check( "散点图 PNG 落盘", plt.savefigCanvas( scatter, scatterPath ) && File.exists( scatterPath ) )

        # 4. 类别分布柱状图
        List<Float32> counts = List<Float32>()
        List<string> species = List<string>()
        counts.add( 0.0f ); species.add( "setosa" )
        counts.add( 0.0f ); species.add( "versicolor" )
        counts.add( 0.0f ); species.add( "virginica" )
        i = 0
        while i < csv.rowCount
        {
            string sp = csv.getStrByName( i, "species", "" )
            if sp == "setosa"
            {
                counts._setItem_( 0, counts._getItem_( 0 ) + 1.0f )
            }
            elif sp == "versicolor"
            {
                counts._setItem_( 1, counts._getItem_( 1 ) + 1.0f )
            }
            elif sp == "virginica"
            {
                counts._setItem_( 2, counts._getItem_( 2 ) + 1.0f )
            }
            i = i + 1
        }
        StatsPlot.PlotCanvas bars = StatsPlot.Plot.blank()
        bars.line( left, top, left, bottom, black )
        bars.line( left, bottom, right, bottom, black )
        Float32 maxCount = localMax( counts )
        if maxCount <= 0.0f { maxCount = 1.0f }
        i = 0
        while i < counts.length
        {
            Int32 bh = ( counts._getItem_( i ) * phPx / maxCount ) as Int32
            Int32 bx = left + 80 + i * 200
            bars.fillRect( bx, bottom - bh, 110, bh, blue )
            bars.text( bx, bottom + 18, species._getItem_( i ), black )
            i = i + 1
        }
        bars.text( left, 20, "species counts", black )
        check( "类别分布柱状图: 3 类渲染成功",
               bars != null && bars.width() == 720 && bars.height() == 480 && inked( bars ) )
        Console.println( "----- 类别分布柱状图预览 -----" )
        Console.println( StatsPlot.PlotIo.ascii( bars ) )
        string barPath = outDir + "/species_counts.png"
        check( "类别柱状图 PNG 落盘", plt.savefigCanvas( bars, barPath ) && File.exists( barPath ) )

        # 5. 相关性：本地协方差 / 标准差矩阵
        Float32 rPLPW = corr( pl, pw )
        Float32 rPLSL = corr( pl, sl )
        Float32 rPWSL = corr( pw, sl )
        Float32 rSLSW = corr( sl, sw )
        Float32 rPLSW = corr( pl, sw )
        Float32 rPWSW = corr( pw, sw )
        check( "相关性: petal_length~petal_width > 0.96", rPLPW > 0.96f && rPLPW < 0.98f )
        check( "相关性: petal_length~sepal_length 正相关", rPLSL > 0.8f )
        check( "相关性: sepal_width~petal_length 负相关", rPLSW < 0.0f )
        Int32 strong = 0
        if Mathf.abs( rPLPW ) > 0.96f { strong = strong + 1 }
        if Mathf.abs( rPLSL ) > 0.96f { strong = strong + 1 }
        if Mathf.abs( rPWSL ) > 0.96f { strong = strong + 1 }
        if Mathf.abs( rSLSW ) > 0.96f { strong = strong + 1 }
        if Mathf.abs( rPLSW ) > 0.96f { strong = strong + 1 }
        if Mathf.abs( rPWSW ) > 0.96f { strong = strong + 1 }
        check( "相关性矩阵: 仅 1 对强相关（信息冗余线索）", strong == 1 )

        skip( "散点图矩阵 pairplot", "引擎无 pairplot；已用逐对统计与单张散点图替代" )
        skip( "相关性热力图 heatmap", "引擎无 heatmap（doc/25 列为 v2 规划）；已用 corr 数值矩阵替代" )
    }

    public static void fun()
    {
        Console.println( "===== DataUnderstandingTest: iris.csv 数据理解 =====" )
        string path = findIris()
        check( "测试资源 iris.csv 可定位", path != "" )
        if path == ""
        {
            Console.println( "===== DataUnderstandingTest end PASS=" + s_pass.toString()
                             + " FAIL=" + s_fail.toString() + " =====" )
            ret
        }

        # 只读一次文件、只解析一次 CSV；后续步骤直接复用 csv 列。
        var csv = Text.Csv.load( path )
        check( "iris.csv 加载为 Text.Csv", csv != null )
        if csv == null
        {
            Console.println( "===== DataUnderstandingTest end PASS=" + s_pass.toString()
                             + " FAIL=" + s_fail.toString() + " =====" )
            ret
        }

        string outDir = "out"
        if File.exists( "DataUnderstandingTest/Resources/iris.csv" )
        {
            outDir = "DataUnderstandingTest/out"
        }
        IO.Directory.createDirectory( outDir )

        step1( csv )
        step2( csv )
        step3( csv, outDir )

        Console.println( "----- 数据调查报告（页面产出）-----" )
        Console.println( "概览: 150 条样本 / 4 数值特征 + 1 类别标签；无缺失值" )
        Console.println( "质量: 数值特征 min/max 均在合理范围；std(sepal_length)=0.825" )
        Console.println( "洞察: petal_length 与 petal_width 相关系数 > 0.96，存在信息冗余线索" )
        Console.println( "图表: " + outDir + "/sepal_length_hist.png, feature_boxplot.png, petal_scatter.png, species_counts.png" )
        Console.println( "===== DataUnderstandingTest end PASS=" + s_pass.toString()
                         + " FAIL=" + s_fail.toString() + " =====" )
    }
}
