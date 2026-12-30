import Std

I64DivEdge
{
    static fun()
    {
        Console.println("===== I64DivEdge start =====")

        # INT64_MIN 构造（字面量不可直接表达，-9223372036854775807L - 1L）
        min = -9223372036854775807L - 1L
        neg1 = -1L
        neg2 = -2L

        # 快路径哨兵：I64×I64 槽（解释器 vm_binary_op_scalar_fast / JIT cg_emit_binary_i64）
        q = min / neg1      # INT64_MIN / -1 → C# unchecked 回绕 → INT64_MIN
        r = min % neg1      # INT64_MIN % -1 → 0
        Console.println("q -> " + q.toString())
        Console.println("r -> " + r.toString())

        # 对照组：常规除/模不受守卫影响
        q2 = min / neg2
        r2 = min % neg2
        Console.println("q2 -> " + q2.toString())
        Console.println("r2 -> " + r2.toString())

        # 慢路径哨兵：I64×I16 混合宽度（快路径 kind 域外 → runtime_value_compute）
        Int16 m16 = -1
        qm = min / m16
        rm = min % m16
        Console.println("qm -> " + qm.toString())
        Console.println("rm -> " + rm.toString())

        # i32 拓宽域对照（INT32_MIN/-1 经 i64 域截断回绕，本就安全）
        i32min = -2147483647 - 1
        i32q = i32min / -1
        i32r = i32min % -1
        Console.println("i32q -> " + i32q.toString())
        Console.println("i32r -> " + i32r.toString())

        # 除零回退（JIT 机器码除零路径曾误发 xor rax,0 恒等——结果应为 0 非 lhs）
        zero = 0
        dz_i64 = min / zero
        dz_i32 = 7 / zero
        dz_m_i64 = min % zero
        dz_m_i32 = 7 % zero
        Console.println("dz_i64 -> " + dz_i64.toString())
        Console.println("dz_i32 -> " + dz_i32.toString())
        Console.println("dz_m_i64 -> " + dz_m_i64.toString())
        Console.println("dz_m_i32 -> " + dz_m_i32.toString())

        # ---- P4a 混合宽度 I32/I64 双方向（JIT 混合内联 ↔ C 快路径 int64 域） ----
        mi32 = -1
        mq1 = min / mi32      # I64 / I32(-1) → 回绕 INT64_MIN
        mr1 = min % mi32      # I64 % I32(-1) → 0
        Console.println("mq1 -> " + mq1.toString())
        Console.println("mr1 -> " + mr1.toString())

        li64 = -1L
        mq2 = i32min / li64    # I32(INT32_MIN) / I64(-1) → 2147483648 截断回 I32
        mr2 = i32min % li64    # → 0
        Console.println("mq2 -> " + mq2.toString())
        Console.println("mr2 -> " + mr2.toString())

        a64 = 100L
        b32 = 7
        xadd1 = a64 + b32      # L=I64 R=I32：107（I64 回写）
        xsub1 = a64 - b32      # 93
        xmul1 = a64 * b32      # 700
        xdiv1 = a64 / b32      # 14
        xmod1 = a64 % b32      # 2
        Console.println("xadd1 -> " + xadd1.toString())
        Console.println("xsub1 -> " + xsub1.toString())
        Console.println("xmul1 -> " + xmul1.toString())
        Console.println("xdiv1 -> " + xdiv1.toString())
        Console.println("xmod1 -> " + xmod1.toString())

        xand1 = a64 & b32      # 100 & 7 = 4
        xor1 = a64 | b32       # 100 | 7 = 103
        xxor1 = a64 ^ b32      # 100 ^ 7 = 99
        xshl1 = a64 << b32     # 100 << 7 = 12800
        xshr1 = a64 >> 2       # 25
        Console.println("xand1 -> " + xand1.toString())
        Console.println("xor1 -> " + xor1.toString())
        Console.println("xxor1 -> " + xxor1.toString())
        Console.println("xshl1 -> " + xshl1.toString())
        Console.println("xshr1 -> " + xshr1.toString())

        yadd1 = b32 + a64      # L=I32 R=I64：107（I32 截断回写）
        ysub1 = b32 - a64      # -93
        ymul1 = b32 * a64      # 700
        ydiv1 = b32 / a64      # 0
        ymod1 = b32 % a64      # 7
        yshl1 = b32 << 2L      # I32 << I64 计数：28
        Console.println("yadd1 -> " + yadd1.toString())
        Console.println("ysub1 -> " + ysub1.toString())
        Console.println("ymul1 -> " + ymul1.toString())
        Console.println("ydiv1 -> " + ydiv1.toString())
        Console.println("ymod1 -> " + ymod1.toString())
        Console.println("yshl1 -> " + yshl1.toString())

        z32 = 0
        mdz1 = a64 / z32       # I64 / I32 除零 → 0
        mdz2 = b32 / 0L        # I32 / I64 除零 → 0
        mdz3 = a64 % z32       # 混合模除零 → 0
        Console.println("mdz1 -> " + mdz1.toString())
        Console.println("mdz2 -> " + mdz2.toString())
        Console.println("mdz3 -> " + mdz3.toString())

        # 热循环：触发 OSR 后混合 I64 += I32 在 JIT 机器码内执行 2e6 次
        bad_mix = 0
        s64m = 0L
        im = 0
        while (im < 2000000)
        {
            s64m += im
            im++
        }
        if (s64m != 1999999000000L) { bad_mix++ }
        Console.println("s64m -> " + s64m.toString())
        Console.println("bad_mix -> " + bad_mix.toString())

        # 反方向热循环：I32 += I64（I32 确定性回绕，仅打印跨态对拍）
        s32m = 0
        jm = 0L
        while (jm < 2000000L)
        {
            s32m += jm
            jm += 1L
        }
        Console.println("s32m -> " + s32m.toString())

        # 热循环：触发 OSR 后 i64 除/模在 JIT 机器码内执行守卫 2e6 次
        bad = 0
        i = 0
        while (i < 2000000)
        {
            q3 = min / neg1
            r3 = min % neg1
            if (q3 != min) { bad++ }
            if (r3 != 0) { bad++ }
            i++
        }
        Console.println("bad -> " + bad.toString())

        Console.println("===== I64DivEdge end =====")
    }
}
