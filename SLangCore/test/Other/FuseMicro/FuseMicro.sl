import Std

FuseMicro
{
    static fun()
    {
        N = 50000000

        # K1: for 计数循环 i++（IR: LoadConstInt8 1 + Convert_I32 + Add，三拍融合目标；步进在 latch BB）
        t = Environment.sys.nowMillis()
        k1 = 0
        for i = 0, i < N, i++
        {
            k1 = i
        }
        t = Environment.sys.nowMillis() - t
        Console.println("K1_i32_counter = " + k1.toString() + "  [" + t.toString() + " ms]")

        # K2: i32 累加变量 s += i（非常量，不融合）+ i++ 步进融合
        t = Environment.sys.nowMillis()
        k2 = 0
        for i = 0, i < N, i++
        {
            k2 += i
        }
        t = Environment.sys.nowMillis() - t
        Console.println("K2_i32_sum_var = " + k2.toString() + "  [" + t.toString() + " ms]")

        # K3: i32 常量累加 s += 1（LoadConstInt32 + Add，两拍融合目标）
        t = Environment.sys.nowMillis()
        k3 = 0
        i3 = 0
        while (i3 < N)
        {
            k3 += 1
            i3++
        }
        t = Environment.sys.nowMillis() - t
        Console.println("K3_i32_sum_const = " + k3.toString() + "  [" + t.toString() + " ms]")

        # K4: i64 常量累加 s += 1L（LoadConstInt64 + Add，两拍；i64 栈槽）
        # 上界用 N64（I64×I64 比较内联），避免混合宽度比较 helper 掩盖加法收益
        N64 = 50000000L
        t = Environment.sys.nowMillis()
        k4 = 0L
        i4 = 0L
        while (i4 < N64)
        {
            k4 += 1L
            i4 += 1L
        }
        t = Environment.sys.nowMillis() - t
        Console.println("K4_i64_sum_const = " + k4.toString() + "  [" + t.toString() + " ms]")

        # K5: 同 K4 但上界为 I32（I64×I32 混合比较落 helper）——P4 混合宽度量化
        t = Environment.sys.nowMillis()
        k5 = 0L
        i5 = 0L
        while (i5 < N)
        {
            k5 += 1L
            i5 += 1L
        }
        t = Environment.sys.nowMillis() - t
        Console.println("K5_i64_mixed_cmp = " + k5.toString() + "  [" + t.toString() + " ms]")

        # K6: I64 累加 += I32 变量（P4a L=I64/R=I32 混合 Add 内联目标；
        # 同 BenchMark DataTypes "s64 += i" 2e6 段，此处 50m 放大）
        t = Environment.sys.nowMillis()
        k6 = 0L
        i6 = 0
        while (i6 < N)
        {
            k6 += i6
            i6++
        }
        t = Environment.sys.nowMillis() - t
        Console.println("K6_i64_sum_i32 = " + k6.toString() + "  [" + t.toString() + " ms]")

        # K7: 反方向 I32 累加 += I64 变量（P4a L=I32/R=I64；I32 确定性回绕）
        t = Environment.sys.nowMillis()
        k7 = 0
        i7 = 0L
        while (i7 < N64)
        {
            k7 += i7
            i7 += 1L
        }
        t = Environment.sys.nowMillis() - t
        Console.println("K7_i32_sum_i64 = " + k7.toString() + "  [" + t.toString() + " ms]")

        # K8: P3 跨 BB pending 常量回归（Levenshtein 故障最小形）：
        # 三元两臂各压整型常量（? 0 : 1），merge label 紧跟 StoreLocal。
        # 旧缺陷下臂尾 const 被延迟到 merge BB 入口补发，跳转路径多压槽，
        # 结果随 JIT/OSR 形态漂移（BenchMark Levenshtein x5000 29008/35000，
        # 正确 15000）。2m 中奇数个数 = 1000000。
        k8 = 0
        i8 = 0
        while (i8 < 2000000)
        {
            k8 += (i8 % 2 == 0 ? 0 : 1)
            i8++
        }
        Console.println("K8_ternary_const_arms = " + k8.toString())

        # K9: 融合 Minus 用作数组下标（a[i - 1]），1..100 求和 0..99 = 4950
        Int32[] arr9 = Array<Int32>.create(100)
        q9 = 0
        while (q9 < 100)
        {
            arr9[q9] = q9
            q9++
        }
        k9 = 0
        i9 = 1
        while (i9 <= 100)
        {
            k9 += arr9[i9 - 1]
            i9++
        }
        Console.println("K9_fused_index_sub = " + k9.toString())

        # K10: 同 K8 但结果先存变量再累加，且两臂取不同非平凡常量；
        # 0..1999999 中非 3 倍数个数 = 1333333
        k10 = 0
        i10 = 0
        while (i10 < 2000000)
        {
            cost10 = (i10 % 3 == 0 ? 10 : 11)
            k10 += cost10
            i10++
        }
        Console.println("K10_ternary_const_arms2 = " + k10.toString())

        Console.println("FuseMicro done")
    }
}
