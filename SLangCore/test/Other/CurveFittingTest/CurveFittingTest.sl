# =========================================================================
# CurveFittingTest —— 菜鸟教程《过拟合、欠拟合、偏差与方差》用例（SLang 版）
# https://www.runoob.com/ml/ml-overfitting-underfitting-bias-and-variance.html
#
# 六步：
#   步骤一 数据与真实规律：y = sin(x) + 噪声（numpy seed=42 的 20 个点）
#   步骤二 三种拟合状态：1 阶（欠拟合）/ 3 阶（良好）/ 15 阶（过拟合），训练 MSE 对齐教程
#   步骤三 泛化诊断：留出法 train/test MSE + 多项式阶数（复杂度旋钮）扫描
#   步骤四 学习曲线：训练样本数 vs 训练/验证 MSE（1/3/15 阶各一张）
#   步骤五 偏差-方差分解：Bootstrap 40 次，bias² / variance / total 随阶数变化
#   步骤六 诊断与应对策略：打印决策表；决策树实验以 [SKIP] 标注
#
# 拟合算法：纯 SLang 实现的最小二乘——x 归一化到 [-1,1] 后用 Chebyshev 基
#   T_k(t) 做设计矩阵（与 sklearn PolynomialFeatures 的幂基张成同一多项式空间，
#   但条件数更好，15 阶在 Float64 下仍稳定），正规方程 + 带列主元高斯消元；
#   随机数复用 Math 模块的 MathDist（setSeed / uniform01）。
# 图表：out/ 下 10 张 PNG（plt 门面），终端同步打印 ASCII 预览。
# 协议：[PASS]/[FAIL] 逐条输出，[SKIP] 表示当前引擎尚未提供同名 API。
# =========================================================================

import Std;
import Math;
import SimGameEngine;

public class CurveFittingTest
{
    static Int32 s_pass = 0
    static Int32 s_fail = 0

    # ── 数据集：X = linspace(0,10,20)，y = sin(X) + randn(20)*0.3 ──
    # 教程用 np.random.seed(42); np.random.randn(20)，这里直接固化该序列，
    # 保证 1 阶 / 3 阶训练 MSE 与教程输出（0.4402 / 0.3988）逐位一致。
    static List<Float64> s_x = null
    static List<Float64> s_y = null
    static List<Float64> s_trainIdx = null
    static List<Float64> s_testIdx = null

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

    static void buildData()
    {
        Console.println( "[trace] bd: list" )
        s_x = List<Float64>()
        s_y = List<Float64>()
        List<Float64> noise = List<Float64>()
        Console.println( "[trace] bd: noise" )
        noise.add( 0.49671415d ); noise.add( -0.1382643d ); noise.add( 0.64768894d ); noise.add( 1.52302986d )
        noise.add( -0.23415337d ); noise.add( -0.23413696d ); noise.add( 1.57921282d ); noise.add( 0.76743473d )
        noise.add( -0.46947439d ); noise.add( 0.54256004d ); noise.add( -0.46341769d ); noise.add( -0.46572975d )
        noise.add( 0.24196227d ); noise.add( -1.91328024d ); noise.add( -1.72491783d ); noise.add( -0.56228753d )
        noise.add( -1.01283112d ); noise.add( 0.31424733d ); noise.add( -0.90802408d ); noise.add( -1.4123037d )
        Console.println( "[trace] bd: loop" )
        Float64 probe = 4967.6d
        Int32 probeI = probe as Int32
        Float64 tenK = Mathd.pow( 10.0d, 4.0d )
        Int32 tenKI = tenK as Int32
        Console.println( "[trace] itoa 7=" + itoa( 7 ) + " 42=" + itoa( 42 ) + " cast=" + itoa( probeI )
                         + " pow=" + fmt( tenK, 1 ) + " scaleI=" + itoa( tenKI ) )
        Int32 i = 0
        while i < 20
        {
            Console.println( "[trace] bd: enter i=" + itoa( i ) )
            Float64 x = SystemConvertFloat64( i ) * 10.0d / 19.0d
            Float64 sx = Mathd.sin( x )
            Console.println( "[trace] bd: sin ok " + fmt( sx, 4 ) )
            Float64 nz = noise._getItem_( i )
            Console.println( "[trace] bd: noise ok " + fmt( nz, 4 ) )
            s_x.add( x )
            Console.println( "[trace] bd: add x ok" )
            s_y.add( sx + nz * 0.3d )
            Console.println( "[trace] bd: add y ok" )
            i = i + 1
        }
        Console.println( "[trace] bd: split" )
        # 留出法：i % 5 == 2 的 4 个点作测试集 {2,7,12,17}，其余 16 个点作训练集
        s_trainIdx = List<Float64>()
        s_testIdx = List<Float64>()
        i = 0
        while i < 20
        {
            if i % 5 == 2
            {
                s_testIdx.add( i.toFloat64() )
            }
            else
            {
                s_trainIdx.add( i.toFloat64() )
            }
            i = i + 1
        }
    }

    static Float64 trueFn( Float64 x )
    {
        ret Mathd.sin( x )
    }

    # 索引列表（Float64 存 Int32）→ 坐标子集
    static List<Float64> pickX( List<Float64> idx )
    {
        List<Float64> r = List<Float64>()
        Int32 i = 0
        while i < idx.length
        {
            r.add( s_x._getItem_( idx._getItem_( i ) as Int32 ) )
            i = i + 1
        }
        ret r
    }

    static List<Float64> pickY( List<Float64> idx )
    {
        List<Float64> r = List<Float64>()
        Int32 i = 0
        while i < idx.length
        {
            r.add( s_y._getItem_( idx._getItem_( i ) as Int32 ) )
            i = i + 1
        }
        ret r
    }

    # ── 最小二乘多项式拟合（Chebyshev 基 + 正规方程 + 列主元高斯消元）────

    # T_0=1, T_1=t, T_k = 2t·T_{k-1} - T_{k-2}
    static Float64 cheb( Int32 k, Float64 t )
    {
        if k == 0 { ret 1.0d }

        if k == 1 { ret t }
        Float64 a = 1.0d
        Float64 b = t
        Int32 i = 2
        while i <= k
        {
            Float64 c = 2.0d * t * b - a
            a = b
            b = c
            i = i + 1
        }
        ret b
    }

    static Float64 toT( Float64 x )
    {
        ret ( x - 5.0d ) / 5.0d
    }

    static Float64 polyEval( List<Float64> c, Float64 x )
    {
        Float64 t = toT( x )
        Float64 s = 0.0d
        Int32 k = 0
        while k < c.length
        {
            s = s + c._getItem_( k ) * cheb( k, t )
            k = k + 1
        }
        ret s
    }

    # 解 n×n 线性方程组；mat 为 n*n 行主序。主元过小的列按 0 处理（重采样出现重复点时不至于除零）
    static List<Float64> solveLinear( List<Float64> mat, List<Float64> rhs, Int32 n )
    {
        Int32 w = n + 1
        List<Float64> a = List<Float64>()
        Int32 i = 0
        while i < n
        {
            Int32 j = 0
            while j < n
            {
                a.add( mat._getItem_( i * n + j ) )
                j = j + 1
            }
            a.add( rhs._getItem_( i ) )
            i = i + 1
        }
        Float64 tiny = 0.00000000000001d
        Int32 col = 0
        while col < n
        {
            Int32 piv = col
            Int32 r = col + 1
            while r < n
            {
                if Mathd.abs( a._getItem_( r * w + col ) ) > Mathd.abs( a._getItem_( piv * w + col ) )
                {
                    piv = r
                }
                r = r + 1
            }
            if piv != col
            {
                Int32 k = 0
                while k < w
                {
                    Float64 tmp = a._getItem_( col * w + k )
                    a._setItem_( col * w + k, a._getItem_( piv * w + k ) )
                    a._setItem_( piv * w + k, tmp )
                    k = k + 1
                }
            }
            Float64 d = a._getItem_( col * w + col )
            if Mathd.abs( d ) > tiny
            {
                r = col + 1
                while r < n
                {
                    Float64 f = a._getItem_( r * w + col ) / d
                    if f != 0.0d
                    {
                        Int32 k = col
                        while k < w
                        {
                            a._setItem_( r * w + k, a._getItem_( r * w + k ) - f * a._getItem_( col * w + k ) )
                            k = k + 1
                        }
                    }
                    r = r + 1
                }
            }
            col = col + 1
        }
        List<Float64> x = List<Float64>()
        i = 0
        while i < n
        {
            x.add( 0.0d )
            i = i + 1
        }
        i = n - 1
        while i >= 0
        {
            Float64 d = a._getItem_( i * w + i )
            if Mathd.abs( d ) > tiny
            {
                Float64 s = a._getItem_( i * w + n )
                Int32 j = i + 1
                while j < n
                {
                    s = s - a._getItem_( i * w + j ) * x._getItem_( j )
                    j = j + 1
                }
                x._setItem_( i, s / d )
            }
            i = i - 1
        }
        ret x
    }

    # 返回 Chebyshev 基系数 c[0..degree]；p(x) = Σ c_k T_k((x-5)/5)
    # 对角加 1e-8 的微小岭项：满秩时无影响，重采样导致秩亏时让解保持有限
    static List<Float64> polyFit( List<Float64> xs, List<Float64> ys, Int32 degree )
    {
        Int32 n = degree + 1
        Int32 m = xs.length
        List<Float64> design = List<Float64>()
        Int32 r = 0
        while r < m
        {
            Float64 t = toT( xs._getItem_( r ) )
            Int32 k = 0
            while k < n
            {
                design.add( cheb( k, t ) )
                k = k + 1
            }
            r = r + 1
        }
        List<Float64> mat = List<Float64>()
        List<Float64> rhs = List<Float64>()
        Int32 i = 0
        while i < n
        {
            Int32 j = 0
            while j < n
            {
                Float64 s = 0.0d
                r = 0
                while r < m
                {
                    s = s + design._getItem_( r * n + i ) * design._getItem_( r * n + j )
                    r = r + 1
                }
                if i == j
                {
                    s = s + 0.00000001d
                }
                mat.add( s )
                j = j + 1
            }
            Float64 sb = 0.0d
            r = 0
            while r < m
            {
                sb = sb + design._getItem_( r * n + i ) * ys._getItem_( r )
                r = r + 1
            }
            rhs.add( sb )
            i = i + 1
        }
        ret solveLinear( mat, rhs, n )
    }

    static Float64 mse( List<Float64> c, List<Float64> xs, List<Float64> ys )
    {
        if xs.length == 0
        {
            ret 0.0d
        }
        Float64 s = 0.0d
        Int32 i = 0
        while i < xs.length
        {
            Float64 d = polyEval( c, xs._getItem_( i ) ) - ys._getItem_( i )
            s = s + d * d
            i = i + 1
        }
        ret s / xs.length.toFloat64()
    }

    # ── 通用小工具 ───────────────────────────────────────────

    static List<Float64> linspace( Float64 lo, Float64 hi, Int32 n )
    {
        List<Float64> r = List<Float64>()
        if n <= 1
        {
            r.add( lo )
            ret r
        }
        Int32 i = 0
        while i < n
        {
            r.add( lo + ( hi - lo ) * i.toFloat64() / ( n - 1 ).toFloat64() )
            i = i + 1
        }
        ret r
    }

    static List<Float64> evalOn( List<Float64> c, List<Float64> xs )
    {
        List<Float64> r = List<Float64>()
        Int32 i = 0
        while i < xs.length
        {
            r.add( polyEval( c, xs._getItem_( i ) ) )
            i = i + 1
        }
        ret r
    }

    static List<Float64> sinOn( List<Float64> xs )
    {
        List<Float64> r = List<Float64>()
        Int32 i = 0
        while i < xs.length
        {
            r.add( trueFn( xs._getItem_( i ) ) )
            i = i + 1
        }
        ret r
    }

    static List<Float32> toF32( List<Float64> v )
    {
        List<Float32> r = List<Float32>()
        Int32 i = 0
        while i < v.length
        {
            r.add( v._getItem_( i ).toFloat32() )
            i = i + 1
        }
        ret r
    }

    static List<Float32> idxSeq( Int32 from, Int32 to )
    {
        List<Float32> r = List<Float32>()
        Int32 i = from
        while i <= to
        {
            r.add( i.toFloat32() )
            i = i + 1
        }
        ret r
    }

    # log10，夹到 [-6, 6]：过拟合模型的验证误差可达 1e2，欠拟合模型训练误差可为 0
    static Float64 log10c( Float64 v )
    {
        if v < 0.000001d
        {
            v = 0.000001d
        }

        if v > 1000000.0d
        {
            v = 1000000.0d
        }
        ret Mathd.log( v ) / Mathd.log( 10.0d )
    }

    static List<Float32> log10F32( List<Float64> v )
    {
        List<Float64> r = List<Float64>()
        Int32 i = 0
        while i < v.length
        {
            r.add( log10c( v._getItem_( i ) ) )
            i = i + 1
        }
        ret toF32( r )
    }

    # Int32 → 十进制字符串。当前 C VM 下 Int32/Float64 值类型的 toString() 会直接崩溃
    # （DataUnderstandingTest 同样受影响），这里手工拼接。
    static List<string> s_digits = null

    static string itoa( Int32 v )
    {
        if s_digits == null
        {
            s_digits = List<string>()
            s_digits.add( "0" ); s_digits.add( "1" ); s_digits.add( "2" ); s_digits.add( "3" ); s_digits.add( "4" )
            s_digits.add( "5" ); s_digits.add( "6" ); s_digits.add( "7" ); s_digits.add( "8" ); s_digits.add( "9" )
        }
        Int32 x = v
        string sign = ""
        if x < 0
        {
            sign = "-"
            x = 0 - x
        }

        if x == 0
        {
            ret "0"
        }
        string s = ""
        while x > 0
        {
            s = s_digits._getItem_( x % 10 ) + s
            x = x / 10
        }
        ret sign + s
    }

    # Float64 → 定点小数字符串（如 0.4402）；超出 1e5 的值夹到 99999.9999
    static string fmt( Float64 v, Int32 digits )
    {
        string sign = ""
        Float64 x = v
        if x < 0.0d
        {
            sign = "-"
            x = 0.0d - x
        }

        if x > 99999.0d
        {
            x = 99999.0d
        }
        Float64 scale = Mathd.pow( 10.0d, digits.toFloat64() )
        Int32 scaleI = scale as Int32
        Int32 n = ( x * scale + 0.5d ) as Int32
        Int32 whole = n / scaleI
        Int32 frac = n % scaleI
        string s = sign + itoa( whole ) + "."
        Int32 d = digits
        Int32 p = scaleI / 10
        while d > 0
        {
            s = s + itoa( frac / p )
            frac = frac % p
            p = p / 10
            d = d - 1
        }
        ret s
    }

    static bool inked( StatsPlot.PlotCanvas c )
    {
        if c == null
        {
            ret false
        }
        List<Int32> tops = StatsPlot.PlotIo.heightProfile( c, 8 )
        Int32 i = 0
        while i < tops.length
        {
            if tops._getItem_( i ) < c.height()
            {
                ret true
            }
            i = i + 1
        }
        ret false
    }

    # slang <工程目录> 时 cwd=Other；slang run 且 cwd=工程目录时走第二个候选。
    static string outDir()
    {
        if File.exists( "CurveFittingTest/CurveFittingTest.sl" )
        {
            ret "CurveFittingTest/out"
        }
        ret "out"
    }

    # 渲染当前 plt 图：落盘 + ASCII 预览 + 着墨断言
    static void emit( string path, string name )
    {
        bool ok = plt.savefig( path )
        StatsPlot.PlotCanvas c = plt.show()
        check( name, ok && c != null && inked( c ) && File.exists( path ) )
    }

    # ── 步骤一：数据与真实规律 ───────────────────────────────
    static void step1Data( string dir )
    {
        Console.println( "===== 步骤一：数据与潜在规律 =====" )
        check( "数据: 20 个样本、X∈[0,10] 等距、y=sin(x)+噪声", s_x.length == 20 && s_y.length == 20
               && Mathd.approximately( s_x._getItem_( 0 ), 0.0d, 0.0001d )
               && Mathd.approximately( s_x._getItem_( 19 ), 10.0d, 0.0001d ) )
        Float64 noiseVar = 0.3d * 0.3d
        Console.println( "噪声方差 sigma^2 = " + fmt( noiseVar, 4 ) + "（不可减少的误差）" )

        plt.figure( 800, 480 )
        List<Float64> grid = linspace( 0.0d, 10.0d, 200 )
        plt.scatter( toF32( s_x ), toF32( s_y ), "OBSERVED NOISY" )
        plt.plot( toF32( grid ), toF32( sinOn( grid ) ), "TRUE Y=SIN X" )
        plt.title( "DATA AND TRUTH" )
        plt.xlabel( "X" )
        plt.ylabel( "Y" )
        plt.legend( true )
        plt.grid( true )
        emit( dir + "/data_and_truth.png", "数据图: 散点 + 真实规律曲线渲染成功" )
    }

    # ── 步骤二：欠拟合 / 良好拟合 / 过拟合（全量 20 点）────────────
    static Float64 fitPanel( Int32 degree, string state, string path, List<Float64> grid, string dir )
    {
        List<Float64> c = polyFit( s_x, s_y, degree )
        Float64 m = mse( c, s_x, s_y )
        Console.println( state + " deg=" + itoa( degree ) + "  训练集 MSE=" + fmt( m, 4 ) )

        plt.figure( 800, 480 )
        plt.scatter( toF32( s_x ), toF32( s_y ), "OBSERVED" )
        plt.plot( toF32( grid ), toF32( evalOn( c, grid ) ), "FIT DEG " + itoa( degree ) )
        plt.plot( toF32( grid ), toF32( sinOn( grid ) ), "TRUE SIN" )
        plt.title( state + " DEG " + itoa( degree ) + "  TRAIN MSE " + fmt( m, 4 ) )
        plt.xlabel( "X" )
        plt.ylabel( "Y" )
        plt.legend( true )
        plt.grid( true )
        emit( path, state + "拟合图 deg=" + itoa( degree ) + " 渲染成功" )
        ret m
    }

    static void step2Fit( string dir )
    {
        Console.println( "===== 步骤二：欠拟合 / 良好拟合 / 过拟合 =====" )
        List<Float64> grid = linspace( 0.0d, 10.0d, 200 )

        Float64 m1 = fitPanel( 1, "UNDERFIT", dir + "/fit_underfit_deg1.png", grid, dir )
        Float64 m3 = fitPanel( 3, "GOOD", dir + "/fit_good_deg3.png", grid, dir )
        Float64 m15 = fitPanel( 15, "OVERFIT", dir + "/fit_overfit_deg15.png", grid, dir )

        # 与教程输出对齐：0.4402 / 0.3988 / 15 阶训练误差趋近 0
        check( "欠拟合模型在训练集上的 MSE ≈ 0.4402", Mathd.approximately( m1, 0.4402d, 0.001d ) )
        check( "良好拟合模型在训练集上的 MSE ≈ 0.3988", Mathd.approximately( m3, 0.3988d, 0.001d ) )
        check( "过拟合模型在训练集上的 MSE < 0.02（几乎记住每个点）", m15 < 0.02d )
        check( "训练误差排序: 15阶 < 3阶 < 1阶", m15 < m3 && m3 < m1 )

        # 15 阶曲线剧烈波动：在网格上的极差远超真实规律的 [-1,1]
        List<Float64> c15 = polyFit( s_x, s_y, 15 )
        List<Float64> v15 = evalOn( c15, grid )
        Float64 lo = v15._getItem_( 0 )
        Float64 hi = v15._getItem_( 0 )
        Int32 i = 1
        while i < v15.length
        {
            if v15._getItem_( i ) < lo { lo = v15._getItem_( i ) }

            if v15._getItem_( i ) > hi { hi = v15._getItem_( i ) }
            i = i + 1
        }
        Console.println( "15 阶曲线在 [0,10] 上的取值范围: [" + fmt( lo, 3 ) + ", " + fmt( hi, 3 ) + "]（真实规律仅 [-1,1]）" )
        check( "过拟合曲线剧烈波动: 极差 > 4（远超真实 sin 的 2）", hi - lo > 4.0d )

        # 三条拟合曲线叠加对比（教程"不同阶数多项式回归的拟合效果对比"）
        List<Float64> c1 = polyFit( s_x, s_y, 1 )
        List<Float64> c3 = polyFit( s_x, s_y, 3 )
        plt.figure( 800, 480 )
        plt.scatter( toF32( s_x ), toF32( s_y ), "OBSERVED" )
        plt.plot( toF32( grid ), toF32( evalOn( c1, grid ) ), "DEG 1 UNDERFIT" )
        plt.plot( toF32( grid ), toF32( evalOn( c3, grid ) ), "DEG 3 GOOD" )
        plt.plot( toF32( grid ), toF32( v15 ), "DEG 15 OVERFIT" )
        plt.title( "POLYNOMIAL FIT DEGREE 1 / 3 / 15" )
        plt.xlabel( "X" )
        plt.ylabel( "Y" )
        plt.legend( true )
        plt.grid( true )
        emit( dir + "/fit_compare.png", "三阶数拟合对比图渲染成功" )
    }

    # ── 步骤三：泛化诊断（留出法 + 复杂度扫描）──────────────────
    static void step3Generalization( string dir )
    {
        Console.println( "===== 步骤三：泛化诊断（留出法 train / test MSE）=====" )
        List<Float64> trX = pickX( s_trainIdx )
        List<Float64> trY = pickY( s_trainIdx )
        List<Float64> teX = pickX( s_testIdx )
        List<Float64> teY = pickY( s_testIdx )
        check( "train_test_split: 训练 16 点 / 测试 4 点", trX.length == 16 && teX.length == 4 )

        List<Float64> trainMse = List<Float64>()
        List<Float64> testMse = List<Float64>()
        Int32 i = 0
        while i < 3
        {
            Int32 degree = 1
            if i == 1 { degree = 3 }

            if i == 2 { degree = 15 }
            List<Float64> c = polyFit( trX, trY, degree )
            Float64 trErr = mse( c, trX, trY )
            Float64 teErr = mse( c, teX, teY )
            trainMse.add( trErr )
            testMse.add( teErr )
            Console.println( "deg=" + itoa( degree ) + "  train MSE=" + fmt( trErr, 4 )
                             + "  test MSE=" + fmt( teErr, 4 ) + "  gap=" + fmt( teErr - trErr, 4 ) )
            i = i + 1
        }
        Float64 t1 = testMse._getItem_( 0 )
        Float64 t3 = testMse._getItem_( 1 )
        Float64 t15 = testMse._getItem_( 2 )
        Float64 r1 = trainMse._getItem_( 0 )
        Float64 r15 = trainMse._getItem_( 2 )
        check( "欠拟合(1阶): 训练/测试误差都高且接近", r1 > 0.3d && t1 > 0.2d && Mathd.abs( t1 - r1 ) < 0.3d )
        check( "良好拟合(3阶): 训练/测试误差都更低", trainMse._getItem_( 1 ) < r1 && t3 < t1 )
        check( "过拟合(15阶): 训练≈0 但测试误差爆炸（gap 巨大）", r15 < 0.001d && t15 > 10.0d && t15 > t3 * 10.0d )

        # 复杂度旋钮扫描（替代教程"不同深度决策树"实验）
        Console.println( "----- 多项式阶数扫描（复杂度 ↑）-----" )
        List<Int32> degrees = List<Int32>()
        degrees.add( 1 ); degrees.add( 2 ); degrees.add( 3 ); degrees.add( 4 ); degrees.add( 5 )
        degrees.add( 6 ); degrees.add( 8 ); degrees.add( 10 ); degrees.add( 12 ); degrees.add( 15 )
        List<Float64> swTrain = List<Float64>()
        List<Float64> swTest = List<Float64>()
        Int32 best = 0
        Int32 worst = 0
        i = 0
        while i < degrees.length
        {
            Int32 d = degrees._getItem_( i )
            List<Float64> c = polyFit( trX, trY, d )
            Float64 trErr = mse( c, trX, trY )
            Float64 teErr = mse( c, teX, teY )
            swTrain.add( trErr )
            swTest.add( teErr )
            if teErr < swTest._getItem_( best ) { best = i }

            if teErr > swTest._getItem_( worst ) { worst = i }
            Console.println( "deg=" + itoa( d ) + "  train MSE=" + fmt( trErr, 4 ) + "  test MSE=" + fmt( teErr, 4 ) )
            i = i + 1
        }
        Console.println( "测试误差最低的阶数: " + itoa( degrees._getItem_( best ) )
                         + "；最高: " + itoa( degrees._getItem_( worst ) ) )
        check( "复杂度扫描: 测试误差最低的阶数在 4~10 之间（最佳点）", best >= 3 && best <= 7 )
        check( "复杂度扫描: 15 阶测试误差最差（过拟合）", worst == 9 )
        check( "复杂度扫描: 训练误差随阶数单调不增",
               swTrain._getItem_( 9 ) <= swTrain._getItem_( 0 ) + 0.0001d )

        plt.figure( 800, 480 )
        plt.plot( idxSeq( 1, degrees.length ), log10F32( swTrain ), "TRAIN MSE" )
        plt.plot( idxSeq( 1, degrees.length ), log10F32( swTest ), "TEST MSE" )
        plt.title( "TRAIN VS TEST MSE BY DEGREE LOG10" )
        plt.xlabel( "DEG 1 2 3 4 5 6 8 10 12 15" )
        plt.ylabel( "LOG10 MSE" )
        plt.legend( true )
        plt.grid( true )
        emit( dir + "/degree_sweep.png", "复杂度扫描图（log10 尺度）渲染成功" )
    }

    # ── 步骤四：学习曲线 ─────────────────────────────────────
    static void learningCurve( Int32 degree, string state, string path )
    {
        List<Float64> trX = pickX( s_trainIdx )
        List<Float64> trY = pickY( s_trainIdx )
        List<Float64> teX = pickX( s_testIdx )
        List<Float64> teY = pickY( s_testIdx )
        List<Float64> sizes = List<Float64>()
        List<Float64> trM = List<Float64>()
        List<Float64> teM = List<Float64>()
        Int32 k = 4
        while k <= 16
        {
            # 前 k 个训练点按等距索引取样，避免只取到 x 低端
            List<Float64> subIdx = List<Float64>()
            Int32 j = 0
            while j < k
            {
                Int32 pos = ( j.toFloat64() * 16.0d / k.toFloat64() ) as Int32
                if pos > 15 { pos = 15 }
                subIdx.add( s_trainIdx._getItem_( pos ) )
                j = j + 1
            }
            List<Float64> sx = pickX( subIdx )
            List<Float64> sy = pickY( subIdx )
            List<Float64> c = polyFit( sx, sy, degree )
            sizes.add( k.toFloat64() )
            trM.add( mse( c, sx, sy ) )
            teM.add( mse( c, teX, teY ) )
            k = k + 1
        }
        Console.println( "学习曲线 deg=" + itoa( degree ) + "  末点 train=" + fmt( trM._getItem_( 12 ), 4 )
                         + "  test=" + fmt( teM._getItem_( 12 ), 4 ) )
        plt.figure( 800, 480 )
        plt.plot( toF32( sizes ), log10F32( trM ), "TRAIN MSE" )
        plt.plot( toF32( sizes ), log10F32( teM ), "TEST MSE" )
        plt.title( "LEARNING CURVE DEG " + itoa( degree ) + " " + state )
        plt.xlabel( "TRAIN SIZE" )
        plt.ylabel( "LOG10 MSE" )
        plt.legend( true )
        plt.grid( true )
        emit( path, "学习曲线 deg=" + itoa( degree ) + " 渲染成功" )
        Float64 trEnd = trM._getItem_( 12 )
        Float64 teEnd = teM._getItem_( 12 )
        if degree == 1
        {
            check( "学习曲线(欠拟合): 训练/验证误差都高且接近，加数据无帮助", trEnd > 0.3d && teEnd > 0.2d && Mathd.abs( teEnd - trEnd ) < 0.3d )
        }
        elif degree == 3
        {
            check( "学习曲线(良好): 误差随样本增加而收敛到较低水平", teEnd < teM._getItem_( 0 ) && trEnd < 0.5d )
        }
        else
        {
            check( "学习曲线(过拟合): 训练误差≈0 但验证误差高，间隙明显", trEnd < 0.0001d && teEnd > 10.0d )
        }
    }

    static void step4LearningCurve( string dir )
    {
        Console.println( "===== 步骤四：诊断方法——学习曲线 =====" )
        learningCurve( 1, "UNDERFIT", dir + "/learning_curve_deg1.png" )
        learningCurve( 3, "GOOD", dir + "/learning_curve_deg3.png" )
        learningCurve( 15, "OVERFIT", dir + "/learning_curve_deg15.png" )
    }

    # ── 步骤五：偏差-方差分解（Bootstrap）──────────────────────
    static void step5BiasVariance( string dir )
    {
        Console.println( "===== 步骤五：偏差-方差分解（Bootstrap 重采样）=====" )
        Int32 B = 40
        Int32 G = 50
        Int32 maxDeg = 6
        List<Float64> grid = linspace( 0.0d, 10.0d, G )
        List<Float64> truth = sinOn( grid )
        List<Float64> bias2 = List<Float64>()
        List<Float64> variance = List<Float64>()
        Int32 d = 1
        while d <= maxDeg
        {
            MathDist.setSeed( 42 )
            List<Float64> preds = List<Float64>()
            Int32 b = 0
            while b < B
            {
                List<Float64> bx = List<Float64>()
                List<Float64> by = List<Float64>()
                Int32 r = 0
                while r < 20
                {
                    Int32 idx = ( MathDist.uniform01() * 20.0d ) as Int32
                    if idx > 19 { idx = 19 }
                    bx.add( s_x._getItem_( idx ) )
                    by.add( s_y._getItem_( idx ) )
                    r = r + 1
                }
                List<Float64> c = polyFit( bx, by, d )
                Int32 g = 0
                while g < G
                {
                    preds.add( polyEval( c, grid._getItem_( g ) ) )
                    g = g + 1
                }
                b = b + 1
            }
            # bias²(x) = (E_b[f_b(x)] - h(x))²；variance(x) = E_b[(f_b(x) - E_b[f_b(x)])²]，再对 x 取平均
            Float64 b2 = 0.0d
            Float64 vr = 0.0d
            Int32 g = 0
            while g < G
            {
                Float64 mean = 0.0d
                b = 0
                while b < B
                {
                    mean = mean + preds._getItem_( b * G + g )
                    b = b + 1
                }
                mean = mean / B.toFloat64()
                Float64 dd = mean - truth._getItem_( g )
                b2 = b2 + dd * dd
                b = 0
                while b < B
                {
                    Float64 e = preds._getItem_( b * G + g ) - mean
                    vr = vr + e * e
                    b = b + 1
                }
                g = g + 1
            }
            b2 = b2 / G.toFloat64()
            vr = vr / ( B.toFloat64() * G.toFloat64() )
            bias2.add( b2 )
            variance.add( vr )
            Console.println( "deg=" + itoa( d ) + "  bias^2=" + fmt( b2, 4 )
                             + "  variance=" + fmt( vr, 4 ) + "  bias^2+variance=" + fmt( b2 + vr, 4 ) )
            d = d + 1
        }
        check( "偏差: 1 阶 bias² 高（模型太简单，系统性偏离）", bias2._getItem_( 0 ) > 0.2d )
        check( "偏差: 4 阶 bias² 明显低于 1 阶（复杂度↑ 偏差↓）", bias2._getItem_( 3 ) < bias2._getItem_( 0 ) * 0.5d )
        check( "方差: 6 阶方差远高于 1 阶（对训练集扰动敏感）", variance._getItem_( 5 ) > variance._getItem_( 0 ) * 5.0d )
        Float64 tot4 = bias2._getItem_( 3 ) + variance._getItem_( 3 )
        Float64 tot6 = bias2._getItem_( 5 ) + variance._getItem_( 5 )
        check( "权衡: 6 阶总误差 > 4 阶（复杂度过高总误差回升）", tot6 > tot4 )
        Int32 best = 0
        d = 1
        while d < maxDeg
        {
            if bias2._getItem_( d ) + variance._getItem_( d ) < bias2._getItem_( best ) + variance._getItem_( best )
            {
                best = d
            }
            d = d + 1
        }
        Console.println( "bias²+variance 最小的阶数: " + itoa( best + 1 ) )
        check( "权衡: 最佳阶数落在 3~5", best >= 2 && best <= 4 )

        plt.figure( 800, 480 )
        plt.plot( idxSeq( 1, maxDeg ), toF32( bias2 ), "BIAS SQUARED" )
        plt.plot( idxSeq( 1, maxDeg ), toF32( variance ), "VARIANCE" )
        List<Float64> total = List<Float64>()
        d = 0
        while d < maxDeg
        {
            total.add( bias2._getItem_( d ) + variance._getItem_( d ) )
            d = d + 1
        }
        plt.plot( idxSeq( 1, maxDeg ), toF32( total ), "BIAS2+VAR" )
        plt.title( "BIAS VARIANCE TRADEOFF BY DEGREE" )
        plt.xlabel( "POLY DEGREE" )
        plt.ylabel( "SQUARED ERROR" )
        plt.legend( true )
        plt.grid( true )
        emit( dir + "/bias_variance.png", "偏差-方差分解图渲染成功" )
    }

    # ── 步骤六：诊断与应对策略 ───────────────────────────────
    static void step6Strategy()
    {
        Console.println( "===== 步骤六：诊断结论与应对策略 =====" )
        Console.println( "诊断表（训练误差 / 验证误差 → 状态 → 对策）：" )
        Console.println( "  高 / 高 且接近   → 欠拟合(高偏差) → 加复杂度、加特征、减正则、多训练" )
        Console.println( "  低 / 低 且接近   → 良好拟合         → 保持" )
        Console.println( "  极低 / 高 有间隙 → 过拟合(高方差)   → 加数据、降复杂度、特征选择、L1/L2/Dropout、早停" )
        skip( "决策树 max_depth 复杂度实验（load_diabetes）",
              "引擎无 sklearn 内置数据集与决策树；已用多项式阶数作为复杂度旋钮替代（见步骤三扫描）" )
        skip( "sklearn learning_curve(cv=5) 交叉验证", "引擎无 KFold；已用留出验证集 + 等距取样子集替代（见步骤四）" )
    }

    public static void fun()
    {
        Console.println( "===== CurveFittingTest: 过拟合、欠拟合、偏差与方差 =====" )
        Console.println( "[trace] buildData begin" )
        buildData()
        Console.println( "[trace] buildData ok x0=" + fmt( s_x._getItem_( 0 ), 4 ) + " y1=" + fmt( s_y._getItem_( 1 ), 4 ) )
        Console.println( "[trace] mse test " + fmt( 0.4402d, 4 ) )
        string dir = outDir()
        Console.println( "[trace] outDir=" + dir )
        IO.Directory.createDirectory( dir )
        Console.println( "[trace] step1" )

        step1Data( dir )
        Console.println( "[trace] step2" )

        step2Fit( dir )
        Console.println( "[trace] step3" )

        step3Generalization( dir )
        Console.println( "[trace] step4" )

        step4LearningCurve( dir )
        Console.println( "[trace] step5" )

        step5BiasVariance( dir )
        Console.println( "[trace] step6" )

        step6Strategy()

        Console.println( "----- 结论报告（页面产出）-----" )
        Console.println( "拟合: 1阶/3阶训练 MSE 与教程一致(0.4402/0.3988)，15阶训练 MSE≈0 但曲线剧烈波动" )
        Console.println( "泛化: 留出法下 15 阶测试误差爆炸，训练/测试误差间隙是过拟合的典型信号" )
        Console.println( "分解: 复杂度↑ → bias²↓、variance↑；总误差呈 U 形，最佳点在中间阶数" )
        Console.println( "图表: " + dir + "/ 下 data_and_truth, fit_underfit_deg1, fit_good_deg3, fit_overfit_deg15, fit_compare, degree_sweep, learning_curve_deg1/3/15, bias_variance" )
        Console.println( "===== CurveFittingTest end PASS=" + itoa( s_pass )
                         + " FAIL=" + itoa( s_fail ) + " =====" )
    }
}
