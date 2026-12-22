import Std;
import Math;

# Matrix 扩展用例（v0.2 M4）：det / trace / norm / inverse / emul / 切片 / 维度错误策略
class MatrixExtTest
{
    static Int32 pass = 0
    static Int32 fail = 0
    static Float32 nan = 0.0f

    static void th( string pName, bool pOk )
    {
        if pOk
        {
            Console.println( "PASS " + pName )
            MatrixExtTest.pass = MatrixExtTest.pass + 1
        }
        else
        {
            Console.println( "FAIL " + pName )
            MatrixExtTest.fail = MatrixExtTest.fail + 1
        }
    }

    static void thNum( string pName, Float32 pGot, Float32 pWant )
    {
        Float32 lvD = pGot - pWant
        if lvD < 0.0f
        {
            lvD = 0.0f - lvD
        }
        MatrixExtTest.th( pName, lvD < 0.0001f )
    }

    # 逐元素近似相等（原生下沉 vs 纯 SL 参考实现交叉校验用）
    static bool nearMatrix( Matrix pA, Matrix pB )
    {
        if pA == null
        {
            ret pB == null
        }
        if pB == null
        {
            ret false
        }
        if pA.rows != pB.rows
        {
            ret false
        }
        if pA.cols != pB.cols
        {
            ret false
        }
        Int32 lvI = 0
        while lvI < pA.rows
        {
            Int32 lvJ = 0
            while lvJ < pA.cols
            {
                Float32 lvD = pA.at( lvI, lvJ ) - pB.at( lvI, lvJ )
                if lvD < 0.0f
                {
                    lvD = 0.0f - lvD
                }
                if lvD > 0.0001f
                {
                    ret false
                }
                lvJ = lvJ + 1
            }
            lvI = lvI + 1
        }
        ret true
    }

    static void fun()
    {
        Console.println( "===== Matrix extension test =====" )
        MatrixExtTest.pass = 0
        MatrixExtTest.fail = 0

        # ── 单位阵：det / trace / norm ────────────────────
        Matrix lvI3 = Matrix.identity( 3 )
        MatrixExtTest.thNum( "identity det", lvI3.det(), 1.0f )
        MatrixExtTest.thNum( "identity trace", lvI3.trace(), 3.0f )
        MatrixExtTest.thNum( "identity norm", lvI3.norm(), 1.7320508f )
        MatrixExtTest.th( "identity allFinite", lvI3.allFinite() )

        # ── 2x2：det / inverse ───────────────────────────
        Matrix lvA = Matrix( 2, 2 )
        lvA.put( 0, 0, 4.0f )
        lvA.put( 0, 1, 7.0f )
        lvA.put( 1, 0, 2.0f )
        lvA.put( 1, 1, 6.0f )
        MatrixExtTest.thNum( "2x2 det", lvA.det(), 10.0f )
        MatrixExtTest.thNum( "2x2 trace", lvA.trace(), 10.0f )
        MatrixExtTest.thNum( "at alias", lvA.at( 0, 1 ), 7.0f )

        Matrix lvInv = lvA.inverse()
        MatrixExtTest.th( "inverse not null", lvInv != null )
        MatrixExtTest.thNum( "inverse 00", lvInv.at( 0, 0 ), 0.6f )
        MatrixExtTest.thNum( "inverse 01", lvInv.at( 0, 1 ), -0.7f )
        MatrixExtTest.thNum( "inverse 10", lvInv.at( 1, 0 ), -0.2f )
        MatrixExtTest.thNum( "inverse 11", lvInv.at( 1, 1 ), 0.4f )

        # A * A^-1 == I
        Matrix lvProd = lvA.mul( lvInv )
        MatrixExtTest.thNum( "A*inv 00", lvProd.at( 0, 0 ), 1.0f )
        MatrixExtTest.thNum( "A*inv 01", lvProd.at( 0, 1 ), 0.0f )
        MatrixExtTest.thNum( "A*inv 10", lvProd.at( 1, 0 ), 0.0f )
        MatrixExtTest.thNum( "A*inv 11", lvProd.at( 1, 1 ), 1.0f )

        # ── 逐元素乘 ─────────────────────────────────────
        Matrix lvB = Matrix( 2, 2 )
        lvB.put( 0, 0, 2.0f )
        lvB.put( 0, 1, 2.0f )
        lvB.put( 1, 0, 2.0f )
        lvB.put( 1, 1, 2.0f )
        Matrix lvE = lvA.emul( lvB )
        MatrixExtTest.thNum( "emul 00", lvE.at( 0, 0 ), 8.0f )
        MatrixExtTest.thNum( "emul 01", lvE.at( 0, 1 ), 14.0f )
        MatrixExtTest.thNum( "emul 10", lvE.at( 1, 0 ), 4.0f )
        MatrixExtTest.thNum( "emul 11", lvE.at( 1, 1 ), 12.0f )

        # ── 切片 ─────────────────────────────────────────
        Matrix lvCol = lvA.colOf( 1 )
        MatrixExtTest.th( "colOf not null", lvCol != null )
        MatrixExtTest.th( "colOf rows", lvCol.rows == 2 )
        MatrixExtTest.thNum( "colOf value 0", lvCol.at( 0, 0 ), 7.0f )
        MatrixExtTest.thNum( "colOf value 1", lvCol.at( 1, 0 ), 6.0f )

        Matrix lvRow = lvA.rowOf( 0 )
        MatrixExtTest.th( "rowOf cols", lvRow.cols == 2 )
        MatrixExtTest.thNum( "rowOf value", lvRow.at( 0, 1 ), 7.0f )

        Matrix lvColBad = lvA.colOf( 5 )
        MatrixExtTest.th( "colOf out of range -> null", lvColBad == null )
        Matrix lvRowBad = lvA.rowOf( -1 )
        MatrixExtTest.th( "rowOf negative -> null", lvRowBad == null )

        # ── 维度错误策略 ─────────────────────────────────
        Matrix lvR23 = Matrix( 2, 3 )
        Matrix lvBadMul = lvR23.mul( lvA )
        MatrixExtTest.th( "mul dim mismatch -> null", lvBadMul == null )

        Matrix lvBadEmul = lvA.emul( lvR23 )
        MatrixExtTest.th( "emul dim mismatch -> null", lvBadEmul == null )

        Matrix lvInvRect = lvR23.inverse()
        MatrixExtTest.th( "inverse non square -> null", lvInvRect == null )

        # ── 奇异矩阵 ─────────────────────────────────────
        Matrix lvSing = Matrix( 2, 2 )
        lvSing.put( 0, 0, 1.0f )
        lvSing.put( 0, 1, 2.0f )
        lvSing.put( 1, 0, 2.0f )
        lvSing.put( 1, 1, 4.0f )
        MatrixExtTest.thNum( "singular det", lvSing.det(), 0.0f )
        Matrix lvSingInv = lvSing.inverse()
        MatrixExtTest.th( "singular inverse -> null", lvSingInv == null )

        # ── 非方阵标量方法 ───────────────────────────────
        MatrixExtTest.thNum( "non square det", lvR23.det(), 0.0f )
        MatrixExtTest.thNum( "non square trace", lvR23.trace(), 0.0f )

        # ── raw 内部存储 ─────────────────────────────────
        Array<Float32> lvRaw = lvA.raw()
        Int32 lvLen = lvRaw.length
        MatrixExtTest.th( "raw length", lvLen == 4 )
        Int32 lvIdx = 1
        Float32 lvRawV = lvRaw[lvIdx]
        MatrixExtTest.thNum( "raw value", lvRawV, 7.0f )

        # ── allFinite：注入 NaN ──────────────────────────
        label lvL
        {
            Float64 lvD = Mathd.sqrt( -1.0d )
            MatrixExtTest.nan = lvD.toFloat32()
        }
        catch lvEx
        {
            Console.println( "SKIP nan probe" )
        }

        Matrix lvNanM = Matrix( 2, 2 )
        lvNanM.put( 0, 0, 1.0f )
        lvNanM.put( 0, 1, MatrixExtTest.nan )
        MatrixExtTest.th( "nan element not allFinite", !lvNanM.allFinite() )

        # ── 原生下沉 vs 纯 SL 参考实现交叉校验（2026-12-22）──────
        Matrix lvC = Matrix( 4, 4 )
        Int32 lvI2 = 0
        while lvI2 < 4
        {
            Int32 lvJ2 = 0
            while lvJ2 < 4
            {
                Float32 lvV = 1.0f
                if lvI2 == lvJ2
                {
                    lvV = 5.0f
                }
                lvC.put( lvI2, lvJ2, lvV )
                lvJ2 = lvJ2 + 1
            }
            lvI2 = lvI2 + 1
        }

        Matrix.nativeEnabled = false
        Float32 lvDetSL = lvC.det()
        Float32 lvNormSL = lvC.norm()
        Float32 lvTraceSL = lvC.trace()
        bool lvFinSL = lvC.allFiniteSL()
        Matrix lvInvSL = lvC.inverseSL()
        Matrix lvEmulSL = lvC.emulSL( lvC )
        Matrix lvColSL = lvC.colOfSL( 1 )
        Matrix lvRowSL = lvC.rowOfSL( 2 )
        Matrix lvSingInvSL = lvSing.inverseSL()
        Matrix.nativeEnabled = true

        MatrixExtTest.thNum( "native det == sl", lvC.det(), lvDetSL )
        MatrixExtTest.thNum( "native norm == sl", lvC.norm(), lvNormSL )
        MatrixExtTest.thNum( "native trace == sl", lvC.trace(), lvTraceSL )
        MatrixExtTest.th( "native allFinite == sl", lvC.allFinite() == lvFinSL )
        MatrixExtTest.th( "native inverse == sl", MatrixExtTest.nearMatrix( lvC.inverse(), lvInvSL ) )
        MatrixExtTest.th( "native emul == sl", MatrixExtTest.nearMatrix( lvC.emul( lvC ), lvEmulSL ) )
        MatrixExtTest.th( "native colOf == sl", MatrixExtTest.nearMatrix( lvC.colOf( 1 ), lvColSL ) )
        MatrixExtTest.th( "native rowOf == sl", MatrixExtTest.nearMatrix( lvC.rowOf( 2 ), lvRowSL ) )
        MatrixExtTest.th( "sl singular inverse -> null", lvSingInvSL == null )
        # 原生 LU det 与递归展开 det 在小阶上互为印证
        MatrixExtTest.thNum( "native det == recursive det", lvC.det(), lvC.determinant() )

        Console.println( "MatrixExt pass=" + MatrixExtTest.pass.toString() + " fail=" + MatrixExtTest.fail.toString() )
    }
}
