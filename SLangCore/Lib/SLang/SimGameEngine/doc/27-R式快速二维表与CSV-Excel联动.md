# 27 · RData 数据族 CSV/Excel 联动升级 · 图表扩展（设计稿）

> 状态：【已落盘】——2026-12-04 P1~P4 全部执行完毕：RData 五件 r5 方法、BaseCsv.parseAuto/toCsvExcel、Text.Excel、引擎五种新图表与 CSV 桥、QT 灌数示例（CsvTableQt）全部落盘；26 套统一测试 **1421 PASS / 0 FAIL** 全绿（含新增第 26 套 SimCsvExcelTest 37 项）；使用文档已同步（md/lib/Std/RData 族 / Text/Excel.md / statsplot.md / md/INDEX.md）。
> 前序：doc/24（基础绘图与图表）、doc/25（StatsPlot 合并：DataFrame/Stats/Plot/PlotMpl）、doc/26（Std.RData → RDataChart → RenderTexture）。
> 本文面向实现者与评审；覆盖 **Std / SimGameEngine 两层**（Core 仅动 CSV 门面小项）。
> 修订轨迹：r2 统一族方向 → r3 去壳 → r4 改名合并分析 → **r5 按用户最终决策**——
> 「还是不合并了，把 RData 的内容全部保留，但在这些方法里边增加对 CSV 的相关支持」：
> **Std/RData 五件原样保留**（不改名、不去前缀、不合并），升级落点回到 RData 各类的方法本身。

- 版本：v2.26（设计稿 r5）
- 需求原文：「增加像 R 语言一样的，快速构建 2 维表格的处理。并且与 CSV 格式的联动，
  还有插入 cell 数据等功能，与 excel 功能联动。需要把 Table 的类还有 csv 格式相关的方法进行升级，
  然后对 drawing 里边一些 plot 进行扩展，当然如果图形工具不够你需要先扩展图形描述的类。」

---

## 1. r5 定案：RData 五件保留，升级落在方法里

**架构决策（用户 r5 拍板，关闭 r2~r4 的合并/改名/删除讨论）**：

| 对象 | 处置 |
|---|---|
| `Std/RData/` 五件（RVector/RFactor/RTable/RTimeSeries/RForecast） | **全部保留原样**——类名、namespace、文件位置不动；在其方法内增加 CSV 相关支持与缺口能力 |
| `Core.DataStruct.Table` | **保持现状不动**（权威二维表容器；本次不在其上加方法） |
| 引擎 `StatsPlot.DataFrame` | 保留为引擎内部列式统计视图（仅补 CSV 写出口） |
| CSV/Excel 底座（BaseCsv/Text.Csv/Text.Excel） | 小幅增强（嗅探/BOM 导出）+ 新增 Excel 读写门面 |

**本次四条需求主线及其落点**：

| # | 主线 | 落点 |
|---|---|---|
| A | R 式快速构建 2 维表 | `RTable.frame()+addNumericColumn/addFactorColumn`、`RVector.ofCsv`、`RFactor.ofCsv` |
| B | CSV 双向联动 | RTable/RVector/RFactor/TimeSeries/Forecast 补 `toCsvText`（写出口）；`BaseCsv.parseAuto`；读侧全链路已有 |
| C | cell 级读写/插入 | `RTable.cell/cellStr/setCell/setCellStr/insertCellRight/insertCellDown`（Excel 式位移） |
| D | Excel 联动 + 绘图扩展 | `Text.Excel`（SpreadsheetML 2003 XML）+ `RTable.saveExcel`；描述类先行（ChartParts/PlotData）+ Plot/PlotMpl/RDataChart 表驱动入口 |

**数据一致性原则（r5 回归 r1 的双通道收敛方案）**：RTable 保留「RVector 数值列 + 文本表」双通道，
但文本表从「另存 CSV 文本、用时重解析」改为**持有 BaseCsv 活引用**——cell 写入双写（数值列 + 文本表），
读侧零重解析（D3）。数据只有一份权威（BaseCsv 内的 Table），RVector 列是其类型化投影。

---

## 2. 现状盘点（已有什么，缺什么）

| 层 | 类/文件 | 已有能力 | 缺口（本次补齐） |
|---|---|---|---|
| Std | `RData/RTable.sl` | fromCsvText/fromCsvFile、RVector 列视图、RFactor 视图、head | 无快速构造（frame/addColumn）；**无 cell 读写**；**无 CSV 写出**；`stringAt/stringsOf` 每次全量重解析 `_text`（性能坑） |
| Std | `RData/RVector.sl` | Float32+NA+names：at/isNA/countNA/slice/diff/sum/mean/min/max、values()、fromCsvColumn | 无字面量构造（ofCsv）；无 CSV 写出 |
| Std | `RData/RFactor.sl` | levels+codes：fromStrings/fromCodes/counts/levels/labelAt | 无 ofCsv；无频数表产出（table()）；无 asStrings |
| Std | `RData/RTimeSeries.sl` / `RForecast.sl` | 时序/预测薄容器（values+start+frequency / mean+lower+upper） | 无 CSV 写出；无基础列表批量导出 |
| Std | `Text/Csv.sl`（extends BaseCsv） | 文件级 CSV（load/save/saveAs/appendTo） | 无 Excel 兼容导出；无分隔符嗅探 |
| Core | `DataStruct/BaseCsv.sl` | CSV 解析/序列化门面（表头/分隔符配置；转义在 VM 层） | 无 parseAuto 嗅探；无 BOM 导出；**Core.Table 本次不动** |
| 引擎 | `drawing/DataFrame.sl` 等 | StatsPlot 全套（doc/25） | 无 toCsvText（写出口） |
| 引擎 | `drawing/ChartParts.sl`+`PlotData/DrawTypes` | 坐标系/系列/柱/箱/饼/图例小件 | 无分组柱/堆叠柱/面积/热力图/表格渲染小件 |
| 引擎 | `Plot.sl`(Plot/PlotMpl)+`PyPlot.sl`(plt) | 六种图表工厂 + mpl 会话 | 无「列名直取」入口（调用方先自己拆列） |
| 引擎 | `r/RDataChart.sl` | **基础列表 → DrawCanvas** 五接口（plotVector/barFactor/plotSeries/plotCsvColumn/plotForecast） | 无 CSV 文本直入 |
| 全局 | `Core/Text/BaseXml.sl`+`Std/Text/Xml.sl` | XML 解析（getText/getAttr 路径取值） | —（为 Excel XML 读侧提供地基）；**Excel 文件读写全局为零** |
| QT | `QT/core/QTableWidget.sl` | setHeaders/setItem/setItemEditable | 与 CSV 数据源无现成粘合（示例层职责） |

---

## 3. R 特性映射表（r5 形态：全部落在 RData 现有类上）

| R 概念 | R 示例 | SLang RData（拟） |
|---|---|---|
| 数值向量字面量 | `c(1,2,3)` | `RVector.ofCsv("1,2,3")` |
| 分类因子字面量 | `factor(c("a","b","a"))` | `RFactor.ofCsv("a,b,a")` |
| 快速数据框 | `data.frame(x=c(1,2), g=f("a","b"))` | `RTable.frame()` + `addNumericColumn("x", ...)` + `addFactorColumn("g", ...)` |
| 快速矩阵 | `matrix(1:6, nrow=2)` | `RTable.matrix(flat, rows, cols, byRow)`（列名 V1..Vn） |
| 读 CSV | `read.csv("x.csv")` | `RTable.fromCsvText/fromCsvFile`（已有） |
| 写 CSV | `write.csv(df, "x.csv")` | `rtable.toCsvText()` / `rtable.saveCsv(path)`（新） |
| Excel 交换 | Excel 打开 | `rtable.saveExcel(path)` / `Text.Excel.load(path)`（新，SpreadsheetML） |
| 单元格写 | `df[i,j] <- 5` | `rtable.setCell(r, c, v)` / `setCellStr`（新） |
| 插入单元格（Excel 式） | 插入并右移/下移 | `rtable.insertCellRight/insertCellDown(r, c, v)`（新） |
| 取列 | `df$x` | `rtable.columnByName("x").values()`（已有，契约不变） |
| 频数表 | `table(x)` | `rfactor.table()`（新，产出 RTable） |
| 头尾 | `head/tail` | `rtable.head(n)`（已有）/ `RVector.head/tail(n)`（新） |
| 标准差/方差/中位 | `sd/var/median` | `RVector.sd()/variance()/median()`（新） |
| 多系列柱 | `barplot(m, beside=TRUE)` | `ChartParts.barsGrouped` + `Plot.barplotGrouped` |
| 堆叠柱 | `barplot(m)` | `ChartParts.barsStacked` + `Plot.barplotStacked` |
| 面积图 | `plot` + `polygon` | `ChartParts.areaSeries` + `Plot.areaplot` |
| 热力图 | `heatmap(cor(df))` | `ChartParts.heatmap` + `Plot.heatmap` |
| 表渲染成图 | `grid.table(df)` | `ChartParts.tableGrid` + `Plot.tableGridCsv(csvText)` |
| 列名直取画图 | `plot(df$A, df$B)` | `RDataChart.plotCsvColumns(rtable.toCsvText(), "A", "B")` |

---

## 4. 升级设计（按层）

### 4.1 RData.RTable：快速构造 + cell + CSV/Excel 写出【设计稿】

```text
# ── 快速构造（R data.frame 式：先 frame() 骨架再挂列）──
public static RTable frame()                             # 空骨架
public RTable addNumericColumn( string name, List<Float32> values )    # 数值列（RVector + 文本表同步建列）
public RTable addFactorColumn( string name, List<string> labels )      # 分类列（RFactor + 文本表同步）
public static RTable matrix( List<Float32> flat, Int32 rows, Int32 cols, bool byRow )   # R matrix；列名 V1..Vn

# ── cell 读写与插入（双通道同步写，见 D3）──
public Float32 cell( Int32 row, Int32 col ) / string cellStr( Int32 row, Int32 col )
public void setCell( Int32 row, Int32 col, Float32 v ) / setCellStr( Int32 row, Int32 col, string s )
public bool insertCellRight( Int32 row, Int32 col, string s )   # 该行 col 起右移一格（文本表 + 各数值列同步）
public bool insertCellDown( Int32 col, Int32 row, string s )    # 该列 row 起下移一格
public void insertRow( Int32 row, List<Float32> values ) / removeRow( Int32 row )
public void insertColumn( Int32 col, string name ) / removeColumn( Int32 col )

# ── CSV / Excel 写出（本需求核心）──
public string toCsvText()                    # 经内部 BaseCsv 活引用 toCsv()（VM 层转义复用，零重复实现）
public bool saveCsv( string path )           # SystemFileWriteAllText
public string toExcelXml( string sheetName ) # SpreadsheetML 2003 XML（类型嗅探按 D12）
public bool saveExcel( string path )         # .xls（XML 方言）落盘
```

**性能修复（顺带，cell 写入的前置条件）**：`stringAt/stringsOf` 现状每次 `BaseCsv.parse(this._text)`
全量重解析——改为**持有 BaseCsv 活引用**（构造时建立，列级操作时重建），cell 写入双写
（RVector 数值列 + 文本表单元格），读侧零重解析（D3）。`_text` 降级为序列化缓存。

### 4.2 RData.RVector / RFactor：字面量 + CSV 写出【设计稿】

```text
# RVector（迁移面不动：at/isNA/slice/diff/sum/mean/min/max/values/fromCsvColumn 照旧）
public static RVector ofCsv( string text )       # "1,2,3.5" 字面量（R c() 快路径）
public string toCsvText()                        # 逗号拼接（NA 空字段）
public RVector head( Int32 n ) / tail( Int32 n )
public Float32 sd() / variance() / median()      # 纯 SL，R 语义（样本 n-1；中位取均值插值）

# RFactor（迁移面不动：fromStrings/fromCodes/counts/levels/labelAt 照旧）
public static RFactor ofCsv( string text )       # "a,b,a,c" 字面量
public List<string> asStrings()                  # 逐元素 label 展开（灌 QT 表格/CSV 用）
public RTable table()                            # R table(x)：频数表（value/count 两列，产出 RTable）
public string toCsvText()                        # label 序列 CSV 行
```

### 4.3 RData.RTimeSeries / RForecast：CSV 写出 + 基础列表导出【设计稿】

```text
# RTimeSeries（values + start + frequency 薄容器）
public string toCsvText()                        # 单列数值 CSV（表头 value）
public void toLists( List<Float32> outValues )   # 值导出（start/frequency 本就是公开标量，直喂 RDataChart.plotSeries）

# RForecast（mean/lower/upper 三条列表）
public string toCsvText()                        # 三列 CSV（表头 mean/lower/upper）
public void toLists( List<Float32> outMean, List<Float32> outLower, List<Float32> outUpper )   # 直喂 plotForecast
```

### 4.4 CSV / Excel 底座：BaseCsv / Text.Csv / Text.Excel【设计稿】

```text
# BaseCsv（内存层，既有 + 新增；Core.Table 本身不动）
public static BaseCsv parseAuto( string csvText )        # 嗅探分隔符：逗号/分号/制表符按首行字段数择优
public string toCsvExcel()                                # Excel 友好：UTF-8 BOM(0xEF,0xBB,0xBF) + CRLF（纯 SL 拼接）

# Text.Csv（文件层）
public bool saveAsExcelCsv( string path )                 # Excel 双击正确识别 UTF-8 与列
public static Csv loadAuto( string path )

# Text.Excel（新文件 Std/Text/Excel.sl，extends BaseCsv）
public string toExcelXml( string sheetName )              # SpreadsheetML 2003 XML：Number/String/Boolean 类型化单元格
public bool saveAs( string path ) / readFrom( string path ) / static load( path )
public static Excel fromCsvText( string csvText )         # CSV 文本 → Table 内核 → Excel（RTable.saveExcel 经此复用）
# 读侧复用 BaseXml（Tree 路径遍历 Workbook/Worksheet/Table/Row/Cell/Data，ss:Type 归一到单元格）
# Excel「另存为 CSV(带 BOM)」同样被 Text.Csv.load 正常读——两条读入共用同一内核
```

**非目标**：.xlsx（OOXML/zip 容器）读写——纯 SL 不做 zip 解压（D2）；富样式（字体/边框/合并单元格）不做，仅数据面。

### 4.5 引擎 drawing：图形描述类先行 + 表驱动绘图【设计稿】

**第一步：描述类/小件扩展**（用户指示「图形工具不够先扩展图形描述的类」；沿用 v2.24 分层——描述结构进
PlotData/DrawTypes，像素小件进 ChartParts，工厂只做「汇总+挑小件」）：

```text
# PlotData 新增描述结构
public class BarsGroupData    # 多系列柱：labels + List<List<Float32>> series（嵌套泛型仅引擎模块内流转）
public class AreaData         # 面积带：xs + ysLo + ysHi（fillBetween 语义）
public class HeatGridData     # 热力网格：rows×cols 值矩阵 + 数值范围
public class TableGridData    # 表格渲染：headers + List<List<string>> cells + 行列数

# DrawTypes 新增
public static Int32 heatColor( Float32 t )   # t∈[0,1]：蓝→白→红插值（R cm 风格）

# ChartParts 新增小件（全部由既有 DrawCanvas 图元组合，无新光栅原语）
public static void barsGrouped( c, f, BarsGroupData d, colors, fg )      # R beside=TRUE：系列并排、组间留隙
public static void barsStacked( c, f, BarsGroupData d, colors, fg )     # 堆叠：底基线抬升、值标注在顶段
public static void areaSeries( c, f, AreaData d, fillColor, lineColor )  # polygonFilled 上沿 + 描边
public static void heatmap( c, f, HeatGridData d )                       # 网格色块 + 色标条
public static void tableGrid( c, Int32 x, Int32 y, TableGridData d )     # 表头灰底 + 斑马纹 + 网格线 + 3×5 字体文本
```

**第二步：工厂与会话入口**（薄层，只做「从表取列 → 描述结构 → 小件」）：

```text
# StatsPlot.Plot（R 工厂族新增）
public static PlotCanvas barplotGrouped( List<List<Float32>> series, List<string> labels, string title )
public static PlotCanvas barplotStacked( List<List<Float32>> series, List<string> labels, string title )
public static PlotCanvas areaplot( xs, ys, title )                       # 单系列退化：ysLo=ys, ysHi=0
public static PlotCanvas heatmap( List<List<Float32>> grid, string title )
public static PlotCanvas tableGridCsv( string csvText, Int32 maxRows, string title )   # 表渲染成图（Excel 预览风）

# StatsPlot.PlotMpl（plt 会话新增：列名直取，DataFrame 为引擎同模块类型可作形参）
public static void plotDf( DataFrame df, string xCol, string yCol, string legend )
public static void plotDfAll( DataFrame df )                             # 全数值列多系列（R matplot）
public static void barDf / histDf / boxplotDf / pieDf( ... )             # 同构入口
# plt 门面（PyPlot.sl）同步补一行转发（Q5）

# r/RDataChart（保持 doc/26 基础列表边界 + CSV 文本通用桥）
public static DrawCanvas plotCsvColumns( string csvText, string xCol, string yCol, string title )
```

**推荐主链（RData → 图）**：`rtable.columnByName("x").values()` 基础列表 → 既有 `PlotMpl.plot/bar/...`
全家桶（已实证）；或 CSV 文本桥 `rtable.toCsvText() → plotCsvColumns`；表格成图走 `tableGridCsv`。
`DataFrame` 保留为引擎内部统计视图（doc/25 分组聚合地基），仅补写出口：

```text
public string toCsvText()            # → CSV 文本桥（喂 RDataChart.plotCsvColumns / RTable.fromCsvText 互通）
```

---

## 5. 关键设计决策

- **D0 实现准则（用户指令，最高优先级，凌驾于其余决策）**：**格式化/数据处理类尽量使用已有的类来扩展**；
  只有当实现中确实没有类似的或对应的类时，才添加新类；**添加新类时必须写注释说明「为什么添加」**
  （头部注释交代缺口与不可复用的原因）。据此清点：本次新增落在既有类方法上——RData 五件、BaseCsv、
  Text.Csv、PlotData、DrawTypes、ChartParts、Plot、PlotMpl、RDataChart、DataFrame、plt 门面全部为扩展；
  **唯一新建文件是 `Std/Text/Excel.sl`**（全局盘点无任何 Excel 文件读写类，BaseCsv 只认 CSV 文本、
  BaseXml 只提供通用 XML 解析不持有表格语义，二者都无法直接承担「Excel 方言的门面」职责，
  故新建并沿用 Text.Csv/Text.Xml 的 `_path` 门面模式，文件头注释注明此原因）。
  引擎侧描述类（BarsGroupData 等）为 PlotData 既有文件内新增类，同理在类头注释说明缺口原因。
- **D1 零 C/VM 改动**：全部新增为纯 SL（快速构造、cell 位移、BOM/CRLF、Excel XML、图形小件）；
  既有 `SystemTable*` 调用面不动；CSV 转义直接复用 VM 层 `SystemTableCsvToString`（经 BaseCsv.toCsv）。
- **D2 Excel = SpreadsheetML 2003 XML（.xls XML 方言），不做 .xlsx**：xlsx 是 zip 容器（需自写 inflate，
  得不偿失）；XML 方言纯文本可直拼、Excel 原生打开、含类型化单元格。读侧同时兼容「Excel 另存 CSV(带 BOM)」
  路径，两条读入共用同一内核。
- **D3 RTable 双通道收敛**：保留「RVector 数值列 + 文本表」结构，但文本表改为 **BaseCsv 活引用**
  （不再是每次重解析的 `_text` 字符串）；cell 写入双写保持一致，数据权威只有一份（BaseCsv 内的 Table），
  RVector 列是类型化投影。列级操作（insertColumn/removeColumn/挂列）重建双通道。
- **D4 架构定案（用户 r5 拍板）**：RData 五件**原样保留**（不改名/不去前缀/不合并）；`Core.DataStruct.Table`
  本次**不动**；R 风格数据面的唯一演进落点是 RData 类的方法扩充。r2~r4 的统一族/改名/合并方案全部关闭。
- **D5 快速构建无变长参数**：SL 用户函数无 varargs；字面量快路径 = `RVector.ofCsv("1,2,3")` /
  `RFactor.ofCsv("a,b")` + `RTable.frame()` 链式挂列，等价 R `c()`/`data.frame()` 书写体验。
- **D6 insertCell 语义对齐 Excel 而非 R**：R 无「插入单元格」（数据不可位移）；Excel 有（右移/下移）。
  命名 `insertCellRight/insertCellDown` 显式区分；行/列级 `insertRow/insertColumn` 常规插入。
- **D7 描述类先行、工厂薄化**：新图种先落 PlotData 描述结构 + ChartParts 小件，再挂工厂/会话，
  与 v2.24「工厂只挑小件」一致；不新增光栅原语（tableGrid 用 fillRect+line+text 组合）。
- **D8 嵌套泛型只在引擎模块内出现**：`BarsGroupData` 内含 `List<List<Float32>>` 仅同模块流转，
  不出现在跨模块签名；口径与 DataFrame.fromColumns（doc/25 §5.2 注记）一致。
- **D9 边界铁律（沿用 doc/25/26 实证）**：跨模块传参只用基础类型与基础列表——RData→引擎继续走
  `values()`/`toLists()` 基础列表与新加的 CSV 文本桥；RData 类型不作为引擎方法形参。
- **D10 QT 联动归示例层**：引擎不依赖 QT；「Excel 功能」的可视联动 = ①tableGrid 渲染成图（引擎侧）
  + ②QTableWidget 表格窗（samples 层：`RTable.fromCsvFile → setHeaders + setItem 灌数`）。
  本期实现①，②出示例。
- **D11 时序/预测保持薄容器**：RTimeSeries/RForecast 原样保留，仅补 CSV 写出与 `toLists()` 导出；
  `RDataChart` 接口签名不变。
- **D12 类型嗅探规则统一**：Excel 写出、`RFactor` 编码共用一套判定——可完整 parseFloat 则 Number，
  `true/false` 则 Boolean，否则 String；NA/缺失 → 空单元格。

---

## 6. API 一览（拟新增，按模块分组）

| 模块 | 类 | 新增（摘要） |
|---|---|---|
| Std | `RData.RTable` | `frame/addNumericColumn/addFactorColumn/matrix`；`cell/cellStr/setCell/setCellStr`；`insertCellRight/insertCellDown`；`insertRow/removeRow/insertColumn/removeColumn`；`toCsvText/saveCsv/toExcelXml/saveExcel`；BaseCsv 活引用重构（stringAt 零重解析） |
| Std | `RData.RVector` | `ofCsv/toCsvText/head/tail/sd/variance/median` |
| Std | `RData.RFactor` | `ofCsv/asStrings/table/toCsvText` |
| Std | `RData.RTimeSeries` | `toCsvText/toLists` |
| Std | `RData.RForecast` | `toCsvText/toLists` |
| Core | `BaseCsv` | `parseAuto`；`toCsvExcel`（Core.Table 不动） |
| Std | `Text.Csv` | `saveAsExcelCsv`；`loadAuto` |
| Std | `Text.Excel`（新文件） | `load/readFrom/saveAs/toExcelXml/fromCsvText` |
| 引擎 | `PlotData/DrawTypes` | `BarsGroupData/AreaData/HeatGridData/TableGridData`；`heatColor` |
| 引擎 | `ChartParts` | `barsGrouped/barsStacked/areaSeries/heatmap/tableGrid` |
| 引擎 | `StatsPlot.Plot` | `barplotGrouped/barplotStacked/areaplot/heatmap/tableGridCsv` |
| 引擎 | `StatsPlot.PlotMpl`（+ plt 门面转发） | `plotDf/plotDfAll/barDf/histDf/boxplotDf/pieDf` |
| 引擎 | `StatsPlot.DataFrame` | `toCsvText`（引擎内部视图最小补口） |
| 引擎 | `RDataChart` | `plotCsvColumns`；既有五接口不动 |

---

## 7. 登记与文档同步（落地时执行）

| 动作 | 登记点 |
|---|---|
| 新文件 `Std/Text/Excel.sl` | `Lib/Std/Std.jsonc` compileFiles + buildVersion 递增 |
| 编辑 `Std/RData/*.sl` 五件 | 既有登记不动（仅编辑） |
| 编辑 `Core/DataStruct/BaseCsv.sl`、`Std/Text/Csv.sl` | 既有登记不动 |
| 引擎 drawing 各文件（仅编辑既有文件为目标；确需新文件才登记） | `SimGameEngine.jsonc` compileFiles |
| 测试 | `test/Test.sl`：扩充 `SimRDataTest`（RData 新能力断言）与 `SimStatsPlotTest`（绘图新断言）；注册新套件 `SimCsvExcelTest`（底座+Excel roundtrip） |
| 使用文档（R14 改动必配文档） | 更新 `md/lib/Std/RData.md` 及子篇（新方法 + CSV/Excel 用法）；新建 `md/lib/Std/Text/Excel.md`；更新 `md/lib/SimGameEngine/statsplot.md`、`md/INDEX.md`；本文状态翻转【已落盘】+ `doc/00-INDEX.md` 版本递增 |

---

## 8. 测试策略

- **快速构造**：`RTable.frame()+addNumericColumn+addFactorColumn` 后 rowCount=最长列、短列补 0/空；
  `RTable.matrix(1..6, 2, 3)` 行列数与 byRow 取值断言；`RVector.ofCsv("1,2,3")`/`RFactor.ofCsv("a,b,a")` 字面量断言。
- **cell 双通道一致性（D3 直接证据）**：`setCell` 后 `cell`/`cellStr`/`toCsvText` 三读一致；
  `insertCellRight` 同行右侧右移、行尾丢弃；`insertCellDown` 整列下移、末行丢弃；
  `stringAt` 在 1000 次调用下与首次结果一致（活引用回归）。
- **CSV 双向 roundtrip**：`RTable.fromCsvText → setCell/insertRow → toCsvText → fromCsvText` 值全等；
  含引号/逗号/换行字段（VM 转义复验）；`saveCsv` 落盘回读；`RVector/RFactor/TimeSeries/Forecast.toCsvText` 断言。
- **Excel 兼容**：`toCsvExcel` 前三字节 0xEF/0xBB/0xBF 且含 CRLF；`saveAsExcelCsv` 落盘后 `Text.Csv.load` 回读全等。
- **Excel XML**：`toExcelXml` 类型判定（Number/String/Boolean）；`RTable.saveExcel → Text.Excel.load` roundtrip 三型全等。
- **绘图像素断言**（`nonWhiteCount` 区域阈值）：分组柱组间留隙、堆叠柱总高、面积带覆盖率、热力图 N×M 色块、
  tableGrid 表头行非白密度；`plotCsvColumns(rtable.toCsvText(),...)` 与手工拆列 `PlotMpl.plot` 结果抽样一致。
- 全程无头；套件并入 `test/Test.sl` 统一入口。

---

## 9. 落地分期

| 期 | 内容 | 依赖 |
|---|---|---|
| P1 | RData 五件升级：RTable（BaseCsv 活引用重构 + 快速构造 + cell + CSV/Excel 写出）、RVector/RFactor（ofCsv/toCsvText 等）、TimeSeries/Forecast（toCsvText/toLists） | 无 |
| P2 | CSV/Excel 底座：`BaseCsv.parseAuto/toCsvExcel` + `Text.Csv.saveAsExcelCsv/loadAuto` + `Text.Excel`（XML 读写 + fromCsvText） | P1 |
| P3 | 引擎绘图：描述类与小件（BarsGroupData 族 + ChartParts 五小件）+ Plot/PlotMpl/RDataChart 入口 + DataFrame 补口 | P1（CSV 桥用于跨模块） |
| P4 | 使用文档 + QT 示例（RTable→QTableWidget 灌数演示）+ 全量测试绿 | P1~P3 |

---

## 10. 确认点处置记录

> **用户已下达整体执行令（「开始执行我的这个计划吧」）**：r5 方案整体批准；
> Q1~Q8 未逐项答复，一律按推荐项（A）执行——A1 SpreadsheetML 2003、A2 位移+set 都要、
> A3 r5 定案锁定、A4 BaseCsv 活引用双通道收敛、A5 plt 门面补转发、A6 matrix 列名 V1..Vn、
> A7 表头灰底+斑马纹+网格线、A8 RFactor.table() 产出 RTable。

| # | 问题 | 备选 |
|---|---|---|
| Q1 | Excel 交换格式按 D2 选 SpreadsheetML 2003 XML（.xls），**不做 .xlsx**，接受？ | A 接受 / B 必须真 .xlsx（需评估 zip+inflate 自研成本） |
| Q2 | 「插入 cell」按 D6 取 **Excel 式位移**（右移/下移）而非仅 set？ | A 位移+set 都要 / B 只要 setCell+行列插入 |
| Q3 | r5 定案复核：RData 五件**原样保留**（类名/namespace 不动）、Core.Table 本次**不动**——确认锁定？ | A 确认 / B 仍要调整（回到 r2~r4 某版） |
| Q4 | RTable 双通道收敛（D3：BaseCsv 活引用 + cell 双写，`stringAt` 零重解析）——确认？ | A 确认 / B 只加方法不动内部结构（保留重解析坑） |
| Q5 | plt 门面（PyPlot.sl）是否同步补 plotDf 族一行转发？ | A 补（门面完整）/ B 只留 PlotMpl 直调 |
| Q6 | `RTable.matrix` 列名默认 V1..Vn（R 惯例）还是要求显式传名？ | A V1..Vn / B 显式传名 |
| Q7 | tableGrid 表格渲染样式：**表头灰底 + 斑马纹 + 网格线（Excel 预览风，推荐）**？ | A 如此 / B 极简（仅网格线+表头加粗） |
| Q8 | `RFactor.table()` 频数表产出类型用 **RTable（推荐，RData 内闭环）**还是 DataFrame（引擎类型，Std 够不着）？ | A RTable / B 其他 |
