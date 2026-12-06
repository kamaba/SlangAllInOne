
# ============================================================================
# Std/Text/Excel.sl —— Excel 双向交换门面（SpreadsheetML 2003 XML + CSV 互通）
#
# 为什么新建本类（doc/27 D0 准则：确无对应类才允许新建，须注释说明）：
#   1) 全库检索无任何 Excel 读写能力：BaseCsv 只认 CSV 文本（分隔符/转义
#      语义），BaseXml 只是泛型树门面（无表格语义），二者均无法承载
#      「Excel 双击可开」的结构化交换；
#   2) Excel 交换 = BOM/分隔符嗅探（已按复用准则落在 BaseCsv.parseAuto /
#      toCsvExcel）+ SpreadsheetML XML 的结构化发射/解析——后者是全新职责，
#      无既有类可扩展（塞进 BaseXml 会把表格语义混入泛型树门面，职责不清）；
#   3) 门面模式（_path 关联 + load/readFrom/save/saveAs）与 Text.Csv /
#      Text.Xml 完全同构，用户零学习成本。
# 交换格式（doc/27 D2）：SpreadsheetML 2003 XML（.xls 方言）——纯文本
# 单文件、Excel 2003+ 原生可开；不做 .xlsx（zip 容器多 part，VM 无解压能力）。
# 单元格统一存字符串形态（与 VM CSV 解析产出一致，getFloat/getStr 双通道
# 可读）；Number/String 类型经文本嗅探判定（doc/27 D12）。
# 典型用法：
#   Excel e = Excel.fromCsvText( "name,age\nalice,30" )
#   e.saveAs( "out.xls" )                  # Excel 可直接打开
#   Excel e2 = Excel.load( "out.xls" )      # 按内容自动路由 XML/CSV
#   e2.getStrByName( 0, "age", "" )
# ============================================================================
public class Text.Excel extends BaseCsv
{
    #当前关联的文件路径（load/readFrom/saveAs 成功时记录，save()/reload() 依据它读写）
    string _path = ""

    # ---- 静态工厂 ----
    #从 CSV 文本构建（自动嗅探 BOM 与分隔符，见 BaseCsv.parseAuto）
    public static Excel fromCsvText( string csvText )
    {
        Excel result = new()
        if csvText == null || csvText.length == 0
        {
            ret result
        }
        BaseCsv parsed = BaseCsv.parseAuto( csvText )
        result._table = parsed._table
        result._delimiter = parsed._delimiter
        ret result
    }

    #从 SpreadsheetML 2003 XML 文本构建；内容非法返回空实例
    public static Excel fromExcelXml( string xmlText )
    {
        Excel result = new()
        result.parseExcelXml( xmlText )
        ret result
    }

    #读取文件并解析（按内容自动路由：剥 BOM 后首字节 '<' 走 SpreadsheetML，
    #否则按 CSV 自动嗅探）；文件不可读返回空实例
    public static Excel load( string path )
    {
        Excel result = new()
        result.readFrom( path )
        ret result
    }

    # ---- 实例文件操作 ----
    #从文件读取并整体替换当前表（自动路由 XML/CSV）；文件不可读返回 false
    public bool readFrom( string path )
    {
        if path == null || path.length == 0
        {
            ret false
        }
        #文件不存在直接失败（ReadAllText 对缺失文件可能返回空串而非 null，需显式检查）
        if !SystemFileExists( path )
        {
            ret false
        }
        string text = SystemFileReadAllText( path )
        if text == null
        {
            ret false
        }
        if this.readText( text )
        {
            this._path = path
            ret true
        }
        ret false
    }

    #按文本内容自动路由解析（XML 或 CSV）并整体替换当前表
    public bool readText( string text )
    {
        if text == null || text.length == 0
        {
            ret false
        }
        string body = text
        #剥 UTF-8 BOM（SpreadsheetML 与 Excel 导出 CSV 都可能携带）
        if body.length >= 3
        {
            if SystemStringCharCodeAt( body, 0 ) == 239 && SystemStringCharCodeAt( body, 1 ) == 187 && SystemStringCharCodeAt( body, 2 ) == 191
            {
                body = SystemStringRange( body, 3, body.length )
            }
        }
        #首字节 '<' → SpreadsheetML；否则按 CSV 处理
        if SystemStringCharCodeAt( body, 0 ) == 60
        {
            ret this.parseExcelXml( body )
        }
        BaseCsv parsed = BaseCsv.parseAuto( body )
        this._table = parsed._table
        this._delimiter = parsed._delimiter
        ret true
    }

    #按关联路径重新加载
    public bool reload()
    {
        if this._path == null || this._path.length == 0
        {
            ret false
        }
        ret this.readFrom( this._path )
    }

    #以 SpreadsheetML XML 写回关联路径；未关联路径返回 false
    public bool save()
    {
        if this._path == null || this._path.length == 0
        {
            ret false
        }
        ret SystemFileWriteAllText( this._path, this.toExcelXml() )
    }

    #以 SpreadsheetML XML 写入指定路径并记录为关联路径
    public bool saveAs( string path )
    {
        if path == null || path.length == 0
        {
            ret false
        }
        if !SystemFileWriteAllText( path, this.toExcelXml() )
        {
            ret false
        }
        this._path = path
        ret true
    }

    #另存为 Excel 友好 CSV（BOM + CRLF，见 BaseCsv.toCsvExcel）并记录关联路径；
    #与 load 的 CSV 路由构成「另存 → 编辑 → 回读」完整环
    public bool saveAsCsv( string path )
    {
        if path == null || path.length == 0
        {
            ret false
        }
        if !SystemFileWriteAllText( path, this.toCsvExcel() )
        {
            ret false
        }
        this._path = path
        ret true
    }

    # ---- SpreadsheetML 2003 序列化 ----
    #序列化为 SpreadsheetML 2003 XML（默认工作表名 Sheet1）
    public string toExcelXml()
    {
        ret this.toExcelXml( "Sheet1" )
    }

    #序列化为 SpreadsheetML 2003 XML（Excel 2003+ 可直接打开的 .xls 方言）。
    #首行固定发射表头行（保持 CSV 的 hasHeader 语义）；数据行单元格按文本
    #嗅探标 Number/String（D12）；文本位 XML 转义由 _xmlEscape 完成。
    public string toExcelXml( string sheetName )
    {
        if sheetName == null || sheetName.length == 0
        {
            sheetName = "Sheet1"
        }
        Int32 cols = this.columnCount
        Int32 rows = this.rowCount
        StringBuilder sb = StringBuilder()
        sb.write( "<?xml version=\"1.0\"?>\n" )
        sb.write( "<?mso-application progid=\"Excel.Sheet\"?>\n" )
        sb.write( "<Workbook xmlns=\"urn:schemas-microsoft-com:office:spreadsheet\"" )
        sb.write( " xmlns:ss=\"urn:schemas-microsoft-com:office:spreadsheet\">\n" )
        sb.write( " <Worksheet ss:Name=\"" )
        sb.write( Excel._xmlEscape( sheetName ) )
        sb.write( "\">\n" )
        sb.write( "  <Table>\n" )
        #表头行
        Array<string> names = this.columnNames()
        sb.write( "   <Row>" )
        Int32 c = 0
        while c < cols
        {
            sb.write( "<Cell><Data ss:Type=\"String\">" )
            sb.write( Excel._xmlEscape( names[c] ) )
            sb.write( "</Data></Cell>" )
            c += 1
        }
        sb.write( "</Row>\n" )
        #数据行
        Int32 r = 0
        while r < rows
        {
            sb.write( "   <Row>" )
            c = 0
            while c < cols
            {
                string cell = this.getStr( r, c, "" )
                sb.write( "<Cell><Data ss:Type=\"" )
                if Excel._isNumeric( cell )
                {
                    sb.write( "Number" )
                }
                else
                {
                    sb.write( "String" )
                }
                sb.write( "\">" )
                sb.write( Excel._xmlEscape( cell ) )
                sb.write( "</Data></Cell>" )
                c += 1
            }
            sb.write( "</Row>\n" )
            r += 1
        }
        sb.write( "  </Table>\n" )
        sb.write( " </Worksheet>\n" )
        sb.write( "</Workbook>\n" )
        ret sb.toString()
    }

    # ---- SpreadsheetML 2003 解析 ----
    #解析 SpreadsheetML 2003 XML 并整体替换当前表。
    #遍历 Workbook/Worksheet/Table/Row/Cell/Data（BaseXml 弱类型树：属性
    #孩子以 "@" 前缀混排，逐孩子经 isElement 过滤）；单元格统一按文本入库
    #（与 CSV 解析产出同形态，getFloat/getStr 双通道可读）；首 Row 作表头；
    #稀疏 ss:Index 简化忽略（doc/27 定案的简单语义）。
    public bool parseExcelXml( string xmlText )
    {
        if xmlText == null || xmlText.length == 0
        {
            ret false
        }
        BaseXml xml = BaseXml( xmlText )
        TreeNode<string> root = xml.root
        if root == null || root._name != "Workbook"
        {
            ret false
        }
        TreeNode<string> sheet = root.childByName( "Worksheet" )
        if sheet == null
        {
            ret false
        }
        TreeNode<string> tbl = sheet.childByName( "Table" )
        if tbl == null
        {
            ret false
        }
        Table fresh = new()
        bool headerDone = false
        Int32 totalRows = tbl.childCount
        Int32 ri = 0
        while ri < totalRows
        {
            TreeNode<string> rowNode = tbl.childAt( ri )
            ri += 1
            if BaseXml.isElement( rowNode ) == false || rowNode._name != "Row"
            {
                continue
            }
            Int32 cellCount = rowNode.childCount
            if headerDone == false
            {
                #首 Row 作表头：Cell 元素逐个 addColumn，空名补 col{n}
                Int32 ci = 0
                Int32 col = 0
                while ci < cellCount
                {
                    TreeNode<string> cellNode = rowNode.childAt( ci )
                    if BaseXml.isElement( cellNode ) && cellNode._name == "Cell"
                    {
                        string v = Excel._cellText( cellNode )
                        col += 1
                        if v == null || v.length == 0
                        {
                            v = "col" + SystemConvertString( col )
                        }
                        fresh.addColumn( v )
                    }
                    ci += 1
                }
                headerDone = true
            }
            else
            {
                #数据行：先补一行 null 再逐 Cell 填值（列数截断防越界）
                Int32 rowIdx = fresh.newRow()
                Int32 ci = 0
                Int32 col = 0
                while ci < cellCount && col < fresh.columnCount
                {
                    TreeNode<string> cellNode = rowNode.childAt( ci )
                    if BaseXml.isElement( cellNode ) && cellNode._name == "Cell"
                    {
                        fresh.setValue( rowIdx, col, Excel._cellText( cellNode ) )
                        col += 1
                    }
                    ci += 1
                }
            }
        }
        this._table = fresh
        this._delimiter = ","
        ret true
    }

    # ---- 关联文件信息 ----
    #当前关联的文件路径（未关联为空串）
    get string path()
    {
        ret this._path
    }
    #关联文件是否存在
    get bool fileExists()
    {
        if this._path == null || this._path.length == 0
        {
            ret false
        }
        ret SystemFileExists( this._path )
    }
    #关联文件大小（字节；未关联或不存在为 0）
    public Int64 fileSize()
    {
        if this._path == null || this._path.length == 0
        {
            ret 0
        }
        ret SystemFileGetSize( this._path )
    }

    # ---- 私有辅助 ----
    #Cell 节点 → 文本（取 Data 孩子的 _value；缺失/无文本为空串）
    static string _cellText( TreeNode<string> cellNode )
    {
        if cellNode == null
        {
            ret ""
        }
        TreeNode<string> dataNode = cellNode.childByName( "Data" )
        if dataNode == null || dataNode._value == null
        {
            ret ""
        }
        ret dataNode._value
    }

    #纯数字文本判定（负号起头可选、小数点至多 1 个、其余须为数字）。
    #为什么类内实现：VM 无 Float.parse、无 SystemStringReplace，单元格
    #Number/String 判定只能字节扫描——照 Server/Request._isNumeric 的
    #纯 SL 模式（doc/27 D12 统一类型嗅探）
    static bool _isNumeric( string text )
    {
        if text == null
        {
            ret false
        }
        Int32 n = SystemStringLength( text )
        if n == 0
        {
            ret false
        }
        Int32 i = 0
        if SystemStringCharCodeAt( text, 0 ) == 45
        {
            i = 1
            if n == 1
            {
                ret false
            }
        }
        Int32 dots = 0
        while i < n
        {
            Int32 c = SystemStringCharCodeAt( text, i )
            if c >= 48 && c <= 57
            {
                i += 1
            }
            elif c == 46
            {
                dots += 1
                if dots > 1
                {
                    ret false
                }
                i += 1
            }
            else
            {
                ret false
            }
        }
        ret true
    }

    #XML 文本转义（& < > " '）。为什么手写：VM 无 SystemStringReplace，
    #只能逐字节扫描重建（StringBuilder 拼接）
    static string _xmlEscape( string text )
    {
        if text == null || text.length == 0
        {
            ret ""
        }
        StringBuilder sb = StringBuilder()
        Int32 n = text.length
        Int32 i = 0
        while i < n
        {
            Int32 c = SystemStringCharCodeAt( text, i )
            if c == 38
            {
                sb.write( "&amp;" )
            }
            elif c == 60
            {
                sb.write( "&lt;" )
            }
            elif c == 62
            {
                sb.write( "&gt;" )
            }
            elif c == 34
            {
                sb.write( "&quot;" )
            }
            elif c == 39
            {
                sb.write( "&apos;" )
            }
            else
            {
                sb.write( SystemStringRange( text, i, i + 1 ) )
            }
            i += 1
        }
        ret sb.toString()
    }
}
