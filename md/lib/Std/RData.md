# Std · RData 统计数据结构

> 面向读者：要在 SLang 里做数据整合、描述统计、时间序列与预测结果处理的人。
> 本文只讲「怎么用」：规则、签名、示例、注意事项（R21 纯用法）。
> 引用：`import Std;`，类型前缀 `RData.`；纯 SL、零原生依赖。

---

## 1. 一分钟上手

```sl
import Std;

# CSV 文本 → 列式数据表
string csv = "city,sales\n1,10\n2,20\n1,15\n"
RData.RTable t = RData.RTable.fromCsvText( csv )

Int32 rows = t.rowCount()                     # 3
RData.RVector sales = t.columnByName( "sales" )  # 数值列
Float32 total = sales.sum()                   # 45

RData.RFactor city = t.factorByName( "city" )  # 分类列
Int32 n1 = city.countOf( 0 )                   # 2

# 时间序列 → 一阶差分
RData.RTimeSeries ts = RData.RTimeSeries.fromList( sales.values(), 2024.0f, 4.0f )
RData.RTimeSeries d = ts.diff()

# 预测结果（点预测 + 上下界）
RData.RForecast fc = RData.RForecast.fromLists( muVals, loVals, hiVals )
Float32 m1 = fc.meanAt( 1 )
```

---

## 2. 五个数据结构

每类另有一篇「签名 + 示例 + 注意事项」的详解：

- [RData.RVector](RData/RVector.md) · [RData.RFactor](RData/RFactor.md) ·
  [RData.RTable](RData/RTable.md) · [RData.RTimeSeries](RData/RTimeSeries.md) ·
  [RData.RForecast](RData/RForecast.md)（[总索引](RData/README.md)）

### 2.1 `RData.RVector` — 数值向量

R 向量的数值载体，带**名称**与 **NA（缺失）**语义。NA 位置读出来为 `0.0f`，用 `isNA()` 判别。

| 方法 | 说明 |
|---|---|
| `create(List<Float32>)` / `createNamed(values, names)` | 构造；后者带名称 |
| `fromCsvColumn(csvText, columnName)` | 直接从 CSV 文本取一列（带名称） |
| `length()` / `at(i)` / `isNA(i)` / `setNA(i,on)` / `countNA()` | 取值与缺失标记 |
| `nameAt(i)` / `hasNames()` | 名称（无名称返回 `""`） |
| `values()` | 导出普通 `List<Float32>`（跨模块边界用） |
| `slice(from,count)` / `diff()` | 子序列 / 一阶差分 |
| `sum()` / `mean()` / `minValue()` / `maxValue()` | 统计；自动跳过 NA |
| r5：`ofCsv("1,2,3")` / `toCsvText()` | CSV 字面量快路径 / 导出（NA → 空字段） |
| r5：`head(n)` / `tail(n)` / `variance()` / `sd()` / `median()` | 前/后 n 项、样本方差（n-1）、标准差、中位数 |

### 2.2 `RData.RFactor` — 分类变量

R `factor`：把字符串标签编码为整数 code，levels 按**首次出现顺序**。

| 方法 | 说明 |
|---|---|
| `fromStrings(List<string>)` | 从标签列表构造 |
| `fromCodes(codes, levels)` | 从已有编码与水平构造 |
| `length()` / `levelCount()` | 样本数 / 水平数 |
| `codeAt(i)` / `levelAt(i)` / `labelAt(i)` | 编码 / 第 i 个水平 / 第 i 个样本的标签 |
| `countOf(level)` / `counts()` / `levels()` | 频数 / 各水平频数列表 / 水平列表 |
| r5：`ofCsv("a,b,a")` / `asStrings()` | CSV 字面量快路径 / 逐元素标签还原 |
| r5：`table()` / `toCsvText()` | 频数表 → `RTable`（level/count 列）/ 导出 CSV |

### 2.3 `RData.RTable` — 列式数据表

R `data.frame` 风格；底层复用 Core 的 CSV 解析（BaseCsv 活引用，编辑即同步），
**数值列走统计**，分类列通过 `factor*()` 拿，另有 r5 快速构造与 Excel 导出。

| 方法 | 说明 |
|---|---|
| `fromCsvText(text)` / `fromCsvFile(path)` | CSV 文本 / 文件构造（首行为表头，逗号分隔） |
| `create(names)` | 空表（先建列名，再 `setNumericColumn`） |
| r5：`frame()` + `addNumericColumn` / `addFactorColumn` | 空表 + 链式挂列（R data.frame 书写体验） |
| r5：`matrix(flat, rows, cols, byRow)` | 向量 → 矩阵表（列名 V1..Vn） |
| `rowCount()` / `columnCount()` / `nameAt(i)` | 形状与列名 |
| `columnIndex(name)` / `has(name)` | 列查找 |
| `column(i)` / `columnByName(name)` | 取 `RVector`；找不到返回 `null` |
| `stringAt(col,row)` / `stringsOf(col)` | 原始字符串值 |
| `factor(i)` / `factorByName(name)` | 分类列 → `RFactor` |
| `setNumericColumn(i, values)` / `head(n)` | 替换列 / 前 n 行 |
| r5：`cell(r,c)` / `cellStr(r,c)` / `setCell(r,c,v)` / `setCellStr(r,c,s)` | 单元格双通道读写（数值/文本） |
| r5：`insertCellRight(row,col,s)` / `insertCellDown(col,row,s)` | 单元格插入（Excel 右移/下移语义） |
| r5：`insertRow/removeRow` / `insertColumn/removeColumn` | 行列级增删 |
| r5：`toCsvText()` / `saveCsv(path)` | CSV 导出 / 落盘 |
| r5：`toExcelXml(sheet)` / `saveExcel(path)` | SpreadsheetML 2003 XML 导出（`Text.Excel.load` 可回读） |

### 2.4 `RData.RTimeSeries` — 时间序列

R `ts`：值 + 起点 + 采样频率。

| 方法 | 说明 |
|---|---|
| `fromList(values, start, frequency)` / `create(RVector, start, frequency)` | 构造；frequency<=0 时按 1 处理 |
| `length()` / `at(i)` / `values()` | 取值 |
| `start()` / `frequency()` / `timeAt(i)` | 时间轴：`start + i / frequency` |
| `lag(k)` / `diff()` / `window(from,count)` | 滞后（前 k 项补 0）/ 差分 / 子窗口 |
| r5：`toCsvText()` / `toLists(outValues)` | CSV 导出（time,value 表头）/ 值序列导出到既有列表 |

### 2.5 `RData.RForecast` — 预测结果

点预测 + 上下置信界，对齐 R `forecast` / 常见回归输出。

| 方法 | 说明 |
|---|---|
| `fromLists(mean, lower, upper)` / `create(mv, lv, uv)` | 构造（三条等长序列） |
| `count()` / `meanAt(i)` / `lowerAt(i)` / `upperAt(i)` | 取值 |
| `meanValues()` / `lowerValues()` / `upperValues()` | 导出 `RVector` |
| `coverageWidth(i)` | 上界 − 下界 |
| `residuals(actualTs)` | 实际值 − 预测均值，按较短长度截断 |
| r5：`toCsvText()` / `toLists(outMean, outLower, outUpper)` | CSV 导出（mean,lower,upper 表头）/ 三序列导出到既有列表 |

---

## 3. 注意事项

| 事项 | 说明 |
|---|---|
| 统计列必须数值化 | CSV 中的分类列请用 `factor*`；非数值会成为 0 |
| NA 读数为 0 | 需要区分「真的 0」和缺失时，必须配 `isNA()` |
| 名称可选 | `create()` 无名称，`nameAt()` 返回 `""` |
| 分类水平顺序 | 按首次出现顺序，不按字典序 |
| CSV 文件读取 | `fromCsvFile` 用系统文件接口读取，路径按当前工作目录解析 |
| 跨模块传参 | 引擎侧接口接 `List<Float32>`/`List<string>`；先把结构用 `values()`/`counts()`/`levels()`/r5 `toLists()` 导出再传，或直接走 r5 CSV 文本桥（`RDataChart.plotCsvColumns` 等） |
| 精度 | 全部 Float32；超大数量级累加会丢精度 |
| 内存 | 结构本身是普通对象，画布等原生块用毕仍需 `free()` |
| 参数序（r5） | `RTable.stringAt/insertCellDown` 是 **col 在前**；`cell/cellStr/setCell` 族是 **row 在前**——逐个核对别混用 |

---

## 4. 配套渲染

这些结构可直接经 SimGameEngine 的 `RDataChart` 映射成图表并上屏，见
`../SimGameEngine/rdata-chart.md`；QT 示例工程在 `SLangCore/samples/GameTest/RDataGallery/`。
