# =========================================================================
# Std/RData/RTable.sl —— R 风格快速二维表（r5 升级版）
#
# 定位：R 语义的「快速构建 + cell 编辑 + CSV/Excel 联动」数据面板。
# 结构（doc/27 D3 双通道收敛）：
#   _csv  BaseCsv 活引用 = 数据权威（表头 + 数据行，VM Table 内核）；
#   _cols List<RVector>  = 数值列的类型化投影（getFloat 读权威表生成）；
#   _names List<string>  = 表头镜像（与 _csv 列同步维护）。
#   任何 cell/行列写入只改 _csv，然后按列重建投影 —— 数据永远只有一份，
#   修复旧版 _text 全量重解析的性能坑（旧 stringAt/stringsOf 每次调用
#   BaseCsv.parse(this._text) 整表重扫）。
# 不保存嵌套泛型（List<List<string>> 会触发 Front 解析错误，doc/26 实证）。
# 文件读写用 Std 侧已登记的 SystemFile* 系统调用；不新增原生依赖。
# =========================================================================

public class RData.RTable
{
    List<string> _names = null
    List<RVector> _cols = null
    BaseCsv _csv = null

    # ---- 基础构造 ----
    #空骨架表（R 的 data.frame() 起手式）：零列零行，随后 addNumericColumn/addFactorColumn 纵向生长
    public static RTable frame()
    {
        ret RTable.create( List<string>() )
    }

    #按表头建空表（r5：同步建 BaseCsv 权威表，表头即 CSV 首行；拷贝入参避免外部共享引用）
    public static RTable create( List<string> names )
    {
        RTable t = new()
        t._names = List<string>()
        t._cols = List<RVector>()
        BaseCsv fresh = new()
        Int32 i = 0
        while i < names.length
        {
            string n = names._getItem_( i )
            t._names.add( n )
            fresh.addColumn( n )
            t._cols.add( RVector.create( List<Float32>() ) )
            i = i + 1
        }
        t._csv = fresh
        ret t
    }

    #从 CSV 文本构建（r5：保留解析结果为活引用，不再丢弃后靠 _text 反复重解析）
    public static RTable fromCsvText( string text )
    {
        ret RTable._fromCsv( BaseCsv.parse( text ) )
    }

    #从 CSV 文件构建（r5：补 SystemFileExists 前置检查，缺失文件返回空表而非静默解析空串）
    public static RTable fromCsvFile( string path )
    {
        if path == null || path.length == 0
        {
            ret RTable.create( List<string>() )
        }
        if !SystemFileExists( path )
        {
            ret RTable.create( List<string>() )
        }
        ret RTable.fromCsvText( SystemFileReadAllText( path ) )
    }

    #从扁平数组按行列填充建矩阵（R 的 matrix()；byRow=true 行优先，false 列优先；越界补 0）
    #为什么添加：RTable 原先只能从 CSV 建表，缺 R matrix() 这种「数组直转二维」的快速构造通道
    public static RTable matrix( List<Float32> flat, Int32 rows, Int32 cols, bool byRow )
    {
        List<string> names = List<string>()
        Int32 c = 0
        while c < cols
        {
            names.add( "V" + SystemConvertString( c + 1 ) )
            c = c + 1
        }
        RTable t = RTable.create( names )
        if rows <= 0 || cols <= 0
        {
            ret t
        }
        Int32 r = 0
        while r < rows
        {
            Int32 rowIdx = t._csv.table.newRow()
            c = 0
            while c < cols
            {
                Int32 src = 0
                if byRow
                {
                    src = r * cols + c
                }
                else
                {
                    src = c * rows + r
                }
                Float32 v = 0.0f
                if flat != null
                {
                    if src >= 0 && src < flat.length
                    {
                        v = flat._getItem_( src )
                    }
                }
                t._csv.setValue( rowIdx, c, SystemConvertString( v ) )
                c = c + 1
            }
            r = r + 1
        }
        t._rebuildAllColumns()
        ret t
    }

    #从已解析 BaseCsv 组装（活引用直接挂载；fromCsvText/head 复用）
    static RTable _fromCsv( BaseCsv csv )
    {
        RTable t = new()
        t._csv = csv
        t._names = List<string>()
        t._cols = List<RVector>()
        Array<string> header = csv.table.columnNames()
        Int32 c = 0
        while c < header.length
        {
            t._names.add( header._getItem_( c ) )
            c = c + 1
        }
        c = 0
        while c < t._names.length
        {
            t._cols.add( t._rebuildColumn( c ) )
            c = c + 1
        }
        ret t
    }

    #投影重建：按列从权威表 getFloat 重扫出 RVector（cell/行列写入后的同步通道）
    RVector _rebuildColumn( Int32 col )
    {
        List<Float32> nums = List<Float32>()
        Int32 r = 0
        while r < this._csv.rowCount
        {
            nums.add( SystemConvertFloat32( this._csv.table.getFloat( r, col, 0.0f ) ) )
            r = r + 1
        }
        ret RVector.create( nums )
    }

    #全列重建（跨列位移/整行变动后用）
    void _rebuildAllColumns()
    {
        Int32 c = 0
        while c < this._names.length
        {
            this._cols._setItem_( c, this._rebuildColumn( c ) )
            c = c + 1
        }
    }

    #行列双落在界内才可写
    bool _inRange( Int32 row, Int32 col )
    {
        if this._csv == null { ret false }
        if row < 0 || row >= this.rowCount() { ret false }
        if col < 0 || col >= this.columnCount() { ret false }
        ret true
    }

    # ---- 基本信息 ----
    public Int32 columnCount()
    {
        if this._names == null { ret 0 }
        ret this._names.length
    }

    public Int32 rowCount()
    {
        if this._csv == null { ret 0 }
        ret this._csv.rowCount
    }

    public string nameAt( Int32 index )
    {
        if this._names == null { ret "" }
        if index < 0 || index >= this._names.length { ret "" }
        ret this._names._getItem_( index )
    }

    public Int32 columnIndex( string name )
    {
        Int32 i = 0
        while i < this.columnCount()
        {
            if this.nameAt( i ) == name { ret i }
            i = i + 1
        }
        ret -1
    }

    public bool has( string name )
    {
        ret this.columnIndex( name ) >= 0
    }

    #数值列视图（RVector 投影；无该列返回 null）
    public RVector column( Int32 index )
    {
        if this._cols == null { ret null }
        if index < 0 || index >= this._cols.length { ret null }
        ret this._cols._getItem_( index )
    }

    public RVector columnByName( string name )
    {
        Int32 index = this.columnIndex( name )
        if index < 0 { ret null }
        ret this.column( index )
    }

    #数据权威表只读出口（跨类/引擎桥接用；cell 写入一律走 setCell 族）
    get BaseCsv csv()
    {
        ret this._csv
    }

    # ---- 字符串读取（r5：读活引用零重解析，替代旧版每次 BaseCsv.parse(this._text)）----
    public string stringAt( Int32 col, Int32 row )
    {
        if this._csv == null { ret "" }
        if col < 0 || col >= this._csv.columnCount { ret "" }
        if row < 0 || row >= this._csv.rowCount { ret "" }
        ret this._csv.table.getStr( row, col, "" )
    }

    public List<string> stringsOf( Int32 col )
    {
        List<string> res = List<string>()
        if this._csv == null { ret res }
        if col < 0 || col >= this._csv.columnCount { ret res }
        Int32 row = 0
        while row < this._csv.rowCount
        {
            res.add( this._csv.table.getStr( row, col, "" ) )
            row = row + 1
        }
        ret res
    }

    # ---- cell 读取（r5 新增：R 的 df[r,c] 取值通道；数值走 getFloat，文本走 getStr）----
    public Float32 cell( Int32 row, Int32 col )
    {
        if !this._inRange( row, col ) { ret 0.0f }
        ret SystemConvertFloat32( this._csv.table.getFloat( row, col, 0.0f ) )
    }

    public string cellStr( Int32 row, Int32 col )
    {
        if !this._inRange( row, col ) { ret "" }
        ret this._csv.table.getStr( row, col, "" )
    }

    # ---- cell 写入（r5 新增：双写语义 —— 权威表格子 + 按列重建投影）----
    #为什么添加：旧版 RTable 只读，无法承担 R 的 df[r,c] <- v 编辑职责
    public void setCell( Int32 row, Int32 col, Float32 v )
    {
        if !this._inRange( row, col ) { ret }
        this._csv.setValue( row, col, SystemConvertString( v ) )
        this._cols._setItem_( col, this._rebuildColumn( col ) )
    }

    public void setCellStr( Int32 row, Int32 col, string s )
    {
        if !this._inRange( row, col ) { ret }
        if s == null { s = "" }
        this._csv.setValue( row, col, s )
        this._cols._setItem_( col, this._rebuildColumn( col ) )
    }

    # ---- 插入 cell（r5 新增：Excel 式位移插入；行/列尾溢出丢弃）----
    #insertCellRight：目标行内 col 右侧整体右移一格，(row,col) 落入新值
    public bool insertCellRight( Int32 row, Int32 col, string s )
    {
        if !this._inRange( row, col ) { ret false }
        if s == null { s = "" }
        Int32 last = this.columnCount() - 1
        Int32 c = last
        while c > col
        {
            this._csv.setValue( row, c, this._csv.getValue( row, c - 1 ) )
            c = c - 1
        }
        this._csv.setValue( row, col, s )
        this._rebuildAllColumns()
        ret true
    }

    #insertCellDown：目标列内 row 下方整体下移一格，(row,col) 落入新值
    public bool insertCellDown( Int32 col, Int32 row, string s )
    {
        if !this._inRange( row, col ) { ret false }
        if s == null { s = "" }
        Int32 last = this.rowCount() - 1
        Int32 r = last
        while r > row
        {
            this._csv.setValue( r, col, this._csv.getValue( r - 1, col ) )
            r = r - 1
        }
        this._csv.setValue( row, col, s )
        this._cols._setItem_( col, this._rebuildColumn( col ) )
        ret true
    }

    # ---- 行列级编辑（r5 新增：R 的 insert/remove 行列职责，同步维护表头镜像与投影）----
    #插入整行（数值行；row 允许 == rowCount 追加到末尾；不足列宽补空）
    public void insertRow( Int32 row, List<Float32> values )
    {
        if this._csv == null { ret }
        if row < 0 || row > this._csv.rowCount { ret }
        Int32 width = this.columnCount()
        Array<Object> rowData = Array<Object>( width )
        Int32 i = 0
        while i < width
        {
            Float32 v = 0.0f
            if values != null
            {
                if i < values.length
                {
                    v = values._getItem_( i )
                }
            }
            rowData._setItem_( i, SystemConvertString( v ) )
            i = i + 1
        }
        this._csv.insertRow( row, rowData )
        this._rebuildAllColumns()
    }

    public void removeRow( Int32 row )
    {
        if this._csv == null { ret }
        if row < 0 || row >= this._csv.rowCount { ret }
        this._csv.removeRowAt( row )
        this._rebuildAllColumns()
    }

    #在 col 位置插入空列（含表头；各行在 col 处获得空格，右侧列名/投影顺移）
    public void insertColumn( Int32 col, string name )
    {
        if this._csv == null { ret }
        if col < 0 || col > this.columnCount() { ret }
        if name == null { name = "" }
        this._csv.insertColumn( col, name )
        this._names.insert( col, name )
        this._cols.insert( col, this._rebuildColumn( col ) )
    }

    public void removeColumn( Int32 col )
    {
        if this._csv == null { ret }
        if col < 0 || col >= this.columnCount() { ret }
        this._csv.removeColumnAt( col )
        this._names.removeAt( col )
        this._cols.removeAt( col )
    }

    # ---- 追加列（r5 新增：frame() 起手后的纵向生长；短列自动补 0/空，多出部分自动扩行）----
    #为什么添加：旧版建列只能整表重建，缺 R data.frame 逐列拼装的通道
    public RTable addNumericColumn( string name, List<Float32> values )
    {
        Int32 col = this.columnCount()
        this._csv.addColumn( name )
        this._names.add( name )
        Int32 n = 0
        if values != null { n = values.length }
        Int32 r = 0
        while r < n
        {
            if r >= this._csv.rowCount
            {
                this._csv.table.newRow()
            }
            Float32 v = values._getItem_( r )
            this._csv.setValue( r, col, SystemConvertString( v ) )
            r = r + 1
        }
        this._cols.add( this._rebuildColumn( col ) )
        ret this
    }

    #追加分类列（文本落表；数值投影全 0，分类语义经 factor(col) 取 RFactor 视图）
    public RTable addFactorColumn( string name, List<string> labels )
    {
        Int32 col = this.columnCount()
        this._csv.addColumn( name )
        this._names.add( name )
        Int32 n = 0
        if labels != null { n = labels.length }
        Int32 r = 0
        while r < n
        {
            if r >= this._csv.rowCount
            {
                this._csv.table.newRow()
            }
            string s = labels._getItem_( r )
            if s == null { s = "" }
            this._csv.setValue( r, col, s )
            r = r + 1
        }
        this._cols.add( this._rebuildColumn( col ) )
        ret this
    }

    # ---- 因子视图 / 列替换 / 取头 ----
    public RFactor factor( Int32 index )
    {
        ret RFactor.fromStrings( this.stringsOf( index ) )
    }

    public RFactor factorByName( string name )
    {
        Int32 index = this.columnIndex( name )
        if index < 0 { ret null }
        ret this.factor( index )
    }

    #整列替换（r5：同步写权威表已有行，保持投影/表双一致；不扩行，沿用旧行为的行数语义）
    public void setNumericColumn( Int32 index, RVector values )
    {
        if this._cols == null { ret }
        if index < 0 || index >= this._cols.length { ret }
        this._cols._setItem_( index, values )
        if this._csv == null || values == null { ret }
        Int32 n = values.length()
        Int32 rows = this.rowCount()
        if n > rows { n = rows }
        Int32 r = 0
        while r < n
        {
            this._csv.setValue( r, index, SystemConvertString( values.at( r ) ) )
            r = r + 1
        }
    }

    public RTable head( Int32 count )
    {
        if this._csv == null { ret RTable.create( List<string>() ) }
        BaseCsv cloned = this._csv.cloneRange( 0, count, 0, this.columnCount() )
        ret RTable._fromCsv( cloned )
    }

    # ---- CSV/Excel 联动出口（r5 新增：表实例一站式落盘）----
    #导出 CSV 文本（VM 序列化：表头 + 转义；活引用直接吐，零重解析）
    public string toCsvText()
    {
        if this._csv == null { ret "" }
        ret this._csv.toCsv()
    }

    #为什么添加：RTable 原先只进不出，缺 write.csv() 的文件出口
    public bool saveCsv( string path )
    {
        if path == null || path.length == 0 { ret false }
        if this._csv == null { ret false }
        ret SystemFileWriteAllText( path, this.toCsvText() )
    }

    #SpreadsheetML 2003 XML（Excel 直开；发射器唯一实现放在 Text.Excel，此处只做桥接——D0 复用优先）
    public string toExcelXml( string sheetName )
    {
        Text.Excel ex = Text.Excel.fromCsvText( this.toCsvText() )
        ret ex.toExcelXml( sheetName )
    }

    public bool saveExcel( string path )
    {
        if path == null || path.length == 0 { ret false }
        if this._csv == null { ret false }
        ret SystemFileWriteAllText( path, this.toExcelXml( "Sheet1" ) )
    }
}
