# =========================================================================
# SimCsvExcelTest —— CSV/Excel 双向交换底座（第 26 套，doc/27 P4）
#
# 覆盖（全程无头断言，临时文件用毕即删）：
#   1. BaseCsv.parseAuto 嗅探（经 Text.Excel.fromCsvText 薄包装）：
#      逗号 / 分号分隔 + UTF-8 BOM 剥离
#   2. BaseCsv.toCsvExcel：前 3 字节 BOM(239/187/191) + CRLF 行尾
#   3. Text.Excel：toExcelXml 类型判定（Number/String）+ XML 转义
#      + fromExcelXml roundtrip（转义还原 + 表头映射）
#   4. 落盘环：Csv.saveAsExcelCsv→loadAuto 回读 / Excel.saveAs(XML)→load
#      内容自动路由 / Excel.saveAsCsv(BOM)→load 回读
#   5. RTable.saveExcel → Excel.load roundtrip
# =========================================================================

import Std;

public class SimCsvExcelTest
{
    static Int32 _pass = 0
    static Int32 _fail = 0

    static void check( bool cond, string msg )
    {
        if cond
        {
            _pass = _pass + 1
        }
        else
        {
            _fail = _fail + 1
            Console.println( "[FAIL] " + msg )
        }
    }

    static Int32 passCount()
    {
        ret _pass
    }

    static Int32 failCount()
    {
        ret _fail
    }

    # 简易子串查找（同 SimStatsPlotTest 模式；SL String 无 indexOf）
    static Int32 indexOfSub( string s, string sub )
    {
        Int32 n = s.length
        Int32 m = sub.length
        if m == 0 || n < m
        {
            ret -1
        }
        Int32 i = 0
        while i <= n - m
        {
            Int32 j = 0
            while j < m
            {
                if SystemStringCharCodeAt( s, i + j ) != SystemStringCharCodeAt( sub, j )
                {
                    j = m + 1
                }
                j = j + 1
            }
            if j == m
            {
                ret i
            }
            i = i + 1
        }
        ret -1
    }

    public static void run()
    {
        # 清理上次运行可能残留的临时文件（缺失时删除无害）
        SystemFileDelete( "tmp_sim_csv_excel_1.csv" )
        SystemFileDelete( "tmp_sim_csv_excel_2.csv" )
        SystemFileDelete( "tmp_sim_csv_excel_3.csv" )
        SystemFileDelete( "tmp_sim_csv_excel_4.xls" )
        SystemFileDelete( "tmp_sim_csv_excel_5.csv" )
        SystemFileDelete( "tmp_sim_csv_excel_6.xls" )

        Console.println( "  [CsvExcel] parseAuto sniff: comma / semicolon / BOM" )
        Text.Excel plain = Text.Excel.fromCsvText( "a,b\n1,2\n3,4" )
        check( plain.rowCount == 2 && plain.columnCount == 2, "parseAuto comma shape" )
        check( plain.getStrByName( 1, "b", "" ) == "4", "parseAuto comma cell" )
        Text.Excel semi = Text.Excel.fromCsvText( "a;b\n1;2\n3;4" )
        check( semi.columnCount == 2, "parseAuto semicolon sniff" )
        check( semi.getStrByName( 0, "b", "" ) == "2", "parseAuto semicolon cell" )
        # BOM 前缀：严格 parse 会把 BOM 并入首列名，parseAuto 必须剥离
        string bomPrefix = SystemStringSetChar( "   ", 0, 239 )
        bomPrefix = SystemStringSetChar( bomPrefix, 1, 187 )
        bomPrefix = SystemStringSetChar( bomPrefix, 2, 191 )
        Text.Excel withBom = Text.Excel.fromCsvText( bomPrefix + "a,b\n1,2" )
        check( withBom.getColumnIndex( "a" ) == 0, "parseAuto strips UTF-8 BOM" )
        check( withBom.rowCount == 1, "parseAuto BOM row count" )

        Console.println( "  [CsvExcel] toCsvExcel: BOM bytes + CRLF" )
        Text.Csv tc = new()
        tc.addColumn( "a" )
        tc.addColumn( "b" )
        tc.newRow()
        tc.newRow()
        tc.setValue( 0, 0, "1" )
        tc.setValue( 0, 1, "2" )
        tc.setValue( 1, 0, "3" )
        tc.setValue( 1, 1, "4" )
        string excelCsv = tc.toCsvExcel()
        check( SystemStringCharCodeAt( excelCsv, 0 ) == 239, "toCsvExcel BOM byte 0" )
        check( SystemStringCharCodeAt( excelCsv, 1 ) == 187, "toCsvExcel BOM byte 1" )
        check( SystemStringCharCodeAt( excelCsv, 2 ) == 191, "toCsvExcel BOM byte 2" )
        check( SimCsvExcelTest.indexOfSub( excelCsv, "\r\n" ) >= 0, "toCsvExcel uses CRLF" )

        Console.println( "  [CsvExcel] Excel xml: type sniff / escape / roundtrip" )
        Text.Excel ex = Text.Excel.fromCsvText( "name,val\n<a&b,90.5\nalice,hello" )
        string xml = ex.toExcelXml( "S1" )
        check( SimCsvExcelTest.indexOfSub( xml, "ss:Name=\"S1\"" ) >= 0, "toExcelXml sheet name" )
        check( SimCsvExcelTest.indexOfSub( xml, "ss:Type=\"Number\">90.5<" ) >= 0, "toExcelXml numeric cell" )
        check( SimCsvExcelTest.indexOfSub( xml, "ss:Type=\"String\">hello<" ) >= 0, "toExcelXml string cell" )
        check( SimCsvExcelTest.indexOfSub( xml, "&lt;a&amp;b<" ) >= 0, "toExcelXml escapes header text" )
        Text.Excel rt = Text.Excel.fromExcelXml( xml )
        check( rt.rowCount == 2 && rt.columnCount == 2, "fromExcelXml shape" )
        check( rt.getStr( 0, 0, "" ) == "<a&b", "fromExcelXml unescapes text" )
        check( rt.getStr( 0, 1, "" ) == "90.5", "fromExcelXml keeps numeric text" )
        check( rt.getStrByName( 1, "name", "" ) == "alice", "fromExcelXml header mapping" )

        Console.println( "  [CsvExcel] file roundtrips" )
        check( SystemFileWriteAllText( "tmp_sim_csv_excel_1.csv", "a,b\n1,2\n3,4" ), "write source csv" )
        Text.Csv c1 = Text.Csv.loadAuto( "tmp_sim_csv_excel_1.csv" )
        check( c1.rowCount == 2, "loadAuto plain csv" )
        check( c1.saveAsExcelCsv( "tmp_sim_csv_excel_2.csv" ), "saveAsExcelCsv writes" )
        Text.Csv c2 = Text.Csv.loadAuto( "tmp_sim_csv_excel_2.csv" )
        check( c2.rowCount == 2 && c2.getStr( 1, 0, "" ) == "3" && c2.getStr( 1, 1, "" ) == "4", "excel csv reload equal" )
        check( c2.path == "tmp_sim_csv_excel_2.csv", "saveAsExcelCsv records path" )
        check( c2.saveAs( "tmp_sim_csv_excel_3.csv" ), "saveAs plain" )
        check( c2.fileExists, "csv fileExists" )
        check( c2.fileSize() > 0, "csv fileSize" )

        Text.Excel e1 = Text.Excel.fromCsvText( "x,y\n1,hello\n2,world" )
        check( e1.saveAs( "tmp_sim_csv_excel_4.xls" ), "excel saveAs xml" )
        Text.Excel e2 = Text.Excel.load( "tmp_sim_csv_excel_4.xls" )
        check( e2.rowCount == 2, "excel load routes xml" )
        check( e2.getStr( 0, 0, "" ) == "1" && e2.getStr( 1, 1, "" ) == "world", "excel xml roundtrip values" )
        check( e2.getFloatByName( 0, "x", 0.0d ) == 1.0d, "excel xml numeric channel" )
        check( e2.saveAsCsv( "tmp_sim_csv_excel_5.csv" ), "excel saveAsCsv bom" )
        Text.Excel e3 = Text.Excel.load( "tmp_sim_csv_excel_5.csv" )
        check( e3.rowCount == 2 && e3.getStr( 1, 0, "" ) == "2", "excel csv reload after bom save" )

        Console.println( "  [CsvExcel] RTable.saveExcel roundtrip" )
        RData.RTable t = RData.RTable.fromCsvText( "city,sales,profit\n1,10,2.5\n2,20,3.0" )
        check( t.saveExcel( "tmp_sim_csv_excel_6.xls" ), "RTable saveExcel" )
        Text.Excel e4 = Text.Excel.load( "tmp_sim_csv_excel_6.xls" )
        check( e4.rowCount == 2 && e4.columnCount == 3, "RTable excel roundtrip shape" )
        check( e4.getStrByName( 0, "sales", "" ) == "10", "RTable excel roundtrip sales" )
        check( e4.getStrByName( 1, "profit", "" ) == "3.0", "RTable excel roundtrip profit" )
        check( e4.getFloatByName( 1, "sales", 0.0d ) == 20.0d, "RTable excel numeric channel" )

        # 清理临时文件
        SystemFileDelete( "tmp_sim_csv_excel_1.csv" )
        SystemFileDelete( "tmp_sim_csv_excel_2.csv" )
        SystemFileDelete( "tmp_sim_csv_excel_3.csv" )
        SystemFileDelete( "tmp_sim_csv_excel_4.xls" )
        SystemFileDelete( "tmp_sim_csv_excel_5.csv" )
        SystemFileDelete( "tmp_sim_csv_excel_6.xls" )

        Console.println( "SimCsvExcelTest PASS=" + passCount() + " FAIL=" + failCount() )
    }
}
