import Std;
import Math;

# 矩阵热路径插桩基准（纯 SL 现状 vs 下沉 C 之后对照）
# 设计依据：csimple_lang/md/SLang-数据验证与矩阵公式设计.md §4.2 / §7.7
#   —— "是否下沉 C 系统方法必须以实测插桩数据为依据"
# 计时：OS.Timer.clockMicros()（高精度单调时钟）
class MatrixBench
{
    # 严格对角占优矩阵（对角 n+1，非对角 1）→ 必可逆，避免奇异早退污染计时
    static Matrix make( Int32 n )
    {
        Matrix m = Matrix( n, n )
        Int32 i = 0
        while i < n
        {
            Int32 j = 0
            while j < n
            {
                Float32 v = 1.0f
                if i == j
                {
                    Float64 dv = n.toFloat64() + 1.0d
                    v = dv.toFloat32()
                }
                m.put( i, j, v )
                j = j + 1
            }
            i = i + 1
        }
        ret m
    }

    static void report( string pName, Int32 n, Int32 iters, Int64 pMicros )
    {
        Console.println( "BENCH " + pName + " n=" + n.toString() + " iters=" + iters.toString()
            + " total_us=" + pMicros.toString() )
    }

    # ── inverse（纯 SL 高斯-约旦，O(n^3)）────────────────
    static void benchInverse( Int32 n, Int32 iters )
    {
        Matrix m = MatrixBench.make( n )
        Matrix warm = m.inverse()
        Int64 t0 = OS.Timer.clockMicros()
        Int32 i = 0
        while i < iters
        {
            Matrix r = m.inverse()
            i = i + 1
        }
        Int64 t1 = OS.Timer.clockMicros()
        MatrixBench.report( "inverse", n, iters, t1 - t0 )
    }

    # ── determinant（纯 SL 递归展开，O(n!)）──────────────
    static void benchDet( Int32 n, Int32 iters )
    {
        Matrix m = MatrixBench.make( n )
        Float32 warm = m.det()
        Int64 t0 = OS.Timer.clockMicros()
        Int32 i = 0
        while i < iters
        {
            Float32 r = m.det()
            i = i + 1
        }
        Int64 t1 = OS.Timer.clockMicros()
        MatrixBench.report( "det", n, iters, t1 - t0 )
    }

    # ── norm（Frobenius，纯 SL O(n^2)）──────────────────
    static void benchNorm( Int32 n, Int32 iters )
    {
        Matrix m = MatrixBench.make( n )
        Float32 warm = m.norm()
        Int64 t0 = OS.Timer.clockMicros()
        Int32 i = 0
        while i < iters
        {
            Float32 r = m.norm()
            i = i + 1
        }
        Int64 t1 = OS.Timer.clockMicros()
        MatrixBench.report( "norm", n, iters, t1 - t0 )
    }

    # ── trace（纯 SL O(n)）──────────────────────────────
    static void benchTrace( Int32 n, Int32 iters )
    {
        Matrix m = MatrixBench.make( n )
        Float32 warm = m.trace()
        Int64 t0 = OS.Timer.clockMicros()
        Int32 i = 0
        while i < iters
        {
            Float32 r = m.trace()
            i = i + 1
        }
        Int64 t1 = OS.Timer.clockMicros()
        MatrixBench.report( "trace", n, iters, t1 - t0 )
    }

    # ── allFinite（纯 SL O(n^2)）────────────────────────
    static void benchAllFinite( Int32 n, Int32 iters )
    {
        Matrix m = MatrixBench.make( n )
        bool warm = m.allFinite()
        Int64 t0 = OS.Timer.clockMicros()
        Int32 i = 0
        while i < iters
        {
            bool r = m.allFinite()
            i = i + 1
        }
        Int64 t1 = OS.Timer.clockMicros()
        MatrixBench.report( "allFinite", n, iters, t1 - t0 )
    }

    # ── emul（逐元素乘，纯 SL O(n^2)）───────────────────
    static void benchEmul( Int32 n, Int32 iters )
    {
        Matrix m = MatrixBench.make( n )
        Matrix warm = m.emul( m )
        Int64 t0 = OS.Timer.clockMicros()
        Int32 i = 0
        while i < iters
        {
            Matrix r = m.emul( m )
            i = i + 1
        }
        Int64 t1 = OS.Timer.clockMicros()
        MatrixBench.report( "emul", n, iters, t1 - t0 )
    }

    # ── colOf / rowOf（纯 SL 切片）──────────────────────
    static void benchSlice( Int32 n, Int32 iters )
    {
        Matrix m = MatrixBench.make( n )
        Matrix warm = m.colOf( 0 )
        Int64 t0 = OS.Timer.clockMicros()
        Int32 i = 0
        while i < iters
        {
            Matrix r = m.colOf( 1 )
            Matrix r2 = m.rowOf( 1 )
            i = i + 1
        }
        Int64 t1 = OS.Timer.clockMicros()
        MatrixBench.report( "colOf+rowOf", n, iters, t1 - t0 )
    }

    # ── mul（已是 C 系统方法，作为对照基线）─────────────
    static void benchMul( Int32 n, Int32 iters )
    {
        Matrix m = MatrixBench.make( n )
        Matrix warm = m.mul( m )
        Int64 t0 = OS.Timer.clockMicros()
        Int32 i = 0
        while i < iters
        {
            Matrix r = m.mul( m )
            i = i + 1
        }
        Int64 t1 = OS.Timer.clockMicros()
        MatrixBench.report( "mul(C)", n, iters, t1 - t0 )
    }

    # ── 标量访问（getValue 循环，作为解释器开销参照）────
    static void benchGetValue( Int32 n, Int32 iters )
    {
        Matrix m = MatrixBench.make( n )
        Float32 acc = 0.0f
        Int64 t0 = OS.Timer.clockMicros()
        Int32 k = 0
        while k < iters
        {
            Int32 i = 0
            while i < n
            {
                Int32 j = 0
                while j < n
                {
                    acc = acc + m.getValue( i, j )
                    j = j + 1
                }
                i = i + 1
            }
            k = k + 1
        }
        Int64 t1 = OS.Timer.clockMicros()
        MatrixBench.report( "getValue-loop", n, iters, t1 - t0 )
    }

    # ── 同进程对照：原生 vs 纯 SL（nativeEnabled 切换）──────
    static void benchCompare()
    {
        Matrix lvM32 = MatrixBench.make( 32 )
        Matrix lvM7 = MatrixBench.make( 7 )
        Matrix lvM128 = MatrixBench.make( 128 )

        Matrix.nativeEnabled = false
        Int64 lvS0 = OS.Timer.clockMicros()
        Matrix lvInvSL = lvM32.inverse()
        Int64 lvS1 = OS.Timer.clockMicros()
        Float32 lvDetSL = lvM7.det()
        Int64 lvS2 = OS.Timer.clockMicros()
        Float32 lvNormSL = lvM128.norm()
        Int64 lvS3 = OS.Timer.clockMicros()
        Matrix lvEmulSL = lvM128.emul( lvM128 )
        Int64 lvS4 = OS.Timer.clockMicros()

        Matrix.nativeEnabled = true
        Int64 lvN0 = OS.Timer.clockMicros()
        Matrix lvInvN = lvM32.inverse()
        Int64 lvN1 = OS.Timer.clockMicros()
        Float32 lvDetN = lvM7.det()
        Int64 lvN2 = OS.Timer.clockMicros()
        Float32 lvNormN = lvM128.norm()
        Int64 lvN3 = OS.Timer.clockMicros()
        Matrix lvEmulN = lvM128.emul( lvM128 )
        Int64 lvN4 = OS.Timer.clockMicros()

        Console.println( "CMP inverse n=32 sl_us=" + ( lvS1 - lvS0 ).toString() + " native_us=" + ( lvN1 - lvN0 ).toString() )
        Console.println( "CMP det n=7 sl_us=" + ( lvS2 - lvS1 ).toString() + " native_us=" + ( lvN2 - lvN1 ).toString() )
        Console.println( "CMP norm n=128 sl_us=" + ( lvS3 - lvS2 ).toString() + " native_us=" + ( lvN3 - lvN2 ).toString() )
        Console.println( "CMP emul n=128 sl_us=" + ( lvS4 - lvS3 ).toString() + " native_us=" + ( lvN4 - lvN3 ).toString() )
    }

    static void fun()
    {
        Console.println( "===== Matrix bench (native system methods) =====" )

        # 对照基线：C 已下沉的 mul + 解释器逐元素访问
        MatrixBench.benchMul( 32, 20 )
        MatrixBench.benchMul( 64, 5 )
        MatrixBench.benchGetValue( 32, 5 )

        # O(n^2) 族（原生）
        MatrixBench.benchNorm( 32, 200 )
        MatrixBench.benchNorm( 128, 20 )
        MatrixBench.benchTrace( 128, 200 )
        MatrixBench.benchAllFinite( 128, 20 )
        MatrixBench.benchEmul( 128, 20 )
        MatrixBench.benchSlice( 128, 50 )

        # O(n^3)：inverse（原生高斯-约旦）
        MatrixBench.benchInverse( 8, 20 )
        MatrixBench.benchInverse( 16, 5 )
        MatrixBench.benchInverse( 32, 2 )
        MatrixBench.benchInverse( 64, 1 )

        # det（原生 LU，O(n^3)）—— 纯 SL 递归在 n>=8 已不可用
        MatrixBench.benchDet( 5, 5 )
        MatrixBench.benchDet( 7, 5 )
        MatrixBench.benchDet( 16, 5 )
        MatrixBench.benchDet( 32, 2 )

        # 同进程原生 vs 纯 SL 对照
        MatrixBench.benchCompare()

        Console.println( "===== Matrix bench end =====" )
    }
}
