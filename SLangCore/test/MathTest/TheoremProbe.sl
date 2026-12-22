import Std;
import Math;

# TheoremProbe —— §8 定理库十二例（形态 A：契约包装器，运行时示例化验证）
#
# 设计依据：csimple_lang/md/SLang-数据验证与矩阵公式设计.md §8
# 落点：M5 测试用例（不进 Math 库编译清单），由 ProjectTest.sp 的 _main_ 调用 TheoremProbe.fun()
#
# 语义：
#   - requires / ensures 降级为包装器内的显式 throw（Err.ContractRequire / Err.ContractEnsure）
#   - 全称量词降级为检查循环；存在量词由构造性 witness 给出（extGcd）
#   - 契约违规被 catch 捕获即"定理证伪"（返回 false），不中断整个测试进程
#   - 浮点域禁用 ==，改误差界 / 区间断言

enum Err extends Error
{
    ContractRequire = 1
    ContractEnsure = 2
}

class TheoremProbe
{
    static Int32 pass = 0
    static Int32 fail = 0

    static void th( string pName, bool pOk )
    {
        if pOk
        {
            Console.println( "PASS " + pName )
            TheoremProbe.pass = TheoremProbe.pass + 1
        }
        else
        {
            Console.println( "FAIL " + pName )
            TheoremProbe.fail = TheoremProbe.fail + 1
        }
    }

    # ── T1 加法交换律：∀a,b∈Z: a+b ≡ b+a ──────────────────
    static Int32 addInt( Int32 a, Int32 b ) throws
    {
        # requires: 无（全整数域）
        Int32 lvR = a + b
        ret lvR
    }

    static bool verifyT1( Int32 a, Int32 b )
    {
        bool lvOk = false
        label lvBody
        {
            Int32 lvLhs = TheoremProbe.addInt( a, b )
            Int32 lvRhs = TheoremProbe.addInt( b, a )
            lvOk = lvLhs == lvRhs
        }
        catch lvE
        {
            lvOk = false
        }
        ret lvOk
    }

    # ── T2 绝对值幂等与乘法同态 ───────────────────────────
    static Int32 abs2( Int32 v ) throws
    {
        # requires: v > Int32.MinValue（排除取反溢出域）
        Int32 lvR = v
        if lvR < 0
        {
            lvR = 0 - lvR
        }
        # ensures: r >= 0
        if lvR < 0
        {
            throw Err.ContractEnsure
        }
        ret lvR
    }

    static bool verifyT2b( Int32 a, Int32 b )
    {
        bool lvOk = false
        label lvBody
        {
            Int32 lvProd = a * b
            Int32 lvLhs = TheoremProbe.abs2( lvProd )
            Int32 lvRa = TheoremProbe.abs2( a )
            Int32 lvRb = TheoremProbe.abs2( b )
            lvOk = lvLhs == lvRa * lvRb
        }
        catch lvE
        {
            lvOk = false
        }
        ret lvOk
    }

    # ── T3 clamp 幂等性（推论式证明）──────────────────────
    static Int32 clamp2( Int32 v, Int32 lo, Int32 hi ) throws
    {
        # requires lo <= hi
        if lo > hi
        {
            throw Err.ContractRequire
        }
        Int32 lvR = v
        if lvR < lo
        {
            lvR = lo
        }
        if lvR > hi
        {
            lvR = hi
        }
        # ensures lo <= result <= hi —— 本定理的证明义务来源
        if lvR < lo
        {
            throw Err.ContractEnsure
        }
        if lvR > hi
        {
            throw Err.ContractEnsure
        }
        ret lvR
    }

    static bool verifyT3( Int32 x, Int32 lo, Int32 hi )
    {
        bool lvOk = false
        label lvBody
        {
            Int32 lvOnce = TheoremProbe.clamp2( x, lo, hi )
            # 第二次调用：输入 once 已满足 ensures → 结果必与 once 相同
            Int32 lvTwice = TheoremProbe.clamp2( lvOnce, lo, hi )
            lvOk = lvOnce == lvTwice
        }
        catch lvE
        {
            lvOk = false
        }
        ret lvOk
    }

    # ── T4 乘法对加法分配律 ───────────────────────────────
    static bool verifyT4( Int32 a, Int32 b, Int32 c )
    {
        bool lvOk = false
        label lvBody
        {
            Int32 lvBc = TheoremProbe.addInt( b, c )
            Int32 lvLhs = a * lvBc
            Int32 lvAb = a * b
            Int32 lvAc = a * c
            Int32 lvRhs = TheoremProbe.addInt( lvAb, lvAc )
            lvOk = lvLhs == lvRhs
        }
        catch lvE
        {
            lvOk = false
        }
        ret lvOk
    }

    # ── T5 模乘同态：(a*b) mod m ≡ ((a mod m)*(b mod m)) mod m ──
    static bool verifyT5( Int64 a, Int64 b, Int64 m ) throws
    {
        bool lvOk = false
        label lvBody
        {
            # requires a >= 0 && b >= 0 && m >= 1
            if a < 0
            {
                throw Err.ContractRequire
            }
            if b < 0
            {
                throw Err.ContractRequire
            }
            if m < 1
            {
                throw Err.ContractRequire
            }
            Int64 lvLhs = a * b % m
            Int64 lvAm = a % m
            Int64 lvBm = b % m
            Int64 lvRhs = lvAm * lvBm % m
            lvOk = lvLhs == lvRhs
        }
        catch lvE
        {
            lvOk = false
        }
        ret lvOk
    }

    # ── T6 gcd 整除性与递归不变量 ─────────────────────────
    static Int64 gcdOf( Int64 a, Int64 b ) throws
    {
        # requires a > 0 && b > 0
        if a <= 0
        {
            throw Err.ContractRequire
        }
        if b <= 0
        {
            throw Err.ContractRequire
        }
        Int64 lvX = a
        Int64 lvY = b
        while lvY != 0
        {
            Int64 lvT = lvX % lvY
            lvX = lvY
            lvY = lvT
            # 循环不变量（定理本体）：gcd(x0,y0) ≡ gcd(x,y)
        }
        # ensures: x 整除原 a 与原 b
        Int64 lvDa = a % lvX
        Int64 lvDb = b % lvX
        if lvDa != 0
        {
            throw Err.ContractEnsure
        }
        if lvDb != 0
        {
            throw Err.ContractEnsure
        }
        ret lvX
    }

    static bool verifyT6( Int64 a, Int64 b )
    {
        bool lvOk = false
        label lvBody
        {
            Int64 lvG1 = TheoremProbe.gcdOf( a, b )
            Int64 lvG2 = TheoremProbe.gcdOf( b, a )
            Int64 lvMod = a % b
            Int64 lvG3 = TheoremProbe.gcdOf( b, lvMod )
            lvOk = lvG1 == lvG2
            if lvG1 != lvG3
            {
                lvOk = false
            }
        }
        catch lvE
        {
            lvOk = false
        }
        ret lvOk
    }

    # ── T7 Bézout 恒等式（存在量词 → 构造性 witness）───────
    static Int64 extGcd( Int64 a, Int64 b, Array<Int64> pOut ) throws
    {
        # requires a > 0 && b > 0
        if a <= 0
        {
            throw Err.ContractRequire
        }
        if b <= 0
        {
            throw Err.ContractRequire
        }
        Int64 lvX0 = 1
        Int64 lvY0 = 0
        Int64 lvX1 = 0
        Int64 lvY1 = 1
        Int64 lvA = a
        Int64 lvB = b
        while lvB != 0
        {
            Int64 lvQ = lvA / lvB
            Int64 lvR = lvA % lvB
            Int64 lvNx = lvX0 - lvQ * lvX1
            Int64 lvNy = lvY0 - lvQ * lvY1
            lvX0 = lvX1
            lvY0 = lvY1
            lvX1 = lvNx
            lvY1 = lvNy
            lvA = lvB
            lvB = lvR
        }
        Int32 lvI0 = 0
        pOut[lvI0] = lvX0
        Int32 lvI1 = 1
        pOut[lvI1] = lvY0
        ret lvA
    }

    static bool verifyT7( Int64 a, Int64 b )
    {
        bool lvOk = false
        label lvBody
        {
            Array<Int64> lvXy = Array<Int64>( 2 )
            Int64 lvG = TheoremProbe.extGcd( a, b, lvXy )
            Int32 lvI0 = 0
            Int64 lvX = lvXy[lvI0]
            Int32 lvI1 = 1
            Int64 lvY = lvXy[lvI1]
            Int64 lvLhs = a * lvX + b * lvY
            lvOk = lvLhs == lvG
        }
        catch lvE
        {
            lvOk = false
        }
        ret lvOk
    }

    # ── T8 模幂两实现一致性（快速幂 vs 朴素累乘）───────────
    static Int64 powMod( Int64 a, Int64 n, Int64 m ) throws
    {
        # requires m >= 1
        if m < 1
        {
            throw Err.ContractRequire
        }
        Int64 lvRes = 1
        Int64 lvBase = a % m
        Int64 lvNn = n
        while lvNn > 0
        {
            Int64 lvOdd = lvNn % 2
            if lvOdd == 1
            {
                lvRes = lvRes * lvBase % m
            }
            lvBase = lvBase * lvBase % m
            lvNn = lvNn / 2
            # 循环不变量：res * base^(2^k) ≡ a^n (mod m)
        }
        ret lvRes
    }

    static bool verifyT8( Int64 a, Int64 n, Int64 m )
    {
        bool lvOk = false
        label lvBody
        {
            Int64 lvFast = TheoremProbe.powMod( a, n, m )
            Int64 lvSlow = 1
            Int64 lvI = 0
            while lvI < n
            {
                lvSlow = lvSlow * a % m
                lvI = lvI + 1
            }
            lvOk = lvFast == lvSlow
        }
        catch lvE
        {
            lvOk = false
        }
        ret lvOk
    }

    # ── T9 二分查找正确性（前/后置全称量词降级为检查循环）──
    static Int32 binSearchImpl( Array<Int32> pA, Int32 pN, Int32 pTarget )
    {
        Int32 lvLo = 0
        Int32 lvHi = pN - 1
        while lvLo <= lvHi
        {
            Int32 lvMid = ( lvLo + lvHi ) / 2
            Int32 lvV = pA[lvMid]
            if lvV == pTarget
            {
                ret lvMid
            }
            if lvV < pTarget
            {
                lvLo = lvMid + 1
            }
            else
            {
                lvHi = lvMid - 1
            }
        }
        ret -1
    }

    static Int32 binSearch( Array<Int32> pA, Int32 pN, Int32 pTarget ) throws
    {
        # requires ∀i<n-1: a[i] <= a[i+1]（有序性，检查循环降级）
        Int32 lvI = 0
        while lvI < pN - 1
        {
            Int32 lvCur = pA[lvI]
            Int32 lvNext = lvI + 1
            Int32 lvNxt = pA[lvNext]
            if lvCur > lvNxt
            {
                throw Err.ContractRequire
            }
            lvI = lvI + 1
        }

        Int32 lvIdx = TheoremProbe.binSearchImpl( pA, pN, pTarget )

        if lvIdx != -1
        {
            # ensures 分支 1：命中 → a[idx] == target
            Int32 lvFound = pA[lvIdx]
            if lvFound != pTarget
            {
                throw Err.ContractEnsure
            }
        }
        else
        {
            # ensures 分支 2：未命中 → ∀k: a[k] != target
            Int32 lvK = 0
            while lvK < pN
            {
                Int32 lvVk = pA[lvK]
                if lvVk == pTarget
                {
                    throw Err.ContractEnsure
                }
                lvK = lvK + 1
            }
        }
        ret lvIdx
    }

    static bool verifyT9( Int32 pTarget )
    {
        bool lvOk = false
        label lvBody
        {
            # 有序样例：1,3,5,...,31
            Array<Int32> lvA = Array<Int32>( 16 )
            Int32 lvI = 0
            while lvI < 16
            {
                Int32 lvV = lvI * 2 + 1
                lvA[lvI] = lvV
                lvI = lvI + 1
            }
            Int32 lvIdx = TheoremProbe.binSearch( lvA, 16, pTarget )
            # 元定理：命中 ⇔ target 是 1~31 的奇数
            Int32 lvHit = 0
            if lvIdx != -1
            {
                lvHit = 1
            }
            Int32 lvExpect = 0
            if pTarget % 2 == 1
            {
                if pTarget >= 1
                {
                    if pTarget <= 31
                    {
                        lvExpect = 1
                    }
                }
            }
            lvOk = lvHit == lvExpect
        }
        catch lvE
        {
            lvOk = false
        }
        ret lvOk
    }

    # ── T10 牛顿迭代收敛于 √x（误差界后置）─────────────────
    static Float64 newtonSqrt( Float64 pX ) throws
    {
        # requires x >= 0
        if pX < 0.0d
        {
            throw Err.ContractRequire
        }
        Float64 lvR = pX
        if lvR < 1.0d
        {
            lvR = 1.0d
        }
        Int32 lvGuard = 0
        while lvGuard < 40
        {
            lvR = ( lvR + pX / lvR ) / 2.0d
            lvGuard = lvGuard + 1
        }
        # ensures（定理本体）：|r*r - x| < 0.000001
        Float64 lvRr = lvR * lvR
        Float64 lvErr = lvRr - pX
        if lvErr < 0.0d
        {
            lvErr = 0.0d - lvErr
        }
        if lvErr > 0.000001d
        {
            throw Err.ContractEnsure
        }
        ret lvR
    }

    static bool verifyT10( Float64 pX )
    {
        bool lvOk = false
        label lvBody
        {
            Float64 lvR = TheoremProbe.newtonSqrt( pX )
            # 元定理推论：r >= x/2（AM-GM 下界）
            Float64 lvHalf = pX / 2.0d
            lvOk = lvR >= lvHalf
        }
        catch lvE
        {
            lvOk = false
        }
        ret lvOk
    }

    # ── T11 排序后置有序性（O(n²) 检查循环全量降级）───────
    static void bubbleSortImpl( Array<Int32> pA, Int32 pN )
    {
        Int32 lvI = 0
        while lvI < pN - 1
        {
            Int32 lvJ = 0
            while lvJ < pN - 1 - lvI
            {
                Int32 lvCur = pA[lvJ]
                Int32 lvNext = lvJ + 1
                Int32 lvNxt = pA[lvNext]
                if lvCur > lvNxt
                {
                    pA[lvJ] = lvNxt
                    Int32 lvJ2 = lvJ + 1
                    pA[lvJ2] = lvCur
                }
                lvJ = lvJ + 1
            }
            lvI = lvI + 1
        }
    }

    static void bubbleSort( Array<Int32> pA, Int32 pN ) throws
    {
        TheoremProbe.bubbleSortImpl( pA, pN )
        # ensures（定理本体）：∀i<j: a[i] <= a[j]
        Int32 lvI = 0
        while lvI < pN - 1
        {
            Int32 lvCur = pA[lvI]
            Int32 lvJ = lvI + 1
            while lvJ < pN
            {
                Int32 lvVj = pA[lvJ]
                if lvCur > lvVj
                {
                    throw Err.ContractEnsure
                }
                lvJ = lvJ + 1
            }
            lvI = lvI + 1
        }
    }

    static bool verifyT11( Int32 pN )
    {
        bool lvOk = false
        label lvBody
        {
            Array<Int32> lvA = Array<Int32>( 64 )
            Int32 lvI = 0
            while lvI < pN
            {
                Int32 lvV = ( lvI * 37 + 11 ) % 50
                lvA[lvI] = lvV
                lvI = lvI + 1
            }
            TheoremProbe.bubbleSort( lvA, pN )
            lvOk = true
        }
        catch lvE
        {
            lvOk = false
        }
        ret lvOk
    }

    # ── T12 2×2 整数矩阵乘法结合律 ────────────────────────
    static void mat2Mul( Array<Int64> pX, Array<Int64> pY, Array<Int64> pO )
    {
        Int32 lvI0 = 0
        Int32 lvI1 = 1
        Int32 lvI2 = 2
        Int32 lvI3 = 3
        Int64 lvA = pX[lvI0]
        Int64 lvB = pX[lvI1]
        Int64 lvC = pX[lvI2]
        Int64 lvD = pX[lvI3]
        Int64 lvE = pY[lvI0]
        Int64 lvF = pY[lvI1]
        Int64 lvG = pY[lvI2]
        Int64 lvH = pY[lvI3]
        pO[lvI0] = lvA * lvE + lvB * lvG
        pO[lvI1] = lvA * lvF + lvB * lvH
        pO[lvI2] = lvC * lvE + lvD * lvG
        pO[lvI3] = lvC * lvF + lvD * lvH
    }

    static bool mat2Eq( Array<Int64> pX, Array<Int64> pY )
    {
        Int32 lvSame = 0
        Int32 lvI0 = 0
        Int64 lvX0 = pX[lvI0]
        Int64 lvY0 = pY[lvI0]
        if lvX0 == lvY0
        {
            lvSame = lvSame + 1
        }
        Int32 lvI1 = 1
        Int64 lvX1 = pX[lvI1]
        Int64 lvY1 = pY[lvI1]
        if lvX1 == lvY1
        {
            lvSame = lvSame + 1
        }
        Int32 lvI2 = 2
        Int64 lvX2 = pX[lvI2]
        Int64 lvY2 = pY[lvI2]
        if lvX2 == lvY2
        {
            lvSame = lvSame + 1
        }
        Int32 lvI3 = 3
        Int64 lvX3 = pX[lvI3]
        Int64 lvY3 = pY[lvI3]
        if lvX3 == lvY3
        {
            lvSame = lvSame + 1
        }
        ret lvSame == 4
    }

    static bool verifyT12()
    {
        bool lvOk = false
        label lvBody
        {
            Array<Int64> lvX = Array<Int64>( 4 )
            Array<Int64> lvY = Array<Int64>( 4 )
            Array<Int64> lvZ = Array<Int64>( 4 )
            Array<Int64> lvTmp = Array<Int64>( 4 )
            Array<Int64> lvLhs = Array<Int64>( 4 )
            Array<Int64> lvRhs = Array<Int64>( 4 )
            Int32 lvI0 = 0
            Int32 lvI1 = 1
            Int32 lvI2 = 2
            Int32 lvI3 = 3
            lvX[lvI0] = 1
            lvX[lvI1] = 2
            lvX[lvI2] = 3
            lvX[lvI3] = 4
            lvY[lvI0] = 5
            lvY[lvI1] = 6
            lvY[lvI2] = 7
            lvY[lvI3] = 8
            lvZ[lvI0] = 2
            lvZ[lvI1] = 0
            lvZ[lvI2] = 1
            lvZ[lvI3] = 3

            TheoremProbe.mat2Mul( lvX, lvY, lvTmp )
            TheoremProbe.mat2Mul( lvTmp, lvZ, lvLhs )
            TheoremProbe.mat2Mul( lvY, lvZ, lvTmp )
            TheoremProbe.mat2Mul( lvX, lvTmp, lvRhs )
            lvOk = TheoremProbe.mat2Eq( lvLhs, lvRhs )
        }
        catch lvE
        {
            lvOk = false
        }
        ret lvOk
    }

    # ── T12 对照：基于 Math.Matrix 类的结合律（Float32 误差界）──
    static bool verifyT12Matrix()
    {
        bool lvOk = false
        label lvBody
        {
            Matrix lvX = Matrix( 2, 2 )
            lvX.put( 0, 0, 1.0f )
            lvX.put( 0, 1, 2.0f )
            lvX.put( 1, 0, 3.0f )
            lvX.put( 1, 1, 4.0f )

            Matrix lvY = Matrix( 2, 2 )
            lvY.put( 0, 0, 5.0f )
            lvY.put( 0, 1, 6.0f )
            lvY.put( 1, 0, 7.0f )
            lvY.put( 1, 1, 8.0f )

            Matrix lvZ = Matrix( 2, 2 )
            lvZ.put( 0, 0, 2.0f )
            lvZ.put( 0, 1, 0.0f )
            lvZ.put( 1, 0, 1.0f )
            lvZ.put( 1, 1, 3.0f )

            Matrix lvXy = lvX.mul( lvY )
            Matrix lvLhs = lvXy.mul( lvZ )
            Matrix lvYz = lvY.mul( lvZ )
            Matrix lvRhs = lvX.mul( lvYz )

            Int32 lvSame = 0
            Int32 lvR = 0
            while lvR < 2
            {
                Int32 lvC = 0
                while lvC < 2
                {
                    Float32 lvA = lvLhs.at( lvR, lvC )
                    Float32 lvB = lvRhs.at( lvR, lvC )
                    Float32 lvD = lvA - lvB
                    if lvD < 0.0f
                    {
                        lvD = 0.0f - lvD
                    }
                    if lvD < 0.0001f
                    {
                        lvSame = lvSame + 1
                    }
                    lvC = lvC + 1
                }
                lvR = lvR + 1
            }
            lvOk = lvSame == 4
        }
        catch lvE
        {
            lvOk = false
        }
        ret lvOk
    }

    static void fun()
    {
        Console.println( "===== Theorem probe =====" )
        TheoremProbe.pass = 0
        TheoremProbe.fail = 0

        TheoremProbe.th( "T1 add-exchange", TheoremProbe.verifyT1( 3, 5 ) )
        TheoremProbe.th( "T2 abs-mul-hom", TheoremProbe.verifyT2b( -7, 9 ) )
        TheoremProbe.th( "T3 clamp-idem", TheoremProbe.verifyT3( 42, 0, 10 ) )
        TheoremProbe.th( "T4 distrib", TheoremProbe.verifyT4( 6, 7, 8 ) )
        TheoremProbe.th( "T5 mod-hom", TheoremProbe.verifyT5( 123, 456, 97 ) )
        TheoremProbe.th( "T6 gcd-div", TheoremProbe.verifyT6( 1071, 462 ) )
        TheoremProbe.th( "T7 bezout", TheoremProbe.verifyT7( 240, 46 ) )
        TheoremProbe.th( "T8 powmod", TheoremProbe.verifyT8( 7, 13, 1000 ) )
        TheoremProbe.th( "T9 binsearch", TheoremProbe.verifyT9( 17 ) )
        TheoremProbe.th( "T9 binsearch-miss", TheoremProbe.verifyT9( 18 ) )
        TheoremProbe.th( "T10 newton-sqrt", TheoremProbe.verifyT10( 2.0d ) )
        TheoremProbe.th( "T11 sorted", TheoremProbe.verifyT11( 8 ) )
        TheoremProbe.th( "T12 mat2-assoc", TheoremProbe.verifyT12() )
        TheoremProbe.th( "T12 matrix-assoc", TheoremProbe.verifyT12Matrix() )

        Console.println( "theorems pass=" + TheoremProbe.pass.toString() + " fail=" + TheoremProbe.fail.toString() )
    }
}
