# RData.RTable —— data.frame 风格列式数据表

CSV 入口 + 列式视图：数值列用 `RVector` 保存，文本经 BaseCsv 活引用按需读取
（r5 起零重解析）。适合把外部数据接进图表，也支持 Excel 双向导出。

## 构造

| 方法 | 签名 | 说明 |
|------|------|------|
| `create` | `static RTable create(List<string> names)` | 建空表，列名由列表给出，各列为空 `RVector`。 |
| `frame` | `static RTable frame()` | r5 快速构造入口：空表 + `addNumericColumn` / `addFactorColumn` 链式挂列（等价 R `data.frame()` 书写体验）。 |
| `matrix` | `static RTable matrix(List<Float32> flat, Int32 rows, Int32 cols, bool byRow)` | r5：向量 → `rows×cols` 矩阵表；`byRow=true` 行填充，false 列填充；列名自动 `V1..Vn`。 |
| `fromCsvText` | `static RTable fromCsvText(string text)` | 解析 CSV 文本；列名取首行，所有列按数值解析。 |
| `fromCsvFile` | `static RTable fromCsvFile(string path)` | 读取文件后调用 `fromCsvText`。 |

```slang
import Std;

string csv = "city,sales,profit\nBeijing,120,30\nShanghai,150,40\n"
RData.RTable t = RData.RTable.fromCsvText( csv )

RData.RVector sales = t.columnByName( "sales" )
RData.RFactor city = t.factorByName( "city" )
string firstCity = t.stringAt( 0, 0 )

# r5 快速构造（R data.frame 风格）
RData.RTable f = RData.RTable.frame()
f.addFactorColumn( "city", cityLabels )
f.addNumericColumn( "sales", salesVals )

# r5 矩阵（2 行 3 列，行填充）
RData.RTable m = RData.RTable.matrix( flat6, 2, 3, true )
```

## 列与单元格

| 方法 | 签名 | 说明 |
|------|------|------|
| `columnCount` | `Int32 columnCount()` | 列数。 |
| `rowCount` | `Int32 rowCount()` | 行数（取第一列长度）。 |
| `nameAt` | `string nameAt(Int32 index)` | 列名；越界返回空串。 |
| `columnIndex` | `Int32 columnIndex(string name)` | 列名下标；找不到返回 -1。 |
| `has` | `bool has(string name)` | 是否含该列。 |
| `column` | `RVector column(Int32 index)` | 按列号取数值列；越界返回 null。 |
| `columnByName` | `RVector columnByName(string name)` | 按列名取数值列。 |
| `stringAt` | `string stringAt(Int32 col, Int32 row)` | 原始 CSV 单元格文本（**参数序 col 在前**）；越界返回空串。 |
| `stringsOf` | `List<string> stringsOf(Int32 col)` | 整列文本副本。 |
| `cell` | `Float32 cell(Int32 row, Int32 col)` | r5：单元格数值（**参数序 row 在前**）；无法解析为 0。 |
| `cellStr` | `string cellStr(Int32 row, Int32 col)` | r5：单元格文本（与 `stringAt` 同值，参数序按 row/col）。 |
| `setCell` | `void setCell(Int32 row, Int32 col, Float32 v)` | r5：写数值通道（双通道同步：文本与数值投影一致）。 |
| `setCellStr` | `void setCellStr(Int32 row, Int32 col, string s)` | r5：写文本通道；`stringAt/cell/cellStr` 三读同步。 |

## 分类列与改写

| 方法 | 签名 | 说明 |
|------|------|------|
| `factor` | `RFactor factor(Int32 index)` | 把某列文本转为因子。 |
| `factorByName` | `RFactor factorByName(string name)` | 按列名转因子。 |
| `setNumericColumn` | `void setNumericColumn(Int32 index, RVector values)` | 替换某列的数值向量。 |
| `addNumericColumn` | `RTable addNumericColumn(string name, List<Float32> values)` | r5：挂数值列（返回自身可链式）。 |
| `addFactorColumn` | `RTable addFactorColumn(string name, List<string> labels)` | r5：挂因子列（文本进 BaseCsv，编码进 RFactor）。 |
| `head` | `RTable head(Int32 count)` | 返回只含前 count 行的新表。 |

## 行列编辑（r5，Excel 风格位移语义）

| 方法 | 签名 | 说明 |
|------|------|------|
| `insertRow` | `void insertRow(Int32 row, List<Float32> values)` | 在 row 处插入整行（短行补 0）。 |
| `removeRow` | `void removeRow(Int32 row)` | 删除整行。 |
| `insertColumn` | `void insertColumn(Int32 col, string name)` | 在 col 处插入空列。 |
| `removeColumn` | `void removeColumn(Int32 col)` | 删除整列。 |
| `insertCellRight` | `bool insertCellRight(Int32 row, Int32 col, string s)` | 插入单元格：同行右侧右移、行尾丢弃（Excel 语义）。 |
| `insertCellDown` | `bool insertCellDown(Int32 col, Int32 row, string s)` | 插入单元格：整列下移、末行丢弃（**参数序 col 在前**）。 |

## 导出（r5：CSV / Excel）

| 方法 | 签名 | 说明 |
|------|------|------|
| `toCsvText` | `string toCsvText()` | 全表导出 CSV 文本（引号/逗号/换行走 BaseCsv 转义）。 |
| `saveCsv` | `bool saveCsv(string path)` | 落盘 CSV。 |
| `toExcelXml` | `string toExcelXml(string sheetName)` | 导出 SpreadsheetML 2003 XML（`.xls` XML 方言，Excel 可直接打开）。 |
| `saveExcel` | `bool saveExcel(string path)` | 落盘 Excel XML 文件（可用 `Text.Excel.load` 回读）。 |

```slang
# roundtrip：构造 → 编辑 → 导出 → 回读值全等
RData.RTable t2 = RData.RTable.fromCsvText( t.toCsvText() )
t.saveExcel( "out/sheet.xls" )    # Text.Excel.load( "out/sheet.xls" ) 回读
```

## 使用技巧 / 注意事项

- `fromCsvText` 把所有列都当数值解析（无法解析的单元格取 0）；文本列请
  用 `stringsOf` / `factor` 从原始 CSV 文本读取，不要当数值列用。
- r5 起 `RTable` 持 BaseCsv **活引用**：`setCell` / `insertRow` 等编辑后
  `stringAt` 直接读新值（无「保留旧文本」的坑）；`head` 等派生表同样同步。
- 注意两套参数序：读原始文本 `stringAt(col, row)` / `insertCellDown(col, row)`
  是 **col 在前**；`cell` / `cellStr` / `setCell` 族是 **row 在前**——
  编写时逐个核对，别混用。
- `columnIndex` / `columnByName` 找不到时分别返回 `-1` / `null`，使用前
  先用 `has()` 判断更安全。
- `rowCount` 以第一列为准；如各列长度不一致，以创建时的首列为准。
- Excel 导出为 SpreadsheetML 2003 XML 方言（纯文本可直拼），**不是 .xlsx**
  zip 容器；类型嗅探：可完整 parseFloat → Number，`true/false` → Boolean，
  否则 String（NA/缺失 → 空单元格）。
