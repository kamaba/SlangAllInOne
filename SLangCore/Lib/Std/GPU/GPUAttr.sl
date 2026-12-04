public class GPUAttr extends Attribute
{
    # GPUAttr（Device Compute）属性 - 标注方法为 GPU kernel
    # 用法:
    #   @GPUAttr()                        使用全部默认值
    #   @GPUAttr( 32, 32 )                指定 tile 尺寸
    #   @GPUAttr( 32, 32, 4, 0 )          tile 尺寸 + tileNum + groupId
    #   @GPUAttr( 32, 32, 4, 0, 16, 16, 1, 256, 1, 1, 0, 0, "kernel" )  全参
    # 编译中（Compiling）生效: 标注在成员函数上, 由 MLIRExporter 发射 gpu.module/gpu.func,
    # host 侧发射 gpu.launch 调度逻辑
    # 命名说明: 类名避开命名空间 GPU 同名遮蔽（旧类名 GPU 裸名解析会命中命名空间节点）

    # ---- Tile 分块参数（矩阵分块计算） ----

    # tile 宽度（列方向元素数）
    private Int32 _tileSizeWidth = 16

    # tile 高度（行方向元素数）
    private Int32 _tileSizeHeight = 16

    # tile 总数（一维展开的 tile 编号上限，0 = 按 grid*block 自动推导）
    private Int32 _tileNum = 0

    # 工作组 id（多 kernel 协作时的分组编号，0 = 默认组）
    private Int32 _groupId = 0

    # ---- Launch 网格参数（CUDA grid/block 语义） ----

    # grid 维度（block 数量）
    private Int32 _gridDimX = 1
    private Int32 _gridDimY = 1
    private Int32 _gridDimZ = 1

    # block 维度（每 block 线程数）
    private Int32 _blockDimX = 256
    private Int32 _blockDimY = 1
    private Int32 _blockDimZ = 1

    # 每 block 动态共享内存字节数
    private Int32 _sharedMemorySize = 0

    # 目标设备编号（多 GPU 时选择）
    private Int32 _deviceId = 0

    # kernel 符号名（空 = 使用方法名）
    private string _kernelName = ""

    # ---- 解析后的发射配置（_enter_ 归一化产物）----

    # grid 维度 X（<=0 = 自动：host 侧按最外层 for 循环上界推导 gx = ceil(bound / blockDimX)）
    private Int32 _resolvedGridDimX = 0

    # grid 维度 Y/Z（归一化后恒 >= 1）
    private Int32 _resolvedGridDimY = 1
    private Int32 _resolvedGridDimZ = 1

    # block 维度（归一化后恒 >= 1；X 缺省 256）
    private Int32 _resolvedBlockDimX = 256
    private Int32 _resolvedBlockDimY = 1
    private Int32 _resolvedBlockDimZ = 1

    # 解析后的 kernel 符号名（空入参 → 宿主方法名；经符号清洗）
    private string _resolvedKernelName = ""

    # 无参构造: @GPUAttr() 使用全部默认值
    override _init_()
    {
        this._attributeStage = EAttributeStage.Compiling
        this._attributeTargets = EAttributeTarget.Method
    }

    # 全参构造:
    #   @GPUAttr( tileSizeWidth, tileSizeHeight, tileNum, groupId,
    #             gridDimX, gridDimY, gridDimZ, blockDimX, blockDimY, blockDimZ,
    #             sharedMemorySize, deviceId, kernelName )
    _init_( Int32 tileSizeWidth, Int32 tileSizeHeight, Int32 tileNum, Int32 groupId,
            Int32 gridDimX, Int32 gridDimY, Int32 gridDimZ,
            Int32 blockDimX, Int32 blockDimY, Int32 blockDimZ,
            Int32 sharedMemorySize, Int32 deviceId, string kernelName )
    {
        this._tileSizeWidth = tileSizeWidth
        this._tileSizeHeight = tileSizeHeight
        this._tileNum = tileNum
        this._groupId = groupId
        this._gridDimX = gridDimX
        this._gridDimY = gridDimY
        this._gridDimZ = gridDimZ
        this._blockDimX = blockDimX
        this._blockDimY = blockDimY
        this._blockDimZ = blockDimZ
        this._sharedMemorySize = sharedMemorySize
        this._deviceId = deviceId
        this._kernelName = kernelName
        this._attributeStage = EAttributeStage.Compiling
        this._attributeTargets = EAttributeTarget.Method
    }

    # ---- Tile 参数 getter ----
    public get Int32 tileSizeWidth()
    {
        ret this._tileSizeWidth
    }

    public get Int32 tileSizeHeight()
    {
        ret this._tileSizeHeight
    }

    public get Int32 tileNum()
    {
        ret this._tileNum
    }

    public get Int32 groupId()
    {
        ret this._groupId
    }

    # ---- Launch 网格参数 getter ----
    public get Int32 gridDimX()
    {
        ret this._gridDimX
    }

    public get Int32 gridDimY()
    {
        ret this._gridDimY
    }

    public get Int32 gridDimZ()
    {
        ret this._gridDimZ
    }

    public get Int32 blockDimX()
    {
        ret this._blockDimX
    }

    public get Int32 blockDimY()
    {
        ret this._blockDimY
    }

    public get Int32 blockDimZ()
    {
        ret this._blockDimZ
    }

    public get Int32 sharedMemorySize()
    {
        ret this._sharedMemorySize
    }

    public get Int32 deviceId()
    {
        ret this._deviceId
    }

    public get string kernelName()
    {
        ret this._kernelName
    }

    # ---- 解析结果 getter（发射/调度侧优先读本组，缺省语义已在 _enter_ 收口）----

    public get Int32 resolvedGridDimX()
    {
        ret this._resolvedGridDimX
    }

    public get Int32 resolvedGridDimY()
    {
        ret this._resolvedGridDimY
    }

    public get Int32 resolvedGridDimZ()
    {
        ret this._resolvedGridDimZ
    }

    public get Int32 resolvedBlockDimX()
    {
        ret this._resolvedBlockDimX
    }

    public get Int32 resolvedBlockDimY()
    {
        ret this._resolvedBlockDimY
    }

    public get Int32 resolvedBlockDimZ()
    {
        ret this._resolvedBlockDimZ
    }

    public get string resolvedKernelName()
    {
        ret this._resolvedKernelName
    }

    # ---- 归一化辅助（封装发射侧默认值语义，供 _enter_ 统一调用）----

    # 正数回退：v > 0 才生效，否则用 fallback
    # 与 MLIRExporter.GpuMethodEmitter 构造期 blockDim/gridDim 默认语义一致
    # （bx>0?:256、by/bz/gy/gz>0?:1）
    static Int32 _positiveOr( Int32 v, Int32 fallback )
    {
        if v > 0
        {
            ret v
        }
        ret fallback
    }

    # 非负收口：负值视为未指定，归零
    # 用于 tile / groupId / sharedMemorySize / deviceId 等延用参数
    static Int32 _nonNegativeOrZero( Int32 v )
    {
        if v < 0
        {
            ret 0
        }
        ret v
    }

    # kernel 符号清洗：字母/数字/下划线保留，其余替换为 '_'，空串回退 "unknown"
    # 与 MLIRExporter.SanitizeSymbol 同款规则（kernel 符号进入 MLIR/PTX 符号表）
    static string _sanitizeSymbol( string name )
    {
        if name == null || name.length == 0
        {
            ret "unknown"
        }
        string result = ""
        for i = 0, i < name.length, i++
        {
            Int32 c = SystemStringCharCodeAt( name, i )
            # 0-9 / A-Z / a-z / _
            if ( c >= 48 && c <= 57 ) || ( c >= 65 && c <= 90 ) || ( c >= 97 && c <= 122 ) || c == 95
            {
                result = result + name.slice( i, i + 1 )
            }
            else
            {
                result = result + "_"
            }
        }
        ret result
    }

    # ---- attribute 生命周期 ----

    # 装配/发射期触发：把构造入参归一化为发射配置（resolve）
    # 可移动逻辑全部收口在此（发射侧无法直接调用本方法时，仍读原始实参，
    # 规则以本处为准）：
    #   - blockDim X/Y/Z：>0 才生效，否则回退 256/1/1
    #   - gridDim Y/Z：>0 才生效，否则回退 1；gridDimX <=0 保留原值 = 自动推导
    #   - kernelName：空 = 宿主方法名（ownerMemberName 由触发通道注入）经符号清洗
    #   - tile/groupId/sharedMemorySize/deviceId：负值收口归零
    public override Attribute _enter_()
    {
        this._resolvedGridDimX = this._gridDimX
        this._resolvedGridDimY = _positiveOr( this._gridDimY, 1 )
        this._resolvedGridDimZ = _positiveOr( this._gridDimZ, 1 )
        this._resolvedBlockDimX = _positiveOr( this._blockDimX, 256 )
        this._resolvedBlockDimY = _positiveOr( this._blockDimY, 1 )
        this._resolvedBlockDimZ = _positiveOr( this._blockDimZ, 1 )

        string name = this._kernelName
        if name == null || name.length == 0
        {
            name = this.ownerMemberName()
        }
        this._resolvedKernelName = _sanitizeSymbol( name )

        this._tileSizeWidth = _positiveOr( this._tileSizeWidth, 16 )
        this._tileSizeHeight = _positiveOr( this._tileSizeHeight, 16 )
        this._tileNum = _nonNegativeOrZero( this._tileNum )
        this._groupId = _nonNegativeOrZero( this._groupId )
        this._sharedMemorySize = _nonNegativeOrZero( this._sharedMemorySize )
        this._deviceId = _nonNegativeOrZero( this._deviceId )

        ret this
    }

    # 退出回调：发射/装配结束后复位解析态（实例复用场景下 _enter_ 会重新归一化）
    public override void _exit_()
    {
        this._resolvedGridDimX = 0
        this._resolvedGridDimY = 1
        this._resolvedGridDimZ = 1
        this._resolvedBlockDimX = 256
        this._resolvedBlockDimY = 1
        this._resolvedBlockDimZ = 1
        this._resolvedKernelName = ""
    }
}
