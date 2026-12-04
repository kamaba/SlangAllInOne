# PyPlot —— 仿 matplotlib.pyplot 的 SLang 绘图封装

对标 Runoob Matplotlib Pyplot 教程（<https://www.runoob.com/matplotlib/matplotlib-pyplot.html>），
在 SLang 发行包内用 slang 实现一套同等形态的静态绘图 API：折线、散点、柱状、直方图、饼图，
配合标题 / 轴标签 / 图例 / 网格，最终落盘 PNG。无头环境下 `show()` 输出终端 ASCII 预览。

## 目录结构

```
PyPlot/
├── PyPlotDemo.sl    # 六个示例（line / sin-cos / bar / scatter / hist / pie）
├── PyPlot.sp        # 工程锚点入口，调用 PyPlotDemo.fun()
├── PyPlot.jsonc     # 工程配置（编译文件 + 模块引用）
└── out/             # 运行产物（PNG）
```

`PyPlot.sl`（`plt` 封装）不在本目录：jsonc 的 compileFiles 直接引用引擎源文件
`Lib/SLang/SimGameEngine/drawing/PyPlot.sl`。合并后，有状态会话核心（figure/plot/
scatter/bar/hist/pie/渲染/图例/配色）在引擎侧 `StatsPlot.PlotMpl`（`drawing/Plot.sl`）；
`PyPlot.sl` 只是静态转发门面，另保留 `savefig` 的 SLangImage PNG 编码。它依赖
SimGameEngine + SLangImage 两个模块，不在引擎自己的 compileFiles 内，由本工程编译。
单一来源，引擎侧改动无需同步副本。

## 运行

在任意位置执行（编译 + 运行一体，内存导出）：

```powershell
D:\project\lang\SlangAllInOne\package\win32-release\slang.exe D:\project\lang\SlangAllInOne\SLangCore\test\Other\PyPlot --no-banner
```

模块引用（见 jsonc）：Core/Std/Math 工程内 `./lib` 落空时由宿主回落到发行包 `lib\`；
SimGameEngine / SLangImage 直引 `out/export` 产物——改了引擎要先重新编译引擎并同步 slb 到 `out/export/SimGameEngine/`。

六个示例依次生成图片：

```
line.png        基础折线
sin_cos.png     SIN / COS 双曲线叠加
bar.png         柱状图
scatter.png     双组散点
hist.png        直方图
hist_params.png 直方图全参数（range/density/cumulative/histtype/rwidth 等）
pie.png         饼图
```

> 说明：`savefig("out/xxx.png")` 的相对路径以宿主工作目录为准。`slang <工程目录>` 把
> 工程路径的**上一级**作为 cwd（`Program.cs` RunProject 用 `Path.GetDirectoryName`），
> 所以 PNG 落在 `test/Other/out/`，而不是 `PyPlot/out/`。想让产物进本目录，
> 用两步：`slang compile PyPlot.sp` 后在 PyPlot 目录下 `slang run Export\SLVMCode\PyPlotDemo\PyPlotDemo.slb`。

## API

封装类 `PyPlot` 已注册根级别名 `plt`，全部为静态方法，直接 `plt.xxx(...)` 调用。

### 画布生命周期

| 方法 | 说明 |
| --- | --- |
| `figure()` | 新建空图，默认 720×480 |
| `figure(w, h)` | 按指定宽高新建空图 |
| `close()` | 清空并释放当前图 |

### 数据录入

| 方法 | 说明 |
| --- | --- |
| `plot(xs, ys)` | 折线，显式 x、y |
| `plot(xs, ys, legend)` | 折线 + 图例标签 |
| `plot(ys)` | 折线，x 取 0..n-1 |
| `scatter(xs, ys)` | 散点 |
| `scatter(xs, ys, legend)` | 散点 + 图例标签 |
| `bar(labels, values)` | 柱状，类目标签 + 数值 |
| `bar(labels, values, legend)` | 柱状 + 图例标签 |
| `bar(values)` | 柱状，类目取 0..n-1 |
| `hist(values, bins)` | 直方图，等宽分箱计数 |
| `hist(values, bins, legend)` | 直方图 + 图例标签 |
| `hist(values, bins, color)` | 直方图 + 显式颜色 |
| `histParams()` | 新建直方图参数对象 |
| `hist(values, p)` | 直方图 + 全参数对象 |
| `hist(values, bins, p)` | 显式 bins 覆盖参数对象里的 bins |
| `pie(values, labels)` | 饼图（独占面板） |

### 装饰

| 方法 | 说明 |
| --- | --- |
| `title(s)` | 顶部标题 |
| `xlabel(s)` | X 轴标签 |
| `ylabel(s)` | Y 轴标签 |
| `legend(on)` | 是否显示右上角图例 |
| `grid(on)` | 是否显示网格 |

### 出图

| 方法 | 说明 |
| --- | --- |
| `show()` | 渲染当前图，终端打印 ASCII 预览，返回画布 |
| `savefig(path)` | 渲染并保存为 PNG，成功返回 `true` |

### 直方图参数（对标 Runoob `hist()`）

SLang 没有关键字参数，用 `plt.histParams()` 创建对象后逐项设置，再传给 `plt.hist(values, p)`：

```slang
StatsPlot.HistParams p = plt.histParams()
p.setBins( 30 )
p.setRange( 10.0f, 20.0f )
p.setDensity( true )
p.setCumulative( true )
p.setHistType( DrawTypes.HIST_STEPFILLED )
p.setAlign( DrawTypes.HIST_ALIGN_LEFT )
p.setOrientation( DrawTypes.HIST_VERTICAL )
p.setRwidth( 0.8f )
p.setBottom( 1.0f )
p.setWeights( weights )      # 逐点权重，长度不足补 1
p.setColor( DrawTypes.blue() )
p.setLabel( "SAMPLES" )
p.setStacked( true )
p.setAlpha( 0.8f )
p.setLog( false )
plt.hist( values, p )
plt.legend( true )
```

| 参数 | 设置方法 | 默认 | 说明 |
| --- | --- | --- | --- |
| `bins` | `setBins(n)` | `10` | 箱数；`<=0` 取 10，`>64` 截断到 64 |
| `range` | `setRange(lo,hi)` / `clearRange()` | 数据 `min..max` | 只统计范围内数据；`hi<=lo` 时忽略 |
| `density` | `setDensity(on)` | `false` | 归一化为概率密度，柱面积和为 1 |
| `weights` | `setWeights(list)` | `null` | 逐点权重；`null` 或长度不足时按 1 |
| `cumulative` | `setCumulative(on)` | `false` | 从左到右累积，可与 `density` 叠加 |
| `bottom` | `setBottom(v)` | `0` | 柱底基线 |
| `histtype` | `setHistType(t)` | `HIST_BAR` | `HIST_BAR` / `HIST_BARSTACKED` / `HIST_STEP` / `HIST_STEPFILLED` |
| `align` | `setAlign(a)` | `HIST_ALIGN_MID` | `HIST_ALIGN_LEFT` / `HIST_ALIGN_MID` / `HIST_ALIGN_RIGHT`，柱心在箱内的偏移 |
| `orientation` | `setOrientation(o)` | `HIST_VERTICAL` | `HIST_VERTICAL` / `HIST_HORIZONTAL` |
| `rwidth` | `setRwidth(w)` | `0.6` | 柱宽占箱距比例，`<=0` 或 `>1` 回退 0.6 |
| `log` | `setLog(on)` | `false` | 高度按 `log10(1+v)` 缩放；轴刻度也变成对数值 |
| `color` | `setColor(c)` | mpl 8 色循环 | 显式颜色，`-1` 表示自动 |
| `label` | `setLabel(s)` | `""` | 图例文字，需 `plt.legend(true)` 才显示 |
| `stacked` | `setStacked(on)` | `false` | 多次 `hist` 的同箱高度累加；`HIST_BARSTACKED` 等同开启 |
| `alpha` | `setAlpha(a)` | `1` | 0..1，白底混合近似 |
| `**kwargs` | — | — | 仅接 `alpha`；`edgecolors` / `linewidths` / `cmap` 等未实现 |

### 最小示例

```slang
import Std;
import Math;

static void main()
{
    plt.figure()
    List<Float32> xs = List<Float32>()
    List<Float32> ys = List<Float32>()
    Int32 i = 0
    while i <= 6
    {
        xs.add( SystemConvertFloat32( i ) )
        ys.add( SystemConvertFloat32( i * 16 ) )
        i = i + 1
    }
    plt.plot( xs, ys )
    plt.title( "BASIC LINE" )
    plt.xlabel( "X AXIS" )
    plt.ylabel( "Y AXIS" )
    plt.grid( true )
    plt.savefig( "out/line.png" )
    plt.show()
}
```

## 实现与限制

- **底层依赖**：`SimGameEngine` 的 `StatsPlot.PlotCanvas`（RGBA8 软光栅 + 图元 + 位图字体）、
  `StatsPlot.Plot.pie`（饼图）、`StatsPlot.PlotIo.ascii`（终端预览）；
  `SLangImage` 的 `ImageBuffer` / `ImageIO` 负责 PNG 落盘。
- **字体**：内置 3×5 位图字体只覆盖空格、A–Z、0–9 及 `- . % :` 等少量符号；
  标题与标签请使用大写英文，中文 / 小写字符无字形。
- **无头环境**：无窗口渲染，`show()` 仅做 ASCII 预览；最终位图以 `savefig` 落盘的 PNG 为准。
- **面板模型**：同一时刻一张当前图，折线 / 散点 / 柱状 / 直方图可多系列叠加在同一坐标轴；
  饼图独占面板，不复用坐标轴。
- **配色**：折线 / 散点 / 柱状按 matplotlib 默认 8 色循环；饼图复用 `StatsPlot.Plot.pie` 的黑红绿蓝配色。
- **柱状 / 直方图**：基线固定为 0，X 轴为类目位置，隐藏数值刻度，只显示类目标签；直方图可用 `HistParams.bottom` 改基线、`orientation=HIST_HORIZONTAL` 改横向。
- **直方图统计口径**：`plt.hist(v, bins)` 的 `bins<=0` 取 10；`DrawChart.hist(v, bins, p)` 的 `bins<=0` 走 Sturges 自动分箱，两套口径各自保留。
