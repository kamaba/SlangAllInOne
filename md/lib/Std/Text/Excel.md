# Text/Excel.sl

> 源文件：`Text/Excel.sl`（doc/27 r5 新增）

## class `Text.Excel`

- **说明**：Excel 双向交换门面（extends `BaseCsv`）：SpreadsheetML 2003 XML
  （`.xls` XML 方言，Excel 2003+ 双击可开）与 CSV 互通。单元格统一字符串
  形态存储（与 CSV 解析产出一致），`getFloat`/`getStr` 双通道可读；
  Number/String 类型经文本嗅探判定（可完整 parseFloat → Number）。
  门面模式（`_path` 关联 + `load/readFrom/save/saveAs`）与 `Text.Csv` /
  `Text.Xml` 完全同构。
- **典型用法**：

```slang
import Std;

# CSV 文本 → Excel 文件（Excel 可直接打开）
Text.Excel e = Text.Excel.fromCsvText( "name,age\nalice,30\nbob,25\n" )
e.saveAs( "out/sheet.xls" )

# 读回（按内容自动路由 XML / CSV）
Text.Excel e2 = Text.Excel.load( "out/sheet.xls" )
string a1 = e2.getStrByName( 0, "name", "" )     # "alice"
Float64 g = e2.getFloatByName( 0, "age", 0.0 )   # 30

# Excel 友好 CSV 环（BOM + CRLF，Excel「另存 CSV」同款）
e2.saveAsCsv( "out/sheet.csv" )
Text.Excel e3 = Text.Excel.load( "out/sheet.csv" )   # 回读同值
```

| 类型 | 签名 | 说明 |
|------|------|------|
| 方法 | `Excel fromCsvText(string csvText)` | ---- 静态工厂 ---- 从 CSV 文本构建（自动嗅探 BOM 与分隔符） |
| 方法 | `Excel fromExcelXml(string xmlText)` | 从 SpreadsheetML 2003 XML 文本构建；内容非法返回空实例 |
| 方法 | `Excel load(string path)` | 读取文件并解析（按内容自动路由：剥 BOM 后首字节 `<` 走 SpreadsheetML，否则按 CSV 嗅探）；文件不可读返回空实例 |
| 方法 | `bool readFrom(string path)` | ---- 实例文件操作 ---- 从文件读取并整体替换当前表（自动路由 XML/CSV） |
| 方法 | `bool readText(string text)` | 按文本内容自动路由解析（XML 或 CSV）并整体替换当前表 |
| 方法 | `bool reload()` | 按关联路径重新加载 |
| 方法 | `bool save()` | 以 SpreadsheetML XML 写回关联路径；未关联返回 false |
| 方法 | `bool saveAs(string path)` | 以 SpreadsheetML XML 写入指定路径并记录为关联路径 |
| 方法 | `bool saveAsCsv(string path)` | 另存为 Excel 友好 CSV（BOM + CRLF）并记录关联路径；与 `load` 的 CSV 路由构成「另存 → 编辑 → 回读」完整环 |
| 方法 | `string toExcelXml()` | ---- 序列化 ---- SpreadsheetML 2003 XML（默认工作表名 Sheet1） |
| 方法 | `string toExcelXml(string sheetName)` | 同上，指定工作表名；首行固定发射表头行；数据行按文本嗅探标 Number/String；文本位 XML 转义内置 |
| 方法 | `bool parseExcelXml(string xmlText)` | 解析 SpreadsheetML 2003 XML 并整体替换当前表；首 Row 作表头，单元格按文本入库 |
| 字段 | `string _path = ""` | 当前关联的文件路径（load/readFrom/saveAs 成功时记录） |
| 继承 | `BaseCsv` 全量能力 | `rowCount/columnCount/nameAt/getStr/getFloat/getStrByName/getFloatByName/setValue/addColumn/insertRow` 等（见 [Core/DataStruct/BaseCsv.md](../../Core/DataStruct/BaseCsv.md)） |

## 使用技巧 / 注意事项

- **不做 .xlsx**：SpreadsheetML 2003 是纯文本单文件方言；`.xlsx` 是 zip
  多 part 容器（VM 无解压能力，得不偿失）。
- 读侧同时兼容「Excel 另存 CSV（带 BOM）」路径——`load` 按内容路由，
  XML 与 CSV 两条读入共用同一 BaseCsv 内核。
- 单元格统一字符串形态：读数值走 `getFloat*`（无法解析回落缺省值），
  类型判定与 `RTable.saveExcel` / `RFactor` 编码共用同一套嗅探规则。
- 与 `RData.RTable` 的桥：`t.saveExcel(path)` 落盘后 `Text.Excel.load(path)`
  roundtrip 三型（Number/String/Boolean）全等；反向 `Excel → RTable` 走
  `RTable.fromCsvText( e.toCsv() )`（BaseCsv 继承的 CSV 导出）。
