# Front 编译性能优化方案与执行记录

> 范围：`simple_language/source`（Front，C#/.NET 8 前端编译器）。
> 口径：本文件是**工程内部方案/复盘文档**（非使用文档），允许写实现位置与实测数据。
> 建立：2026-12-22。基线机器：Windows，Release Front（`bin/Release/net8.0/SimpleLanguageFront.exe`）。

---

## 1. 实测基线（2026-12-22，改动前）

被测工程：`SlangAllInOne/SLangCore/test/BaseTest/ProjectTest.sp`（78 个可用 `.sl`），命令
`SimpleLanguageFront.exe compile -p <工程.sp> --no-banner --format binary+json`，每组 3 次取区间。

| 阶段 | 耗时（debugText 关） | 占比 |
|------|----------------------|------|
| RefModule | 233–275 ms | ~8% |
| File（Token/Node/File） | 545–623 ms | ~20% |
| MetaCore（18 个小步骤） | 863–934 ms | ~27% |
| **IR** | **1485–1526 ms** | **~45%** |
| 整进程墙钟（快照关） | 2.98–3.45 s | — |
| 整进程墙钟（debugText 六项全开） | 3.57–3.98 s | **+≈0.6 s（~17%）** |

IR 阶段内部再切：类/成员骨架（`ParseClass`）仅 61–72 ms，其余 ≈1.42–1.45 s 全在方法体 IR 生成
（`Parallel.ForEach` 只包住很轻的 `new IRMethod`，真正产指令的 `IRMethod.Parse()` 是串行 `foreach`）。

单次编译日志约 254 行（Info 183 / Warning 18）。

---

## 2. 优化项清单

| # | 优化点 | 证据（文件:行 / 实测） | 预期收益 | 风险 | 优先级 | 状态 |
|---|--------|------------------------|----------|------|--------|------|
| 1 | debugText 六项快照默认关，按需用 CLI 旗标单次开 | 实测 +0.6 s（~17%）；`ProjectConfig.cs` `DebugTextExportSection` 六项默认 `true`；`Common.ShouldExportDebugText` 在 cfg==null / 未知文件名时返回 `true`；BaseTest 工程目录已堆 539 个快照 / 15.26 MB | 每次编译 −17%，不再刷磁盘 | 极低（默认值 + 旗标 + 文档；**不改**已有工程显式配置） | P0 | ✅ 已完成 |
| 2 | 阶段/小步骤内建计时 | 全 Front 源码 0 处 `Stopwatch`；MetaCore 18 步无耗时，只能靠日志时间戳反推 | 本身不省时，让后续每项优化可量化 | 极低 | P0 | ✅ 已完成 |
| 3 | 日志逐行落盘 → 缓冲批量写 | `Log.cs` 每行 `lock` + `GetDirectoryName` + `Directory.Exists` + `File.AppendAllText`（开-写-关）；每行还 `Console.WriteLine`；无关闭开关 | 小工程几十 ms；日志多的大工程明显 | 低（缓冲 + 结束/异常 flush） | P1 | ✅ 已完成 |
| 4 | IRManager 线性扫描改字典 | `GetIRMetaClassById/ByName` 用 `List.Find`，62 处调用（`IRMetaType.cs` 14 处）；`AddStringIRStack` 每次新增字符串常量全表扫（13 处调用）；`GetGlobalStaticMetaVariableById` 线性扫；`AddIRMetaClass` 去重用 `Find` | 消掉 IR/MetaCore 的 O(n·m) 项；是 #5 的前置 | 低（`m_IRMetaClassList` 运行期会追加，字典需同步） | P1 | ✅ 已完成 |
| 5 | IR 方法体生成并行化 | `IRManager.TranslateIR` 的 `Parallel.ForEach` 只包住构造（`IRMethod.cs:143-174`）；产指令的 `IRMethod.Parse()`（`IRMethod.cs:379-413`）在 `ParseIRMethod()` 串行 `foreach` | 8 核下 IR 阶段可再降数倍 | 中高（共享状态：`IRStringDict`、`m_IRMetaClassList` 追加、Log 计数与写盘、`IRMethodDict` 读；#3/#4 已把前两项变成可加锁/已线程安全） | P1 | 待执行 |
| 6 | File 阶段按文件并行 | `ProjectCompile.RunFileStep` 裸串行 `foreach`；`ProjectCompile.cs:23` `isThreadCompile` 声明后全仓零引用（死标志）；`FileParse` 三步各持独立 Lexer/TokenParse/StructParse 实例、内容各自读入 | 8 核可省 300–450 ms | 中（先只并行 Token+Node；File 步若写全局需保持串行；日志顺序变化影响"最早一条 Error"排障口径 R8；DebugCode 目录创建竞争） | P2 | ✅ 已完成（低风险子集：仅 Token+Node，File 步保持串行） |
| 7 | 引用模块跨编译缓存 + 新鲜度守卫 | RefModule 233–275 ms；`ProjectReferenceModuleLoader.cs:40` 只缓存 `SLModulePackage`，但每轮 `s_ReferenceAliasModules.Clear()` + `new MetaModule` 重建 Meta；CLI 单进程时包缓存无用；无 mtime 校验（C VM 侧有） | LSP/编辑器每次保存省 200 ms+ | 中（失效策略：slb mtime + 依赖链，对齐 R15） | P2 | 待执行 |
| 8 | `Token.lexeme` 装箱 → 缓存字符串 | `Token.cs:10` `public object lexeme`；`IRData.SetDebugInfoByToken` 每条 IR 指令 `lexeme?.ToString()`（115 处调用点）；Parse 层大量 `lexeme?.ToString() == "…"` | 减少装箱/分配与 GC 压力，几十 ms 量级 | 中低（建议加惰性 `lexemeString`，不改 `object` 类型） | P3 | 待执行 |
| 9 | 导出默认只写 slb，json 仅调试开 | `SLModulePackageWriter.cs:185/223` 两条写路径（复用同一 package，不重复 Build）；Export 阶段未单独计时 | 未测量（预估小） | 低 | P3 | 待执行 |
| 10 | 增量编译（长期） | 全仓无文件级编译缓存；`ProjectCompile.ResetForNewSession` 每轮清空；AGENTS R19 记载 LSP 每次保存全量重编译 | 编辑器体验数量级提升 | 高（跨文件语义依赖、IR id 稳定性、模板实例） | P4 | 待执行 |

## 3. 执行顺序

`1 + 2`（零风险，立刻拿到 −17% 与可量化能力）→ `3` → `4` → `5`（4 是 5 的前置，5 收益最大）→ `6` → `7` → `8/9` → `10`。

## 4. 验证口径（每项改完都要跑）

1. `dotnet build -c Release`（`simple_language/source/SimpleLanguageFront.csproj`）0 错误。
2. BaseTest 编译：`SimpleLanguageFront.exe compile -p .../BaseTest/ProjectTest.sp --no-banner --format binary+json` → 0 错误。
3. 阶段耗时与整进程墙钟 A/B（同工程、≥3 次、含反序复核）。
4. 涉及运行期语义的改动：测试宿主 `SlangAllInOne/Project/CSimpleVMTest` 跑 `BaseTest`（`dotnet run -c Release -- BaseTest -test`），FAIL 数不得劣化。
5. 改动必配文档（R14）；修 bug 追加 `md/ai/troubleshooting/` 对应分片（R10）。

---

## 5. 变更记录

### [2026-12-22] #1 debugText 快照默认关 + `--debug-text` 旗标

改动：
- `Project/ProjectConfig.cs` `DebugTextExportSection` 六项默认 `true` → `false`。
- `Common.cs` `ShouldExportDebugText`：cfg == null / 未登记文件名由 `true` 改为 `false`（缺省不写快照）。
- `CLI/CommandInputArgs.cs` 新增 `--debug-text` / `--debug-text=<code,token,node,file,meta,ir|all>`（无值 = 全开）。
- `Project/ProjectManager.cs` 新增 `debugTextOverride` + `ApplyDebugTextOverride()`（子集语义 = "只要这些"）；
  `Project/ProjectCompile.LoadProject` 在 `SetConfig` 之后应用。
- `CLI/CommandExecutor.cs` help 文本补旗标说明；`SlangAllInOne/New/NewCommand.cs` 新工程模板六项改 `false`。
- **未改**任何已有工程的显式 `debugText` 配置（显式声明仍然生效）。

验证：探针工程（jsonc 无 debugText 段）默认编译 → `export/DebugCode` 无任何快照文件；
`--debug-text` → 快照写出；`--debug-text=code` → 仅 `Code.txt`；BaseTest（显式 true）行为不变。

### [2026-12-22] #2 阶段/小步骤内建计时

改动：
- `Process/CompilePhaseState.cs` / `CompileStep.cs` 新增 `elapsedMs`；`ToFormatString` 输出 `time: X ms`。
- `Process/ProcessManager.cs` 阶段与步骤各加 `Stopwatch`，成功/失败都输出耗时日志。
- `Log/LID.cs` 新增 `ProcessPhaseTiming = 11043`、`ProcessStepTiming = 11044`；`Log/ErrorDefinitions.csv` 补两行（Info / paramCount=2）。

验证（BaseTest，快照开）：RefModule 233 / File 776（Token 313、Node 119、File 337）/ MetaCore 790（ParseStatements 433、ExpandBind 145、ParseMetaClassLink 71、ParseMemberExpress 50）/ IR 1630（TranslateIR 单步）。

### [2026-12-22] #3 日志缓冲写盘 + `LogData.ToString` 线程安全

改动：
- `Log/Log.cs`：逐行 `File.AppendAllText` 改为 `StringBuilder` 缓冲（32KB 阈值 flush）+ 显式 `FlushFile()`；
  路径与目录只解析一次（`m_CachedLogPath` / `m_LogDirEnsured`）；会话首次写入仍截断文件（语义不变）；
  静态构造注册 `AppDomain.ProcessExit` 兜底 flush；`PrintLog()` 末尾 flush。
- `Log/LogData.ToString()`：原复用 **static StringBuilder**（多线程下会互相破坏），改为局部实例。
- `CLI/CommandExecutor.Execute`：`try/finally` 包住命令分派，返回前 `Log.FlushFile()`（宿主可能立刻读 `Logs/Front.txt`）。

### [2026-12-22] #4 IRManager 线性扫描索引化

改动（`IR/IRManager.cs`）：
- 新增 `m_IRMetaClassById` / `m_IRMetaClassByName` 字典 + `RegisterIRMetaClass()`（列表顺序不变，索引"先注册者胜"，
  与原 `List.Find` 首匹配语义一致）；`AddIRMetaClass` 去重、`GetIRMetaClassByMetaType` 追加、`ParseClass` 三处追加全部改走它。
- `AddStringIRStack` 改为 `值 → id` 反查字典（id 分配规则不变 = `Count + 1`），并加 `EnsureStringIndex()` 兜底重建。
- `GetGlobalStaticMetaVariableById` 改为 `id → 下标` 字典；`AddGlobalMetaMemberVariable` / `ResetGlobalStaticVariableList` 同步维护。
- 已核验：`IRMetaClass.id` / `m_IRName` 仅在构造函数赋值（不可变），索引不会失效；
  `GetIRMetaClassList()` / `globalStaticVariableList` / `IRStringDict` 无外部写入点。

验证（BaseTest，快照仍开，3 次）：IR 阶段 **1485–1630 ms → 512–522 ms**；MetaCore 790–934 → 720–864 ms；
整进程墙钟 **3.57–3.98 s → 2.26–2.68 s**；编译 0 错误。宿主 BaseTest 回归见下条。

### [2026-12-22] #1–#4 合并回归（宿主 CSimpleVMTest）

`dotnet run -c Release -- BaseTest -test`（Front 进程内编译 → 包内 `slang run` 执行）：

- 结果：**OK 751 / FAIL 24**，退出码 0。
- 24 项 FAIL 全部落在**本轮改动前已存在**的类别：CoroutineTest C6/G1（2）、Tuple `toString`（16）、
  LowercaseContainerTest `map()` 系列（6）；**无新增失败类别**，switch 相关用例 0 FAIL。
- 对照：本轮改动前的同口径运行记录为 33 项 FAIL（同类别，另含 `**` 幂），本次未劣化。

### 待办与排序调整（2026-12-22）

#4 落地后 IR 阶段已从 ~1.5 s 降到 ~0.52 s，**#5（IR 方法体并行）剩余收益约 0.3 s（占整编译 ~12%）**，
但其语义风险（inline 展开需读被调方法已解析 IR、闭包、方法 id 分配顺序、运行期共享注册表）显著高于收益；
建议改为先做 **#6 的低风险子集（仅并行 File 阶段的 Token + Node 两步，File 步保持串行）**，
#5 需要单独做一次"共享状态 + 依赖顺序"的安全设计评审后再动。

### [2026-12-25] #6 低风险子集：File 阶段 Token + Node 两步并行（File 步保持串行）

改动：
- `Project/ProjectCompile.cs`：新增 `RunFileStepParallel(Func<FileParse,bool>)`，`Token` / `Node` 两个小步骤改走它，
  `File` 步仍走串行 `RunFileStep`（StructParse → FileMetaClass 含全局 `++s_IdCount`）。
  新增 `parallelFileStepEnabled`（默认 true；环境变量 `SLANG_FILE_PARALLEL=0|false` 关闭，用于排障与 A/B 对照）。
- `Log/Log.cs`：
  - 新增线程局部 Error 计数 `threadErrorCount`（并行后全局 `errorCount` 差值会被其它文件的错误污染）。
  - 新增延迟捕获 `BeginDeferredCapture()` / `EndDeferredCapture()`：并行期间当前线程日志只入线程局部缓冲，
    由调度方在全部文件跑完后**按 `fileParseList` 顺序统一回放**（`AddLog`），保证日志落盘顺序与
    "最早一条 Error"（R8）排障口径和串行完全一致；回放发生在步骤返回前，步骤级 `errorCount` 差值不受影响。
- `Parse/FileParse.cs`：三个小步骤的单文件成败判定由 `Log.errorCount` 差值改为 `Log.threadErrorCount` 差值
  （串行时与全局等价；File 步保持串行）。

共享状态核验（并行前提）：
- `LexerParse` / `TokenParse` / `Token` / `Node` 均为每文件独立实例，Parse 层无静态可变状态
  （仅 `s_UnsupportedKeywords` 只读字典 + 纯函数 static helper）。
- 全局写入只在 File 步（`FileMetaBase.s_IdCount`）与 MetaCore 阶段（`ModuleManager` / `ClassManager`）——均不在并行范围。
- DebugCode 快照目录：`Directory.CreateDirectory` 幂等，且 #1 之后默认不写快照。

实测（BaseTest 78 文件，Release Front，debugText 显式开，3 轮）：

| 指标 | 串行 | 并行 |
|------|------|------|
| Token 步 | ~310–332 ms | ~128–153 ms |
| Node 步 | ~100–120 ms | ~29–34 ms |
| File 阶段合计 | ~676 ms | ~468 ms（**−31%**） |
| 整进程墙钟 | 2232–2294 ms（均 2255） | 2141–2210 ms（均 2171） |

编译 0 Error / 18 Warning，两模式一致。

等价性验证（DebugCode 539 个快照文件）：
- **Code / Token / Node / File / Meta 快照串并行逐字节一致**（非 IR.txt 差异数 = 0）。
- IR.txt 差异 120 个文件，全部来自 `GetHashCode()` 派生的自动名（`autocreate_` / `for_iterator_` / `forcontent_`）
  与 `id=` 数值——**串行两次之间本来也抖 47 个文件**（对象身份哈希随进程/分配序变化）；
  归一化这些数值后，serial-vs-serial 与 serial-vs-parallel 的差异文件数同为 44，即并行未引入任何结构性差异。

宿主回归（`CSimpleVMTest -- BaseTest -test`）：**本轮未能完成**——并行与串行（`SLANG_FILE_PARALLEL=0`）
两种模式都在 `EnumTest` 处以 `exit code -1073741819`（VM 访问违规）崩溃，位置完全一致，
且崩在 C VM 执行侧而非 Front 编译侧（Front 0 Error）。环境侧已定位：
`SlangAllInOne/package/win32-release/slang.exe` 构建于 2026-12-22，而 `csimple_lang/src` 于 2026-12-25 07:36 仍有改动
——**包与 VM 源码已漂移**，需先 `build-packages.ps1` 重建包后再复跑基线与本轮对照（待办）。

