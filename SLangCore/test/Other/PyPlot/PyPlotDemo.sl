# =========================================================================
# PyPlotDemo.sl —— 对标 Runoob Matplotlib Pyplot 的七种示例
# 运行：slang <本工程目录>
# 产物：out/ 下七张 PNG；终端同时打印每张图的 ASCII 预览
# =========================================================================

import Std;
import Math;
import SimGameEngine;

class PyPlotDemo
{
    # 1. 基础折线：两点连成一线（Runoob 第 1 例）
    static void demoLine()
    {
        plt.figure()
        List<Float32> xs = List<Float32>()
        List<Float32> ys = List<Float32>()
        Int32 i = 0
        while i <= 6
        {
            xs.add( SystemConvertFloat32( i ) )
            ys.add( SystemConvertFloat32( i * 16 ) )
            i = i + 1
        }
        plt.plot( xs, ys )
        plt.title( "BASIC LINE" )
        plt.xlabel( "X AXIS" )
        plt.ylabel( "Y AXIS" )
        plt.grid( true )
        bool ok = plt.savefig( "out/line.png" )
        Console.println( "[line] savefig -> " + ok.toString() )
        plt.show()
    }

    # 2. 双系列叠加：sin / cos 两条曲线（Runoob 第 5 例）
    static void demoOverlay()
    {
        plt.figure()
        List<Float32> xs = List<Float32>()
        List<Float32> sinY = List<Float32>()
        List<Float32> cosY = List<Float32>()
        Float32 x = 0.0f
        while x <= 6.28318f
        {
            xs.add( x )
            sinY.add( Mathf.sin( x ) )
            cosY.add( Mathf.cos( x ) )
            x = x + 0.2f
        }
        plt.plot( xs, sinY, "SIN" )
        plt.plot( xs, cosY, "COS" )
        plt.title( "SIN / COS" )
        plt.xlabel( "X" )
        plt.ylabel( "Y" )
        plt.legend( true )
        plt.grid( true )
        bool ok = plt.savefig( "out/sin_cos.png" )
        Console.println( "[sin_cos] savefig -> " + ok.toString() )
        plt.show()
    }

    # 3. 柱状图（Runoob Bar 章节）
    static void demoBar()
    {
        plt.figure()
        List<string> labels = List<string>()
        labels.add( "A" )
        labels.add( "B" )
        labels.add( "C" )
        labels.add( "D" )
        List<Float32> vals = List<Float32>()
        vals.add( 12.0f )
        vals.add( 19.0f )
        vals.add( 3.0f )
        vals.add( 8.0f )
        plt.bar( labels, vals )
        plt.title( "BAR CHART" )
        plt.ylabel( "VALUE" )
        bool ok = plt.savefig( "out/bar.png" )
        Console.println( "[bar] savefig -> " + ok.toString() )
        plt.show()
    }

    # 4. 散点图（Runoob Scatter 章节，两组点）
    static void demoScatter()
    {
        plt.figure()
        List<Float32> x1 = List<Float32>()
        List<Float32> y1 = List<Float32>()
        List<Float32> x2 = List<Float32>()
        List<Float32> y2 = List<Float32>()

        x1.add( 1.0f ); y1.add( 2.0f )
        x1.add( 2.0f ); y1.add( 3.0f )
        x1.add( 3.0f ); y1.add( 1.5f )
        x1.add( 4.0f ); y1.add( 4.0f )
        x1.add( 5.0f ); y1.add( 3.5f )

        x2.add( 2.0f ); y2.add( 6.0f )
        x2.add( 3.0f ); y2.add( 7.0f )
        x2.add( 4.0f ); y2.add( 5.5f )
        x2.add( 5.0f ); y2.add( 8.0f )
        x2.add( 6.0f ); y2.add( 6.5f )

        plt.scatter( x1, y1, "GROUP A" )
        plt.scatter( x2, y2, "GROUP B" )
        plt.title( "SCATTER CHART" )
        plt.legend( true )
        plt.grid( true )
        bool ok = plt.savefig( "out/scatter.png" )
        Console.println( "[scatter] savefig -> " + ok.toString() )
        plt.show()
    }

    # 5. 直方图（Runoob Histogram 章节）
    static void demoHist()
    {
        plt.figure()
        List<Float32> v = List<Float32>()
        v.add( 12.0f ); v.add( 15.0f ); v.add( 14.0f ); v.add( 17.0f ); v.add( 19.0f )
        v.add( 13.0f ); v.add( 16.0f ); v.add( 18.0f ); v.add( 14.0f ); v.add( 15.0f )
        v.add( 20.0f ); v.add( 11.0f ); v.add( 15.0f ); v.add( 16.0f ); v.add( 14.0f )
        v.add( 18.0f ); v.add( 19.0f ); v.add( 13.0f ); v.add( 17.0f ); v.add( 15.0f )
        v.add( 22.0f ); v.add( 14.0f ); v.add( 16.0f ); v.add( 15.0f ); v.add( 18.0f )
        plt.hist( v, 10 )
        plt.title( "HISTOGRAM" )
        plt.xlabel( "VALUE" )
        plt.ylabel( "COUNT" )
        bool ok = plt.savefig( "out/hist.png" )
        Console.println( "[hist] savefig -> " + ok.toString() )
        plt.show()
    }

    # 6. 直方图全参数（Runoob Hist 章节：range/density/cumulative/histtype/rwidth/color/label）
    static void demoHistParams()
    {
        plt.figure()
        List<Float32> v = List<Float32>()
        v.add( 10.0f ); v.add( 11.0f ); v.add( 12.0f ); v.add( 12.0f ); v.add( 13.0f )
        v.add( 14.0f ); v.add( 15.0f ); v.add( 16.0f ); v.add( 16.0f ); v.add( 18.0f )
        StatsPlot.HistParams p = plt.histParams()
        p.setBins( 6 )
        p.setRange( 10.0f, 17.0f )
        p.setDensity( true )
        p.setCumulative( true )
        p.setHistType( DrawTypes.HIST_STEPFILLED )
        p.setAlign( DrawTypes.HIST_ALIGN_LEFT )
        p.setRwidth( 0.8f )
        p.setColor( DrawTypes.rgb( 31, 119, 180 ) )
        p.setLabel( "CDF" )
        p.setAlpha( 0.8f )
        plt.hist( v, p )
        plt.title( "HIST PARAMETERS" )
        plt.xlabel( "VALUE" )
        plt.ylabel( "CDF" )
        plt.legend( true )
        plt.grid( true )
        bool ok = plt.savefig( "out/hist_params.png" )
        Console.println( "[hist params] savefig -> " + ok.toString() )
        plt.show()
    }

    # 7. 饼图（Runoob Pie 章节，独立面板）
    static void demoPie()
    {
        plt.figure()
        List<Float32> vals = List<Float32>()
        vals.add( 10.0f )
        vals.add( 20.0f )
        vals.add( 30.0f )
        vals.add( 40.0f )
        List<string> labels = List<string>()
        labels.add( "A" )
        labels.add( "B" )
        labels.add( "C" )
        labels.add( "D" )
        plt.pie( vals, labels )
        plt.title( "PIE CHART" )
        bool ok = plt.savefig( "out/pie.png" )
        Console.println( "[pie] savefig -> " + ok.toString() )
        plt.show()
    }

    static void fun()
    {
        IO.Directory.createDirectory( "out" )
        PyPlotDemo.demoLine()
        PyPlotDemo.demoOverlay()
        PyPlotDemo.demoBar()
        PyPlotDemo.demoScatter()
        PyPlotDemo.demoHist()
        PyPlotDemo.demoHistParams()
        PyPlotDemo.demoPie()
        Console.println( "===== PyPlotDemo done =====" )
    }
}
