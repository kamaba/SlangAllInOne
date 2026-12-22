@Nickname("Mat")
public class Matrix
{
    # 行主序存储：_data[row * cols + col]
    Array<Float32> _data = null
    public Int32 rows = 0
    public Int32 cols = 0

    # ── 原生下沉开关（2026-12-22）────────────────────────
    # true  = det / inverse / norm / trace / emul / allFinite / colOf / rowOf
    #         走 C 系统方法（array_system_method.c）
    # false = 走纯 SL 参考实现（对应 *SL 方法），用于交叉校验
    public static bool nativeEnabled = true

    # ── 构造 ─────────────────────────────────────────────
    public void _init_( Int32 _rows, Int32 _cols )
    {
        this.rows = _rows
        this.cols = _cols
        this._data = Array<Float32>( _rows * _cols )
        # 系统级批量清零（一次调用替代逐元素循环）
        SystemArrayFillValue( this._data, 0, _rows * _cols, 0.0f )
    }

    public void _init_( Int32 _rows, Int32 _cols, Array<Float32> values )
    {
        this.rows = _rows
        this.cols = _cols
        # 系统级拷贝（保留 Float32 元素类型，生成新数组不与源共享存储）
        this._data = SystemArrayCopy( values, _rows * _cols )
    }

    # ── 索引访问 ─────────────────────────────────────────
    override Float32 _getItem_( int index )
    {
        ret this._data[index]
    }

    override void _setItem_( int index, Float32 value )
    {
        this._data[index] = value
    }

    public Float32 getValue( int row, int col )
    {
        ret this._data[ row * this.cols + col ]
    }

    public void setValue( int row, int col, Float32 value )
    {
        this._data[ row * this.cols + col ] = value
    }

    public Int32 count()
    {
        ret this.rows * this.cols
    }

    public bool isSquare()
    {
        ret this.rows == this.cols
    }

    # ── 运算符重载 ───────────────────────────────────────
    override Matrix _add_( Matrix b )
    {
        if this.rows != b.rows || this.cols != b.cols
        {
            ret this
        }
        Matrix r = Matrix( this.rows, this.cols )
        # 系统级批量加：r[i] = a[i] + b[i]
        SystemArrayAddFloat32( this._data, b._data, r._data, this.count() )
        ret r
    }

    override Matrix _sub_( Matrix b )
    {
        if this.rows != b.rows || this.cols != b.cols
        {
            ret this
        }
        Matrix r = Matrix( this.rows, this.cols )
        # 系统级批量减：r[i] = a[i] - b[i]
        SystemArraySubFloat32( this._data, b._data, r._data, this.count() )
        ret r
    }

    override Matrix _mul_( Object obj1 )
    {
        if obj1 is Matrix b
        {
            if this.cols != b.rows
            {
                ret this
            }
            Matrix r = Matrix( this.rows, b.cols )
            # 系统级矩阵乘：r[i*cols+j] = Σ_t a[i*k+t] * b[t*cols+j]
            SystemMathMatMulFloat32( this._data, b._data, r._data, this.rows, b.cols, this.cols )
            ret r
        }
        if obj1 is Float32 s
        {
            Matrix r = Matrix( this.rows, this.cols )
            # 系统级批量标量乘：r[i] = a[i] * s
            SystemArrayMulFloat32( this._data, s, r._data, this.count() )
            ret r
        }
        ret this
    }

    override bool _eq_( Matrix b )
    {
        if this.rows != b.rows || this.cols != b.cols
        {
            ret false
        }
        # 系统级逐元素精确比较
        ret SystemArrayEqualsFloat32( this._data, b._data, this.count() )
    }

    override bool _ne_( Matrix b )
    {
        ret !this._eq_( b )
    }

    # ── 矩阵运算 ─────────────────────────────────────────
    public Matrix transpose()
    {
        Matrix r = Matrix( this.cols, this.rows )
        # 系统级转置：r[j*rows+i] = a[i*cols+j]
        SystemMathTransposeFloat32( this._data, r._data, this.rows, this.cols )
        ret r
    }

    public Matrix clone()
    {
        Matrix r = Matrix( this.rows, this.cols )
        # 系统级拷贝（保留 Float32 元素类型，不与源共享存储）
        r._data = SystemArrayCopy( this._data, this.count() )
        ret r
    }

    # 方阵：取子式（去掉 row / col）
    Matrix minorMatrix( int row, int col )
    {
        Matrix r = Matrix( this.rows - 1, this.cols - 1 )
        int ri = 0
        int i = 0
        while i < this.rows
        {
            if i == row
            {
                i++
                continue
            }
            int rj = 0
            int j = 0
            while j < this.cols
            {
                if j == col
                {
                    j++
                    continue
                }
                r.setValue( ri, rj, this.getValue( i, j ) )
                rj++
                j++
            }
            ri++
            i++
        }
        ret r
    }

    # 方阵行列式（递归展开，仅适合小规模）
    public Float32 determinant()
    {
        if !this.isSquare()
        {
            ret 0.0f
        }
        if this.rows == 1
        {
            ret this.getValue( 0, 0 )
        }
        if this.rows == 2
        {
            ret this.getValue( 0, 0 ) * this.getValue( 1, 1 ) - this.getValue( 0, 1 ) * this.getValue( 1, 0 )
        }

        Float32 acc = 0.0f
        int col = 0
        while col < this.cols
        {
            Float32 signValue = 1.0f
            if col % 2 == 1
            {
                signValue = -1.0f
            }
            # this 调用结果不能直接链式 .method()，拆成局部变量
            Matrix minor = this.minorMatrix( 0, col )
            acc = acc + signValue * this.getValue( 0, col ) * minor.determinant()
            col++
        }
        ret acc
    }

    public bool isInvertible()
    {
        ret this.isSquare() && this.det() != 0.0f
    }

    # ── 静态工厂 ─────────────────────────────────────────
    public static Matrix identity( Int32 n )
    {
        Matrix r = Matrix( n, n )
        int i = 0
        while i < n
        {
            r.setValue( i, i, 1.0f )
            i++
        }
        ret r
    }

    public static Matrix zero( Int32 rows, Int32 cols )
    {
        ret Matrix( rows, cols )
    }

    override string toString()
    {
        # SystemArrayToString 输出 "[1,2,3]"（逗号分隔无空格，与 Array.toString 格式一致）
        ret "Matrix(" + this.rows.toString() + "x" + this.cols.toString() + ")" + SystemArrayToString( this._data )
    }

    # ── 2026-12-22 扩展（v0.2 M4，纯 SL）──────────────────────────────
    # 设计依据：csimple_lang/md/SLang-数据验证与矩阵公式设计.md §4.2
    # 约定：维度不匹配 / 非方阵 / 奇异 → 返回 null（不改既有 _add_/_mul_ 的历史行为）
    #       标量返回方法（trace/det/norm）无法返回 null，非方阵时 trace/det 返回 0

    # 元素访问别名（getValue/setValue 保留不动，兼容既有消费方）
    public Float32 at( Int32 row, Int32 col )
    {
        ret this.getValue( row, col )
    }

    public void put( Int32 row, Int32 col, Float32 value )
    {
        this.setValue( row, col, value )
    }

    # 内部存储引用（行主序，长度 rows*cols）
    public Array<Float32> raw()
    {
        ret this._data
    }

    # determinant 短名；nativeEnabled 时走 C（LU 分解 O(n^3)），否则走递归展开
    public Float32 det()
    {
        if Matrix.nativeEnabled
        {
            if !this.isSquare()
            {
                ret 0.0f
            }
            ret SystemMathMatrixDetFloat32( this._data, this.rows )
        }
        ret this.determinant()
    }

    # 方阵迹；非方阵返回 0
    public Float32 trace()
    {
        if Matrix.nativeEnabled
        {
            if !this.isSquare()
            {
                ret 0.0f
            }
            ret SystemMathMatrixTraceFloat32( this._data, this.rows )
        }
        ret this.traceSL()
    }

    # 纯 SL 参考实现
    public Float32 traceSL()
    {
        if !this.isSquare()
        {
            ret 0.0f
        }
        Float32 lvAcc = 0.0f
        Int32 lvI = 0
        while lvI < this.rows
        {
            lvAcc = lvAcc + this.getValue( lvI, lvI )
            lvI = lvI + 1
        }
        ret lvAcc
    }

    # Frobenius 范数
    public Float32 norm()
    {
        if Matrix.nativeEnabled
        {
            ret SystemMathMatrixNormFloat32( this._data, this.count() )
        }
        ret this.normSL()
    }

    # 纯 SL 参考实现
    public Float32 normSL()
    {
        Float32 lvAcc = 0.0f
        Int32 lvN = this.count()
        Int32 lvI = 0
        while lvI < lvN
        {
            Float32 lvV = this._data[lvI]
            lvAcc = lvAcc + lvV * lvV
            lvI = lvI + 1
        }
        Float64 lvD = lvAcc.toFloat64()
        Float64 lvS = Mathd.sqrt( lvD )
        ret lvS.toFloat32()
    }

    # 全元素有限（无 NaN / Inf）：有限数 v-v == 0
    public bool allFinite()
    {
        if Matrix.nativeEnabled
        {
            ret SystemMathMatrixAllFiniteFloat32( this._data, this.count() )
        }
        ret this.allFiniteSL()
    }

    # 纯 SL 参考实现
    public bool allFiniteSL()
    {
        Int32 lvN = this.count()
        Int32 lvI = 0
        while lvI < lvN
        {
            Float32 lvV = this._data[lvI]
            Float32 lvZ = lvV - lvV
            if lvZ != 0.0f
            {
                ret false
            }
            lvI = lvI + 1
        }
        ret true
    }

    # 矩阵乘（维度不符 → null；既有 _mul_ 仍返回 this）
    public Matrix mul( Matrix b )
    {
        if this.cols != b.rows
        {
            ret null
        }
        Matrix lvR = Matrix( this.rows, b.cols )
        SystemMathMatMulFloat32( this._data, b._data, lvR._data, this.rows, b.cols, this.cols )
        ret lvR
    }

    # 逐元素乘（区别于矩阵乘；维度不符 → null）
    public Matrix emul( Matrix b )
    {
        if this.rows != b.rows
        {
            ret null
        }
        if this.cols != b.cols
        {
            ret null
        }
        if Matrix.nativeEnabled
        {
            Matrix lvR = Matrix( this.rows, this.cols )
            SystemMathMatrixEmulFloat32( this._data, b._data, lvR._data, this.count() )
            ret lvR
        }
        ret this.emulSL( b )
    }

    # 纯 SL 参考实现
    public Matrix emulSL( Matrix b )
    {
        if this.rows != b.rows
        {
            ret null
        }
        if this.cols != b.cols
        {
            ret null
        }
        Matrix lvR = Matrix( this.rows, this.cols )
        Int32 lvN = this.count()
        Int32 lvI = 0
        while lvI < lvN
        {
            Float32 lvV = this._data[lvI]
            Float32 lvW = b._data[lvI]
            lvR._data[lvI] = lvV * lvW
            lvI = lvI + 1
        }
        ret lvR
    }

    # 列切片（返回新 Matrix，非零拷贝视图）；越界 → null
    # 方法名用 colOf/rowOf：既有 minorMatrix 已占用 row/col 作为参数名
    public Matrix colOf( Int32 j )
    {
        if j < 0
        {
            ret null
        }
        if j >= this.cols
        {
            ret null
        }
        if Matrix.nativeEnabled
        {
            Matrix lvR = Matrix( this.rows, 1 )
            SystemMathMatrixColFloat32( this._data, lvR._data, this.rows, this.cols, j )
            ret lvR
        }
        ret this.colOfSL( j )
    }

    # 纯 SL 参考实现
    public Matrix colOfSL( Int32 j )
    {
        if j < 0
        {
            ret null
        }
        if j >= this.cols
        {
            ret null
        }
        Matrix lvR = Matrix( this.rows, 1 )
        Int32 lvI = 0
        while lvI < this.rows
        {
            lvR.setValue( lvI, 0, this.getValue( lvI, j ) )
            lvI = lvI + 1
        }
        ret lvR
    }

    # 行切片；越界 → null
    public Matrix rowOf( Int32 i )
    {
        if i < 0
        {
            ret null
        }
        if i >= this.rows
        {
            ret null
        }
        if Matrix.nativeEnabled
        {
            Matrix lvR = Matrix( 1, this.cols )
            SystemMathMatrixRowFloat32( this._data, lvR._data, this.rows, this.cols, i )
            ret lvR
        }
        ret this.rowOfSL( i )
    }

    # 纯 SL 参考实现
    public Matrix rowOfSL( Int32 i )
    {
        if i < 0
        {
            ret null
        }
        if i >= this.rows
        {
            ret null
        }
        Matrix lvR = Matrix( 1, this.cols )
        Int32 lvJ = 0
        while lvJ < this.cols
        {
            lvR.setValue( 0, lvJ, this.getValue( i, lvJ ) )
            lvJ = lvJ + 1
        }
        ret lvR
    }

    # 高斯-约旦求逆；非方阵或奇异 → null
    public Matrix inverse()
    {
        if !this.isSquare()
        {
            ret null
        }
        if Matrix.nativeEnabled
        {
            Matrix lvOut = Matrix( this.rows, this.rows )
            bool lvOk = SystemMathMatrixInverseFloat32( this._data, lvOut._data, this.rows )
            if !lvOk
            {
                ret null
            }
            ret lvOut
        }
        ret this.inverseSL()
    }

    # 纯 SL 参考实现（高斯-约旦，|主元| < 1e-6 判奇异）
    public Matrix inverseSL()
    {
        if !this.isSquare()
        {
            ret null
        }
        Int32 lvN = this.rows
        Int32 lvM = lvN * 2
        Array<Float32> lvAug = Array<Float32>( lvN * lvM )

        # 构造增广矩阵 [A | I]
        Int32 lvI = 0
        while lvI < lvN
        {
            Int32 lvJ = 0
            while lvJ < lvN
            {
                Int32 lvIdx = lvI * lvM + lvJ
                lvAug[lvIdx] = this.getValue( lvI, lvJ )
                lvJ = lvJ + 1
            }
            Int32 lvK = 0
            while lvK < lvN
            {
                Int32 lvIdx2 = lvI * lvM + lvN + lvK
                lvAug[lvIdx2] = 0.0f
                if lvK == lvI
                {
                    lvAug[lvIdx2] = 1.0f
                }
                lvK = lvK + 1
            }
            lvI = lvI + 1
        }

        Int32 lvC = 0
        while lvC < lvN
        {
            # 选主元（按绝对值）
            Int32 lvPiv = lvC
            Int32 lvP0 = lvC * lvM + lvC
            Float32 lvBest = lvAug[lvP0]
            Float32 lvAbsBest = lvBest
            if lvAbsBest < 0.0f
            {
                lvAbsBest = 0.0f - lvAbsBest
            }
            Int32 lvR = lvC + 1
            while lvR < lvN
            {
                Int32 lvIdxR = lvR * lvM + lvC
                Float32 lvV = lvAug[lvIdxR]
                Float32 lvAbs = lvV
                if lvAbs < 0.0f
                {
                    lvAbs = 0.0f - lvAbs
                }
                if lvAbs > lvAbsBest
                {
                    lvAbsBest = lvAbs
                    lvPiv = lvR
                }
                lvR = lvR + 1
            }
            if lvAbsBest < 0.000001f
            {
                ret null
            }

            # 交换行
            if lvPiv != lvC
            {
                Int32 lvJ0 = 0
                while lvJ0 < lvM
                {
                    Int32 lvA = lvC * lvM + lvJ0
                    Int32 lvB = lvPiv * lvM + lvJ0
                    Float32 lvT = lvAug[lvA]
                    lvAug[lvA] = lvAug[lvB]
                    lvAug[lvB] = lvT
                    lvJ0 = lvJ0 + 1
                }
            }

            # 主元行归一化
            Int32 lvP = lvC * lvM + lvC
            Float32 lvPivot = lvAug[lvP]
            Int32 lvJ1 = 0
            while lvJ1 < lvM
            {
                Int32 lvX = lvC * lvM + lvJ1
                Float32 lvVal = lvAug[lvX]
                lvAug[lvX] = lvVal / lvPivot
                lvJ1 = lvJ1 + 1
            }

            # 消去其他行
            Int32 lvR2 = 0
            while lvR2 < lvN
            {
                if lvR2 != lvC
                {
                    Int32 lvF = lvR2 * lvM + lvC
                    Float32 lvFactor = lvAug[lvF]
                    if lvFactor != 0.0f
                    {
                        Int32 lvJ2 = 0
                        while lvJ2 < lvM
                        {
                            Int32 lvY = lvR2 * lvM + lvJ2
                            Int32 lvZ = lvC * lvM + lvJ2
                            Float32 lvTop = lvAug[lvZ]
                            Float32 lvCur = lvAug[lvY]
                            lvAug[lvY] = lvCur - lvFactor * lvTop
                            lvJ2 = lvJ2 + 1
                        }
                    }
                }
                lvR2 = lvR2 + 1
            }
            lvC = lvC + 1
        }

        # 提取右半为逆矩阵
        Matrix lvOut = Matrix( lvN, lvN )
        Int32 lvI2 = 0
        while lvI2 < lvN
        {
            Int32 lvJ3 = 0
            while lvJ3 < lvN
            {
                Int32 lvSrc = lvI2 * lvM + lvN + lvJ3
                Float32 lvVal2 = lvAug[lvSrc]
                lvOut.setValue( lvI2, lvJ3, lvVal2 )
                lvJ3 = lvJ3 + 1
            }
            lvI2 = lvI2 + 1
        }
        ret lvOut
    }
}
