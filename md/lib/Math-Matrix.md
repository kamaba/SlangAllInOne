# Math.Matrix 使用文档（通用动态矩阵 + 原生下沉）

> 适用版本：Math 模块 `buildVersion = 2`（2026-12-22 起）
> 设计依据：`csimple_lang/md/SLang-数据验证与矩阵公式设计.md` §4.2 / §10.6
> 存储：`Array<Float32>` 行主序（`_data[row * cols + col]`），精度 Float32

## 1. 构造与访问

```slang
import Math;

Matrix m = Matrix( 3, 3 )                 # 全零
Matrix n = Matrix( 2, 2, values )         # 由 Array<Float32> 拷贝构造
Matrix id = Matrix.identity( 4 )
Matrix z  = Matrix.zero( 2, 3 )

m.put( 0, 1, 7.0f )                       # 写入（别名 setValue）
Float32 v = m.at( 0, 1 )                  # 读取（别名 getValue）
Array<Float32> raw = m.raw()              # 内部存储引用（行主序，长度 rows*cols）
Int32 cnt = m.count()                     # rows * cols
bool sq = m.isSquare()
```

运算符：`+` / `-`（维度不符返回 `this`，历史行为）、`*`（矩阵乘或标量乘）、`==` / `!=`（逐元素精确比较）。

## 2. v0.2 新增运算（2026-12-22）

| 方法 | 语义 | 错误策略 |
|---|---|---|
| `det()` | 行列式 | 非方阵 → `0` |
| `trace()` | 迹 | 非方阵 → `0` |
| `norm()` | Frobenius 范数 | 无 |
| `inverse()` | 逆矩阵（高斯-约旦） | 非方阵 / 奇异（`\|主元\| < 1e-6`）→ `null` |
| `mul( b )` | 矩阵乘 | `cols != b.rows` → `null` |
| `emul( b )` | 逐元素乘 | 维度不符 → `null` |
| `colOf( j )` / `rowOf( i )` | 列 / 行切片（返回新 Matrix，非零拷贝视图） | 越界 → `null` |
| `allFinite()` | 全元素有限（无 NaN / Inf） | 无 |
| `isInvertible()` | `isSquare() && det() != 0` | 无 |

`determinant()`（递归展开）保留为纯 SL 参考实现，`det()` 默认走原生 LU。

## 3. 原生下沉与 `nativeEnabled` 开关

`det / trace / norm / inverse / emul / allFinite / colOf / rowOf` 默认走 C 系统方法
（`array_system_method.c` 的 `vm_sys_math_matrix_*`，由 `Math.jsonc` 的 `systemCalls` 声明）。
每个方法都保留纯 SL 参考实现：

| 公开方法 | 纯 SL 参考实现 |
|---|---|
| `det()` | `determinant()` |
| `trace()` / `norm()` / `allFinite()` | `traceSL()` / `normSL()` / `allFiniteSL()` |
| `inverse()` | `inverseSL()` |
| `emul(b)` | `emulSL(b)` |
| `colOf(j)` / `rowOf(i)` | `colOfSL(j)` / `rowOfSL(i)` |

```slang
Matrix.nativeEnabled = false     # 全局切到纯 SL（交叉校验 / 无原生实现环境兜底）
Matrix.nativeEnabled = true      # 恢复原生（默认）
```

实测收益（单次耗时，Debug 解释器 / Release JIT）：

| 运算 | 规模 | 纯 SL | 原生 | 加速比 |
|---|---|---|---|---|
| `inverse` | n=32 | 105.5 ms / 26.3 ms | 0.28 ms / 0.038 ms | ~382× / ~691× |
| `det` | n=7 | 757.6 ms / 79.0 ms | 0.023 ms / 0.005 ms | ~32,900× / ~15,800× |
| `norm` | n=128 | 11.5 ms / 3.1 ms | 0.052 ms / 0.018 ms | ~221× / ~172× |
| `emul` | n=128 | 21.0 ms / 4.5 ms | 0.675 ms / 0.045 ms | ~31× / ~100× |

## 4. 已知坑

- **systemCalls 无 SL 自动 fallback**：原生符号未注册（老 VM 二进制 + 新 Math 模块）时调用会运行期失败，
  不是静默退回纯 SL——需要兜底就显式设 `Matrix.nativeEnabled = false`。
- `colOf` / `rowOf` 返回**新 Matrix**（拷贝），不是零拷贝视图；改返回值不影响原矩阵。
- 维度错误策略**只作用于 v0.2 新增方法**：`+` / `-` / `*` 仍保持"维度不匹配返回 this"的历史行为
  （SimGameEngine / SLangRender 消费方依赖），不要混用两种约定。
- 数值语义：Float32 存储；`det` 用 LU 分解（主元为 0 → 0），与递归展开在小阶上互为印证但**不保证逐位相同**；
  `norm` 为 Float32 累加 → Float64 开方 → 收窄 Float32。
- 性能：下沉后 O(n²) 运算的剩余耗时主要是结果 Matrix 分配（`Array<Float32>(n)` + 清零），
  大规模循环里复用缓冲比继续优化算子更划算。

## 5. 基准工程

`SLangCore/test/MathBench/`（`MathBench.sp` / `MathBench.jsonc` / `MatrixBench.sl`）提供原生 vs 纯 SL
同进程对照（`CMP` 行）与各运算分规模计时（`BENCH` 行），计时用 `OS.Timer.clockMicros()`。
