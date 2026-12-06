import SLangQT;
import Std;
import Core;

# ============================================================================
# CsvTableQt —— doc/27 r5 D10 ②：CSV → RTable → QTableWidget 灌数演示
# ----------------------------------------------------------------------------
# 链路：RTable.frame + 挂列（r5 快速构造）→ saveCsv 落盘 → fromCsvFile 回读
#   → QTableWidget.setHeaders（列名逗号串）+ setItem（stringAt 文本通道逐格）
#   → setCellStr 单元格编辑同步表格显示（r5 写通道）。
# 纯 Std + QT 两模块；引擎不参与（D10：引擎不依赖 QT，联动归示例层）。
# ============================================================================
public class CsvTableQt
{
    public static void run()
    {
        Console.println( "CsvTableQt: Std.RData.RTable -> QTableWidget (doc/27 r5 D10)" )

        # 1) r5 快速构造：frame + 因子列 + 数值列（R data.frame 风格）
        RData.RTable t = RData.RTable.frame()
        List<string> city = List<string>()
        city.add( "Beijing" )
        city.add( "Shanghai" )
        city.add( "Shenzhen" )
        city.add( "Hangzhou" )
        t.addFactorColumn( "city", city )

        List<Float32> sales = List<Float32>()
        sales.add( 120.0f )
        sales.add( 150.0f )
        sales.add( 90.0f )
        sales.add( 110.0f )
        t.addNumericColumn( "sales", sales )

        List<Float32> profit = List<Float32>()
        profit.add( 30.0f )
        profit.add( 40.0f )
        profit.add( 18.0f )
        profit.add( 25.0f )
        t.addNumericColumn( "profit", profit )

        # 2) 落盘 → fromCsvFile 回读（D10 演示链路）
        string path = "csvtableqt_demo.csv"
        t.saveCsv( path )
        RData.RTable src = RData.RTable.fromCsvFile( path )

        Int32 rows = src.rowCount()
        Int32 cols = src.columnCount()
        Console.println( "reloaded " + SystemConvertString( rows ) + " rows x " + SystemConvertString( cols ) + " cols from " + path )

        # 3) r5 单元格编辑（写通道）：第 1 行 sales 改 158，随灌数同步进表格
        src.setCellStr( 1, 1, "158" )

        # 4) QT 表格窗：setHeaders + setItem 灌数
        SLang.QApplication app = SLang.QT.newApp()
        SLang.QWidget w = SLang.QT.newWidget( 0 )
        w.setTitle( "Std.RData.RTable -> QTableWidget (doc/27 r5 D10)" )
        w.resize( 560, 240 )

        SLang.QTableWidget grid = SLang.QT.newTableWidget( 0 )
        grid.setRowCount( rows )
        grid.setColumnCount( cols )

        # 表头：列名逗号拼接（setHeaders 接 csv 形态水平表头）
        string headers = ""
        Int32 c = 0
        while c < cols
        {
            if c > 0
            {
                headers = headers + ","
            }
            headers = headers + src.nameAt( c )
            c = c + 1
        }
        grid.setHeaders( headers )

        # 单元格：stringAt(col, row) 原始文本通道逐格灌入
        Int32 r = 0
        while r < rows
        {
            Int32 c2 = 0
            while c2 < cols
            {
                grid.setItem( r, c2, src.stringAt( c2, r ) )
                c2 = c2 + 1
            }
            r = r + 1
        }

        SLang.QVBoxLayout box = SLang.QT.newVBox( 0 )
        box.addWidget( grid )
        w.setLayout( box )
        w.show()

        Console.println( "window shown (sales[1] edited to 158 via setCellStr) - close it to exit" )
        app.exec()

        SystemFileDelete( path )
        Console.println( "demo csv cleaned up; done" )
    }
}
