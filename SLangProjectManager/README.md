# SLang 工程管理（本地 demo）

独立的小模块：把官网里的「工程配置生成器」扩展成一个**纯本地网页**版的工程管理工具。
单文件 `工程管理.html`，零依赖、零服务器，双击即可在浏览器打开。

## 使用方式

1. 用 **Chrome / Edge** 打开 `工程管理.html`（`file://` 下即支持 H5 File System Access API）
2. 点「📂 打开工程文件夹」选中任意 SLang 根目录（如 `D:\project\lang\SlangAllInOne\SLangCore`）；**或把文件夹直接拖进页面**
3. 页面自动递归扫描并总结所有 SLang 工程（`.sp` + 同名 `.jsonc`）
4. 左侧「工程树」查看工程及关联文件；右侧按标签页管理

欢迎页底部有**环境诊断**行，显示当前浏览器对文件系统读写 API / 目录选择 / IndexedDB 的支持情况；
点击选文件夹无反应时优先尝试拖拽，仍不行请用系统 Chrome / Edge 打开本文件。
不支持 FSA 的浏览器自动降级为**只读模式**（可浏览/检查，保存改为下载）。
也可以点「🧪 加载内置示例」直接预览全部功能（含刻意缺失的文件用于演示红色缺失态）。

## 功能清单

| 功能 | 说明 |
|------|------|
| 扫描总结 | 递归扫描所选文件夹，识别 `.sp`/`.jsonc` 工程对，统计工程数/文件数/缺失项 |
| 工程树 | 目录 → 工程 → 配置关联（编译清单、引用）**真层级缩进 + 逐层折叠**，侧栏提供 ⊟ 折叠全部 / ⊞ 展开全部；绿=存在 红=缺失 黄=ignore 蓝=官方库 |
| 代码编辑器 | 树中点击 `.sl` / `.sp` / `.jsonc` 等文本文件 → 带**行号**的编辑器（可编辑、Tab 缩进、还原、未保存标记）；读写模式保存直接写回磁盘，只读模式改为下载；`.slb` 二进制文件拦截 |
| jsonc 直达 | 树中点击 `.jsonc` 直接进入该工程「配置编辑」界面；配置页也有「📝 在编辑器中打开（行号）」互相跳转 |
| CLI 集成 | 顶栏 CLI 徽章显示服务状态；工程头快速栏 + 概览页一键操作：「⚙ 编译 / 🧪 测试 / 📦 发布」为同步缓冲执行；「▶ 编译并运行 / 🐞 调试运行」走异步进程（`/start` 立即返回 pid，输出每 0.8s 流式回传 CLI 终端，`⏹ 终止` 一键 Job 整树击杀）；调试流程 = 先 `slang compile` 再 `slang run <module.slb> --debug-server=9900` 挂起等 DAP 附加（注意：裸工程路径 `slang <工程> --debug-server` 会忽略调试旗标直接跑完退出，不可用；slb 定位覆盖工程内 `out/export` 与中央导出根 `SlangAllInOne\out\export`，服务端 `/exists` 校验） |
| 快速调试/运行栏 | 工程头下方常驻按钮排：⚙编译 · ▶编译并运行 · 🐞调试运行（`--debug-server=9900`） · 🧪测试 · 📦发布 · 🔎检查CLI · 🔧环境修复（带缺少数角标） |
| slang.exe 探测 | 「🔎 检查 CLI」探测工程根目录及其父目录（如 `D:\project\test\slang\webproj` → 父目录 `D:\project\test\slang\slang.exe`）+ 开发/部署常见位置，命中即校准桥接会话 |
| 环境修复 | 「🔧 环境修复」= 先探测校准 slang.exe → 逐个修复全部缺失引用（编译源工程 / spm 下载 / 产物自动复制到引用路径）→ 汇总报告；入口在快速栏、概览 CLI 卡、引用页「修复全部缺失」三处 |
| 编译文件 | compileFiles 逐条管理：点树中 `.sl` 手动加入 / 手动输路径 / 改 group·tag·priority·ignore，加入后**立即存在性检查** |
| 库与模块 | references 手动点选：官方库预设（Core/Std/Math/Render/Tensora/SLangQT）一键加，或点树中 `.module.slb`/`.module.json` 建立关联并校验存在性 |
| 配置编辑 | project/compile/source/compileFilter/export/publish 全字段表单化 + jsonc 源码模式（应用/重新生成/复制/下载） |
| 保存写回 | 读写模式下「保存 .jsonc」直接写回磁盘文件（FSA `createWritable`）；只读模式改为下载 |
| 新建工程 | 表单生成 `<名>.sp` + `<名>.jsonc` + 入口 `.sl`，直接写入选中文件夹的 `<名>/` 子目录 |
| 记住文件夹 | 上次选的文件夹句柄存 IndexedDB；页面刷新（F5）后权限仍有效时**自动恢复**并重扫，失效则显示一键授权恢复按钮 |

## H5 能力用到哪些

- **File System Access API**：`showDirectoryPicker` / `dirHandle.entries()` 递归遍历 / `createWritable` 写回 / `queryPermission`·`requestPermission` 持久授权
- **IndexedDB**：持久化文件夹句柄
- **降级**：`<input webkitdirectory>`（只读浏览）；无服务器、无构建、无外部 CDN

## jsonc 字段口径

字段与真实工程一致（对齐 `SlangAllInOne` 工程配置与官网生成器）：
`project` / `source` / `compile` / `compileFiles` / `compileFilter` / `global` / `references` / `struct` / `export` / `spm` / `publish`。

引用规则：`{ "path": "Core" }` 裸名 = 官方库（编译器解析，本页不校验）；`{ "path": "./lib/X.module.slb", "name": "X" }` 带路径 = 本地模块（本页做存在性检查，`name` 从 `.module.` 前缀自动提取）。

## 文件说明

| 文件 | 作用 |
|------|------|
| `工程管理.html` | 主页面（单文件零依赖，双击打开） |
| `slpm-server.exe` | **★ 本地命令服务（C99 应用入口）**：双击启动监听 `http://127.0.0.1:7788`（控制台窗口即执行日志），或注册为 Windows 服务后台长跑 |
| `安装服务.ps1` | **一键注册 Windows 服务**（自动提权弹 UAC）：服务名 `SLangPMService`，开机自动启动、延迟自启，`--service` 模式跑 SCM 协议；日志写 `slpm-server.log`（超 1MB 自动归零） |
| `卸载服务.ps1` | 停止并删除服务（自动提权） |
| `slpm_server.c` | 上面服务的 C99 源码（WinSock + 自研最小 JSON 解析器 + Job 对象整树超时击杀；W 系 API 全程 UTF-8/UTF-16） |
| `构建slpm服务器.ps1` | 一键编译脚本（自动定位 VS cl 工具链：`cl /utf-8 /O2 /W4`，链接 ws2_32） |
| `cli-bridge.ps1` | 备用桥接（Windows 自带 PowerShell 脚本，协议与 slpm-server 完全一致；端口冲突时二选一启动） |
| `启动CLI桥接.ps1` | 一键启动/复用 PowerShell 备用桥接（检测端口，已运行则提示） |

CLI 安全边界：仅监听 127.0.0.1 回环；`/run` 仅接受 `argv[0] ∈ {slang, spm}`；输出截断 1MB；进程用 Job 对象包裹，超时整树击杀。页面与桥接通过 CORS 通信（file:// 来源为 null，已放行）。

**Edge/Chrome 本地网络限制（已适配）**：新版 Edge/Chrome（Local Network Access）会拦截 `file:// 页面 → 127.0.0.1` 的请求，要求预检响应带 `Access-Control-Allow-Private-Network: true`——slpm-server 已默认返回该头；若终端出现「[桥接通信失败] Failed to fetch」且服务确在运行，先确认 exe 是最新编译版本。

**环境支持提前声明**：欢迎页「环境诊断」第二行会实时显示 CLI 集成支持情况——本机宿主优先用 C99 命令服务（`slpm-server.exe`，双击即用）、PowerShell 桥接兜底，两者都不需要安装任何东西；未启动时直接提示「双击即可」；非 Windows 环境则明确标注 CLI 集成不可用。CLI 集成是纯浏览器无法直接 spawn 进程的，必须有一个本地宿主进程。

## 已知边界（demo）

- 保存 jsonc 时按规范 JSON 输出，**原文件注释会丢失**（源码模式里可保留注释直至保存）
- 扫描深度上限 8 层、文件上限 12000，跳过 `node_modules`/`.git` 等
- 官方库（裸名引用）无法本地验证存在性，显示为蓝色「官方库」
- 实际编译/运行仍需 `slang` CLI，本页只做配置与检查

## 2026-12-28 修复记录

- **输出捕获改为「临时文件重定向」**：实测 slang 的 Front 编译日志与 VM println 都只写控制台，**不写继承的匿名管道**（经 server 管道输出恒为 0 字节，干净 A/B 证实）。`slpm_server.c` 的 `spawn_common` 改为把 stdout/stderr 重定向到 `%TEMP%\slpm_out/err_*.log`（等价 cmd 的 `> file`，两条通道都有输出）：`/run` 进程退出后读文件并删除；`/start`/`/poll` 记录已读偏移增量回传；槽位回收时清理文件。
- **SLang 语法坑：系统方法必须 `global.println(...)`**。`.sl` 类内裸调 `println("...")` 会报 MetaCore「Call link parse failed!」（参照 BaseTest 的 `global.println` 惯例；标准库类如 Std 的 Console 则用 `Console.println(...)`）。
- **新建工程 sourceFile 漏扩展名的后果**：页面新建表单默认值本身正确，但用户填了无扩展名的 `mainsp` 并被浏览器下载补成 `mainsp.txt`，jsonc `compileFiles` 指到它导致 Token 阶段找不到文件。已把该文件内容落到 `MyApp.sl` 并修正 jsonc；`mainsp.txt` 遗留未删。
- 修复后 E2E：`slang MyApp.sp`（编译+运行一体）exit=0，stdout 含 Front 全量编译日志与 `Hello from MyApp`，同步 `/run` 与异步 `/start`+`/poll` 双链路验证通过。

### 追加修复：cwd 与扫描目录不同源（2026-12-28 晚）

- **真因**：扫描树里的 `spRel` 相对「扫描目录」（FSA 选中目录），而 CLI 工作目录用的是 localStorage 里的「CLI 根目录」，两套独立。两者不一致时，服务端还会把无效 cwd **静默回落到服务自身目录**，于是报出误导性的 `project anchor not found: <服务目录>\MyApp.sp`。
- **服务端**：`/run` `/start` 的 cwd 缺失或非目录 → 直接 `{"ok":false,"error":"cwd 不存在或不是目录：<原文>"}`，不再静默兜底。
- **页面**：
  - `normRootPath` 规范化（去引号/空白、剥离 `file://`、斜杠统一、去尾分隔符）+ 绝对路径校验 + `/exists` 存在性校验；根目录失效自动清除并重弹。
  - `resolveProj(p)`：按 `根+dir` → `根` → `根+扫描目录名(+dir)` 逐个用 `/exists` 校验 `.sp` 真实存在，返回 `{dir, sp}` 作为执行 cwd 与参数；定位失败先引导改根目录并重试一次，再打印已尝试路径。
  - 终端命令行回显带 `[cwd=...]`；`pollJobs` 改为直接追加服务端增量输出（服务端已按偏移增量返回）。
  - CLI 快捷操作新增「📂 设置 CLI 根目录」（`data-cli="root"`），面板显示当前根目录。
- 验证：headless Chromium E2E —— 正确根目录 → 命中 `webproj`、cwd 回显、`Hello from MyApp` 恰好 1 次（增量无重复无丢失）、`[exit 0]`；错误根目录 → 明确「定位失败」且不发命令。

### 布局调整：快速调试 / 运行 移到顶栏（2026-12-28）

- `#quickbar`（⚙ 编译 / ▶ 编译并运行 / 🐞 调试运行 / 🧪 测试 / 📦 发布 / 🔎 检查 CLI / 🔧 环境修复）从工程视图 tabs 下方移到 `<header class="topbar">` 内，与「工程管理」标题同一排；仍由 `renderQuickbar(p)` 随当前选中工程渲染，无工程时隐藏。
- 顶栏改自适应：`.topbar` 由固定 `height:52px` 改 `min-height:52px` + `flex-wrap:wrap`，`.layout` 由 `height:calc(100% - 52px)` 改 `flex:1 1 auto; min-height:0`，`body` 改 flex 列。
- 宽度策略：`#quickbar` 不 grow（`flex:0 1 auto`）；窗口 ≥1480px 与标题同排，<1480px 整行落到顶栏第二行（`order:9; flex:1 0 100%`），按钮始终完整可见不裁切；<1700px 隐藏 logo 副标题腾空间。
- 验证（headless Chromium，1920 / 1440）：1920 同排 7 按钮完整无裁切，1440 落第二行按钮完整，主布局高度正常；`node --check` 通过。

### 追加修复：新建工程模板裸 `println` 编译必失败（2026-12-28）

- **现象**：页面新建的工程（如 `MyApp2222`）编译报 `MetaCoreParseCallLinkFailed … Line 5 Col 14 … Call link parse failed!` + `MetaCoreCallNotSupportNotSupport … Error not support type`，MetaCore 阶段失败、IR/Export 被跳过，`exit 1`。
- **根因**：`newSl()` 生成的 `.sl` 模板用了裸 `println("Hello from X")`。SLang 类内调系统方法必须写 `global.println(...)`（标准库类用 `Console.println(...)`）；`.sp` 里 `Project { println( txt ) { SystemPrintln( txt ) } }` 是门面定义，保留不动。
- **改动**：`newSl()` 模板与内置 demo（`SLangDemo.sl` / `OtherProj.sl`）统一改为 `global.println(...)`；已生成的工程文件需手工改这一处（本次已改 `webproj\MyApp2\MyApp2222.sl`）。
- 验证：`slang MyApp2222.sp` → MetaCore/IR/Export 全绿，`Hello from MyApp2222` 输出，`EXIT=0`。

### 修复：调试运行一体化 + 发布改走 slb 形态（2026-12-28）

- **🐞 调试运行改为一条命令**：`slang <工程.sp> --export-mode output --debug-server=9900`（编译 + SLDP 服务一步到位）。实测裸工程必须带 `--export-mode output|temp` 调试旗标才生效；原两步方案（同步 compile → 探测 `.module.slb` → `slang run slb --debug-server`）删除（`debugLaunch` 移除，`remoteExists` 保留给根目录/工程定位共用）。进程异步长驻，⏹ 终止结束会话。
- **📦 发布统一 `--mode slb`**：`publish` 的 `exe`/`both` 形态要打包 Linux C VM 产物（`csimple_lang\build\ReleaseLinux\bin\csimple_lang`，本机未构建必 FAIL → exit 1，尽管 Windows exe/slb 都已产出）；页面改为读取 jsonc `publish.mode`，`exe`/`both` 时自动降级 `--mode slb` 并在终端提示；新建工程默认 `publishMode` 由 `both` 改 `slb`。产物：`publish\release\<模块>.slb`，`slang run` 可直接跑。
- E2E（headless Chromium + slpm-server）：调试 → 编译后 SLDP 监听 127.0.0.1:9900、端口可连、⏹ 终止成功；发布 → `--mode slb` exit 0、`[OK] slb:`、无 Linux FAIL。注意：上一次调试会话没终止时 9900 被占用，新会话会 bind 失败——先 ⏹ 再重开。

### 修复：发布产出 exe（2026-12-28 晚）

- **真因**：上一轮把页面发布强制成 `--mode slb`（为绕开 Linux FAIL），导致"点了发布没有 exe"。发布不出 exe 的原始根因是 `PublishCommand.LocateCvmLinuxExe` 只查 dev 树（`GetRepoRoot` 从 exe 目录向上找 `csimple_lang\CMakeLists.txt`，部署版 slang 在 `D:\project\test\slang` 找不到 repo → Linux 宿主模板定位失败 → `exe`/`both` 形态 FAIL→exit 1）；dev 树 slang（`out\cli-release`）能定位到 `csimple_lang\build\ReleaseLinux\bin\csimple_lang`，实测 `--mode exe` exit 0。
- **页面修复**：发布按 jsonc `publish.mode` 出产物（缺省 exe）；`exe`/`both` 且当前会话是部署版 slang 时，经 `/config` 临时把会话 slang 切到 dev 版（`D:\project\lang\SlangAllInOne\out\cli-release\slang.exe`，先 `/exists` 探测），发布完 `/config` 还原；找不到 dev 版则降级继续并提示"exit 1 仅因 Linux 宿主缺失，Windows 产物不受影响"。toast 按 `[OK] exe|slb` 判定产物成功。
- 新建工程默认 `publishMode` 定为 `exe`。
- E2E：`publish.mode=both` → 自动切 dev slang（引用模块从 `out\cli-release\lib` 加载证实）→ `[OK] slb + [OK] exe` → exit 0 → 会话 slang 还原（/health 前后一致）→ `publish\release\MyApp2222.exe` 实存。
- 备注（CLI 侧待办）：`LocateCvmLinuxExe` 可加部署包布局兜底（`<base>\bin\csimple_lang`，与 Windows/mac 同款），部署版即无需切 dev slang。

### 补齐：jsonc 全量配置项进属性页 + 优化级别 O0~O3（2026-12-28 晚）

- **对齐真源**：逐一核对 `simple_language/source/Project/ProjectJsoncLoader.cs` 实际读取的全部键，属性页表单此前缺一批。
- **新增标量/下拉项**：compile `optimizeLevel`（O0~O3 下拉，CLI `-O<n>` 透传：compile/test/publish/run/debug 全部生效，`1` 为 CLI 缺省不传旗标；编译器 jsonc 侧无此键、由页面写入并经 `-O` 消费）、`isForceBlankLineBetweenIfs`、`isSupportDollarSubscript`；source `entryFile`；compileFilter `groups[]`/`tags[]`（逗号分隔）；export `stringPoolAsBlob`、`nativeDll`。
- **新增 JSON 编辑项**（对象/数组段，textarea + 解析回写，空值删除键）：export `binary{compressed,includeDebugInfo,strictDigest}` / `aot{enabled,buildDll,triple,cpu,features}` / `debugText{outputDir,code,token,node,file,meta,ir}`；global `data/macro/replace`；顶层数组段 `dllImports`（旧名 lib）/ `vmDlls` / `struct`。references、compileFiles 仍走专门标签页。
- 新建向导「编译行为」加优化级别下拉，默认 `optimizeLevel: 1` 写入 jsonc；概览「调试 / 优化」行改显示 `开 · O2` 形态。
- E2E：全部新控件渲染（下拉选中值正确、JSON textarea 回显/解析回写正确）、`optArgs` 2→`["-O2"]`、1→`[]`、0→`["-O0"]`、`cfgToText` 保留 `optimizeLevel` 与新键；`node --check` 通过。

### 补齐：目录字段点击选择 + 相对路径换算（2026-12-28 晚）

- **范围**：属性页三个目录字段改「📂 点击选择」——source.root（源码根）、export.outputDir（导出目录）、publish.outputDir（发布输出目录），类型 `dir`：输入框 + 📂 按钮 + 下方绝对路径预览行。
- **选择流程**：FSA 可用时弹系统目录选择器（`startIn` = 当前扫描根）；选中后在扫描树中用 `isSameEntry` 反查相对路径，换算成**相对当前工程目录**的路径写回 jsonc（编译器按工程目录解析相对路径，jsonc 保持可移植）；所选目录在扫描树之外或浏览器无 FSA 时降级为手动输入（绝对/相对均可）。手输相对路径同样按工程目录解析。
- **预览行**：相对值实时显示「→ CLI 根目录\工程相对目录\该路径」；未设 CLI 根目录时提示先设置。输入框手动编辑也实时刷新预览。
- E2E：`relBetween` 同级→`out\export`、跨工程→`..\MyApp1\lib`（反斜杠/斜杠混用已归一）；`dirHintText` 相对→绝对、无根目录提示；手动输入经 `pickDirField` 写回 config + dirty + 预览刷新；`cfgToText` 保留写入值。

### 调整：入口文件改运行入口下拉（2026-12-28 晚）

- 属性页 `source.entryFile` 由文本输入改为下拉「运行入口」：正式入口（_main_，缺省）/ 测试入口（_test_，-t 运行）。select 支持 `[value,label]` 二元组；选「正式」时**不写 jsonc 键**（删除恢复缺省），选「测试」写入 `entryFile: "Test.sl"`。
- 运行入口生效链：`entryArgs(p)` 在 **▶ 编译并运行 / 🐞 调试运行** 时按选择附加 CLI `-t`（C VM 侧语义 = 执行 `Project._test_` 而非 `_main_`）。
- ⚠ **实测限制**：当前两个 slang 安装（部署版 VM 0.0.76、dev cli-release VM 0.0.70）的 `-t` 均为占位实现（host help 自述 "entry switch is not implemented yet"），`slang run <slb> --test` 也仍跑 `_main_`；C VM 源码 `cli_command.c` 的 `_test_` 分派已存在，待重新构建部署 slang 后下拉才真正切换入口。
- E2E：下拉渲染/缺省选中/jsonc 写删（正式→键删除、测试→`"Test.sl"`）与 `entryArgs` 映射（`[]`/`["-t"]`）全部正确；`node --check` 通过。

### 调整：导出格式去掉 json，默认 binary（2026-12-28 晚）

- release FrontEnd 已禁用纯 json 导出（实测日志：`json export disabled, format 'json' treated as binary`），属性页「导出格式」下拉去掉 `json`，只剩 `binary`（缺省）/ `binary+json`（slb 主产物 + json 调试副本）；新建工程/内置模板默认 `format: "binary"`。
- 兼容旧 jsonc：现存 `"format": "json"` 的文件在下拉中以「json（旧值，重选后按新枚举写入）」附加项如实显示，不静默改写；用户重选后按新枚举落盘（release 编译器本就把 json 当 binary 处理，行为无差）。
- E2E：旧值文件下拉如实显示、重选写回 binary；binary+json 选中正确；新建工程 jsonc `format` 为 `binary`；`node --check` 通过。

### 调整：版本三段合并为整体步进控件（2026-12-28 晚）

- project（mainVersion/subVersion/buildVersion）与 export（versionMain/versionSub/versionPatch）的三个独立数字输入各合并为一个「主.次.修订」组合控件：每段自带 ▲/▼ 步进按钮，支持直接手输；▼ 在 0 处截断；改动即写回对应键并标记 dirty。
- E2E：两段组合控件渲染（3+3 段、初值正确）、▲加一、▼减一并 clamp 0、手输写回、cfgToText 保留、原三段输入不再重复渲染；`node --check` 通过。

### 调整：「编译文件」页新增未收录 .sl 扫描区（2026-12-28 晚）

- renderFilesTab 扫描当前工程目录（含子目录，来自 S.flat 扫描树）下全部 .sl，不在 compileFiles 的条目在表格下方新增卡片灰显，每行行尾带「＋」一键加入清单（默认 core/base、ignore=false、priority=0，加入即标 dirty 并刷新）；已收录条目与工程目录之外的 .sl 不出现在该区。
- E2E：未收录区只含 2 个未登记 .sl（不含已收录与工程外文件）、灰行渲染、点击＋写回 config.compileFiles、加入后从未收录区消失、主表行数联动；`node --check` 通过。

### 调整：「编译文件」页新增 🆕 新建 .sl 文件（2026-12-28 晚）

- 工具栏新增「🆕 新建 .sl 文件」：弹窗输入相对工程目录路径（可含子目录）→ 生成含 `class <名>` + `global.println` 模板（R：类内系统方法须 global 前缀）→ 写盘（FSA 读写模式，自动建子目录）→ 自动加入 compileFiles（core/base、ignore=false，已存在则跳过）→ 标 dirty。非 .sl 后缀与重复文件名拒绝。
- 只读/示例模式降级为下载 .sl 模板，不改配置不写扫描树。
- E2E（模拟 FSA 目录句柄）：按钮存在、非法后缀拒绝、创建写盘内容正确、扫描树登记、自动入清单+dirty、重复拒绝、只读模式不改配置；`node --check` 通过。

### 调整：未收录 .sl 扫描改为「扫描树优先 + 服务端 /list 兜底」（2026-12-28 晚）

- slpm_server.c 新增 `POST /list`：`{"path":"<绝对目录>","ext":".sl"}` → `{"ok":true,"files":[相对路径…],"count":N}`，递归深度 ≤8、上限 5000、跳过 node_modules/.git/.vs/.idea/__pycache__/.doubao/$RECYCLE.BIN，路径统一 `/` 分隔；已重建 slpm-server.exe 并重启（7788 在线）。
- 页面 renderFilesTab：FSA 扫描树里有工程文件时用扫描树；否则（只读/内嵌浏览器打开）经 CLI 桥接 /list 从磁盘扫描工程目录，结果缓存到 `p._slList`，拉到后自动重渲染；未收录条目灰显、行尾 ＋ 一键加入不变。
- E2E：demo 环境 + mock /list → 未收录区只含 2 个未登记文件（不含已收录）、缓存生效、＋加入写回 config、加入后消失；真实服务端 /list 实测 `D:\project\test\slang\webproj\MyApp2` 返回 `MyApp2222.sl`；`node --check` 通过。
- 已知坑：`构建slpm服务器.ps1` 为 UTF-8 无 BOM，Windows PowerShell 5.1 按 ANSI 读取会乱码报语法错，须用 pwsh 7 执行；重建前先 Stop-Process slpm-server（exe 被占用会 LNK1104）。

### 调整：未收录 ＋ / 新建 .sl 直接写回磁盘 .jsonc（2026-12-28 晚）

- slpm_server.c 新增 `POST /write`：`{"path":"<绝对路径>","content":"<UTF-8 文本>"}` 覆盖写盘（`_wfopen wb`，正确处理中文路径），返回 `{ok,bytes}`；已重建并重启（7788 在线）。
- 页面新增 `addCompileFileToDisk(p, rel)`：加入 compileFiles（core/base，去重）→ `cfgToText` 生成整份 jsonc → FSA 模式 dirHandle 直写 / CLI 在线时经 /write 按 resolveProj 解析出的绝对路径写盘 → 成功后清 dirty、同步 rawJsonc；FSA 与 CLI 均不可用才退化为内存 dirty 并提示手动保存。
- 「＋」与「🆕 新建 .sl」的自动入清单均改走该函数，写盘成功 toast 不再提示「记得保存」。
- 验证：真实服务端 /write 写回含中文注释 jsonc 逐字节正确；E2E（mock /list + /write）确认点击＋触发写盘（路径 = 工程目录\jsonc 名、内容含新条目与原有键）、dirty 清除、rawJsonc 同步；FSA 分支直写成功；重复加入不再写盘；`node --check` 通过。
- 注意：/write 走 cfgToText 整份重生成（与「配置编辑」保存一致），jsonc 内注释会丢失。

### 调整：未收录 .sl 改目录树展示（2026-12-28 晚）

- 「工程内未收录的 .sl」区改为父子目录树：按相对路径构建层级（📁 目录节点带 .sl 计数，文件为叶子行），目录可点击折叠/展开（折叠态记 S.slTreeCollapsed，重渲染保留）；文件行尾仍为 ＋ 一键加入并写回 .jsonc（data-add 带完整相对路径，深层嵌套不受影响）。
- E2E：多级目录正确分树（framework/data/logic/ui/deep 五个目录节点、6 文件归位）、折叠/展开联动、深层文件 ＋ 写回内容含完整路径；`node --check` 通过。

### 调整：未收录 .sl / 编译清单路径可点击打开编辑器（2026-12-28 晚）

- slpm_server.c 新增 `POST /read`：`{"path":"<绝对路径>"}` → `{ok, text}`（UTF-8 转义输出，上限 2MB）；已重建并重启（7788 在线），实测读取真实 `MyApp2222.sl` 正确。
- 页面：未收录树的文件名、编译清单主表的路径均改为可点击 → openCode 在代码编辑器预览/编辑（灰色仅表示「未加入 compileFiles」）；openCode 增加只读/CLI 兜底——文件不在扫描树时经 /read 取内容缓存进 S.flat（rel=工程dir/相对路径）再打开，重复打开命中缓存；FSA 模式直读扫描树。
- E2E（mock /list + /read）：树文件名点击 → /read 路径正确 → 编辑器内容正确、缓存登记、rel 统一为完整路径；主表路径点击 → 编辑器打开；`node --check` 通过。

### 调整：「库与模块」页保存按钮 + 库说明 + 关联关系（2026-12-28 晚）

- 工具栏新增「💾 保存到 .jsonc ●」（dirty 时带 ● 标记）：提取共享 `writeJsoncToDisk(p)`（FSA 直写 / CLI /write 写盘、成功后清 dirty 同步 rawJsonc），addCompileFileToDisk 复用该函数；写盘失败按具体原因提示。
- 新增「🔗 关联关系」卡：逐条引用展示来源关系——官方库=「官方库直查（编译器从安装包 lib\\ 解析）」；本地模块=关联扫描树中同名源工程（含源工程路径 → out/export/<模块>/<模块>.module.slb 产物路径，缺失可 🔧 修复）或外部产物（spm install 兜底说明）。
- 官方库预设卡补「库的说明」表：Core/Std/Math/Render/Tensora/SLangQT 六库用途说明 + 已引用标记，chip 悬停也有 tooltip。
- 本地模块引用路径可点击 → 编辑器预览（官方库裸名不可点，无本地文件）。
- E2E：保存按钮存在、改 name → dirty → 保存触发 /write 且内容含改动、官方/本地关联关系文案正确、库说明渲染、本地路径可点不炸；`node --check` 通过。
- 补充：引用主表（上方第一卡）新增「说明 / 关联」列——官方库行显示库用途说明、本地模块行显示来源关联（源工程→产物 / spm 兜底），下方关联关系卡与库说明表保留。E2E 增列：主表第 0 行含「语言核心」、第 1 行含「spm install Std」。

### 调整：global.data/macro/replace 由 JSON textarea 改键值表编辑（2026-12-28 晚）

- 配置页 global 卡三段改为结构化键值表：每行 = 名 input + 值 input + 🗑，块头带「＋ 添加」；改名/改值/增删即按行快照重建对象写回 config.global，全部删除时移除该键。
- 值类型保留：渲染时按原值类型标注（number/boolean/string），编辑后按原类型转换（数字/布尔保留类型，其余存字符串），避免字符串误转数字；对象类型值显示 JSON 文本（复杂值建议走 raw 源码编辑）。
- 原 globaljson textarea 绑定移除。
- E2E：数字 3→5、布尔 true→false 类型保留、改键名、＋添加写回、🗑删除移除整键、cfgToText 保留全部改动；`node --check` 通过。

### 调整：global.data/macro/replace 独立为「全局数据」标签页（2026-12-28 晚）

- 顶栏新增「全局数据」标签（概览/编译文件/库与模块/**全局数据**/配置编辑/代码编辑），data/macro/replace 三块各自独立卡片竖排：块头=图标+标题+条数 pill+「＋ 添加」，块体=说明行+键值表（键 34% / 值 66%，输入框加大、悬停高亮）。
- 键值绑定抽为共享 `bindKvEditors(p, rootPane)` / `kvApply(p, k, rootPane)`（pane 选择器隔离，行数变化同步刷新条数 pill 而不重建表单）；类型保留语义不变。
- 配置编辑页 global 卡改为跳转说明（当前条数汇总），不再内嵌键值表。
- 「💾 保存到 .jsonc」在全局数据页工具栏，复用 writeJsoncToDisk 真写盘。
- E2E：标签切换、三卡竖排渲染、数字类型保留、＋添加（replace 空块）写回、保存 /write 内容含 global 全部改动、dirty 清除、配置页已无键值表；`node --check` 通过。

### 调整：全局数据每条增加类型列（string / int / float，2026-12-28 晚）

- 键值表新增「类型」下拉列：string / int / float 三选一（入 jsonc 的合法值类型）；初始类型按原值自动判定（整数→int、小数→float、其余→string），新增行默认 string。
- 值按所选类型转换写回：int=parseInt、float=parseFloat（非法→0）、string=原文；切换类型后改值即按新类型落盘。
- E2E：初始类型判定（string/int/float）、切换 float→0、int→string 保留文本、float→int 截断 2.9→2、新增行默认 string、float 3.14 写盘类型正确；`node --check` 通过。

### 调整：全局数据使用方法 tips 弹窗（2026-12-28 晚）

- 工具栏「❓ 使用方法」弹出三段合并教程；每块卡头新增「❓」单段弹窗（showHtmlModal，等宽代码块示例 + 知道了/遮罩关闭）。
- 内容与 `md/project/project-config-jsonc-guide.md` §4.6-4.8 对齐：data（注入为 Project 静态成员、`global.<名>` 读取、复杂值走 raw、Project 同名成员优先、根级 data 已废弃 LID 20041）；macro（编译期定稿、覆盖优先级 jsonc<SL_MACRO_<名><--macro<_before_()、static if 废弃改 @Exclude）；replace（已解析未消费、值须 string、建议改用 macro+@Exclude）。
- E2E：合并弹窗含三段标题与关键示例、单段弹窗只含该段、知道了/遮罩关闭、键值表不受影响；`node --check` 通过。

### 调整：移除配置编辑页的「global · data / macro / replace」跳转卡（2026-12-28 晚）

- 三段已独立为「全局数据」标签页后，配置编辑页原跳转说明卡（条数汇总）按用户要求移除，配置页直接保留 imports/spm、顶层数组段与 references/compileFiles 说明卡。
- 回归：全局数据页 E2E（类型判定/切换/添加/写盘）全通过；`node --check` 通过。



### 新增：结构声明（struct）独立标签页 + 拖拽树（2026-12-28 晚）

- 顶栏新增「结构声明」标签（概览/编译文件/库与模块/全局数据/**结构声明**/配置编辑/代码编辑），namespace/class/data/enum 预声明树从配置编辑页提取为独立条目式编辑页；配置编辑页不再内嵌 struct 编辑（ROOT_JSON_SECS 去除 struct，仅保留说明卡跳转提示）。
- 启用语义：勾选「启用结构体预声明」= jsonc 顶层写入 struct 键（数组形态，语义对齐 `md/project/project-config-jsonc-guide.md` §4.8，旧 {"tree":[]} 对象形态无效）；取消勾选 = 整键移除。未启用态显示空态引导。
- 树编辑：每行 = ⋮⋮拖拽柄 + kind 下拉（namespace/class/data/enum，切换保留名称与 children）+ 名称行内编辑 + children 条数 pill + ＋子/▲▼/🗑；namespace 可嵌套 children，class/data/enum 为叶子；子节点缩进虚线层级展示。
- 拖拽：行拖放到 namespace 行中段（33%~67%）= 变为其子节点、上/下边缘 = 排到该行前/后、拖到底部虚线区 = 移到根级；structMove（child/before/after 三模式，含同父移除后索引左移修正、子树防护）+ structMoveToRoot；S.dragStruct 承载拖拽路径。
- 工具栏：＋namespace/＋class/＋data/＋enum 根级添加、「💾 保存到 .jsonc」复用 writeJsoncToDisk 真写盘、「❓ 使用方法」弹窗（数组形态/节点类型/用途示例，对齐 guide §4.8）。
- CSS：.sttree/.strow(grab+hover)/.dragover-top/-bottom(2px 边线)/.dragover-in(虚线底)/.stkids(缩进虚线)/.stdrophint(+dragover)/.chkline。
- E2E（e2e_struct.js，15 项全过）：tab 存在、未启用空态、配置页无 struct 编辑、勾选启用+标脏、根级添加、namespace 改名、＋子、子节点改 class+改名、拖拽 child 嵌套、同层 after 排序、移回根级、保存 /write 内容含 struct、取消勾选键移除、❓弹窗；另验 ondragstart/dragover/drop/根级 drop 四处绑定；`node --check` 通过。

### 调整：compileFilter 白名单改点选添加，不再手动输入（2026-12-28 晚）

- 配置编辑页 compileFilter 的 groups/tags 由「逗号分隔文本输入」改为 chip 点选：已选值=蓝色 pill+✕ 移除，空态=「空 = 不过滤」虚线 pill；添加走「＋ 从编译列表添加…」下拉，候选值=compileFiles.files[].group/tag 去重汇总（每项带文件计数，如 core（2 个文件）），来源即「编译文件」页的编译清单。
- 空候选时显示引导文案「编译列表暂无 group/tag 值（在「编译文件」里给文件设置后这里可点选）」；勾选 isAllGroup/isAllTag 时显示橙色警示「已勾选全部xx，此白名单不生效」。
- 实现：FORM_SECTIONS 类型新增 "cflist"（第 4 元=来源键 group/tag）；renderConfigTab chip 渲染 + .chipx 移除（数组空则 delete 键）+ .cfadd 下拉添加绑定；通用绑定对 checkbox onchange 增加 renderProject() 重建以即时刷新联动警示（勾选框无失焦问题）。
- E2E（e2e_cfilter.js，13 项全过）：无手输 input、已选 chip、候选去重/计数、点选添加、✕ 移除、移空删键、空态 pill、tag 空候选引导反例、isAllGroup 警示显隐；回归 e2e_gkv2/e2e_struct 全过；`node --check` 通过。

### 新增：「导出发布」独立标签页（export / publish 提取，2026-12-28 晚）

- 顶栏新增「导出发布」标签（概览/编译文件/库与模块/全局数据/结构声明/**导出发布**/配置编辑/代码编辑），export（导出控制：moduleName/outputDir/publicExport/format/executable/includeMetadata/stringPoolAsBlob/nativeDll/版本组合/binary/aot/debugText）与 publish（发布设置：mode/outputDir/config/includeLibs/gui）两段从配置编辑页迁出为独立条目式编辑页。
- 工具栏：「💾 保存到 .jsonc」复用 writeJsoncToDisk 真写盘、「❓ 使用方法」弹窗（export 各键语义 + publish 与快速按钮「📦 发布」的消费关系）、当前值摘要行（导出格式/产物形态/构建配置）。
- 重构：表单字段渲染与绑定抽为共享 `formFieldsHtml/formCardHtml/bindFormFields(p, rootSel)`（data-sec 输入、compileFilter chip、版本组合控件、目录选择全复用），配置编辑与导出发布两页共用；配置页仅保留 project/source/compile/compileFiles/compileFilter/global/spm 段。
- E2E（e2e_xpub.js，18 项全过）：tab 存在、两卡渲染、摘要行、format 下拉写配置、executable 勾选、版本 ▲▼ 步进、publish mode、标脏、保存 /write 内容含 export/publish 改动、tips 弹窗、配置页已无 export/publish 且提示文案更新、compileFilter chip 回归；e2e_cfilter/e2e_gkv2/e2e_struct 回归全过；`node --check` 通过。

### 调整：结构声明树改为文件树样式（连线缩进 + 折叠展开，2026-12-28 晚）

- structTreeHtml 重构为树型结构：namespace 行加 ▸/▾ 折叠开关（S.stCollapsed Set 记忆折叠状态，按路径键），叶子行显示 · 占位；每行带类型徽章下拉（namespace 蓝 / class 绿 / data 橙 / enum 紫，rounded pill 配色）＋子节点计数 pill；＋子按钮仅 namespace 行显示。
- CSS：.stkids 竖向连线（::before 1px 竖线）+ 每行横向接管（.strow::before 14px 横线），namespace 行淡蓝底色区分层级，替代原先纯缩进的二维竖排观感。
- 拖拽/排序/删除/保存逻辑不变；折叠状态只影响渲染，不影响模型与写盘。
- E2E（e2e_struct.js 追加）：caret 点击折叠隐藏子树、再点展开恢复；原 15 项断言（拖拽/排序/写盘/取消勾选删键等）回归全过；`node --check` 通过。

### 调整：结构声明强制「仅 namespace 可嵌套」规则（2026-12-28 晚）

- 规则落码：class / data / enum 为叶子，下边不能加子节点——① 拖拽 child 模式目标为叶子时中止并提示（structMove 重构为「先校验目标、后摘除源节点」，修复原先校验失败仍丢节点的缺陷）；② 类型切换守卫：namespace 含子节点时改 class/data/enum 被阻止并提示先移出/删除子节点；③ ＋子按钮与 dragover-in 高亮本就只在 namespace 行出现。
- 提示同步：页面说明与「❓ 使用方法」弹窗补充该规则。
- E2E（e2e_struct.js 追加至 19 项）：拖到叶子 child 中止模型不变、含子 namespace 改叶子被阻止；全部断言通过；`node --check` 通过。

### 调整：嵌套规则细化——class 下可嵌套 class 但不能放 namespace（2026-12-28 晚）

- 规则函数 `structChildKindsOf(kind)`：namespace 下可嵌套任意类型；class 下只能嵌套 class；data / enum 为叶子（不能有子节点）。
- 落点：① structMove child 模式按目标类型校验被拖节点的 kind（class 下放 namespace 提示「只能嵌套 class」）；② 类型切换守卫按新类型允许的子类型集合校验现有 children（namespace 含 class 子节点时可直改 class，含 namespace/data/enum 子节点时阻止）；③ ＋子按钮在 class 行同样出现，class 下新增子节点默认 class 类型（children 懒创建，空数组不写 jsonc）；④ 拖拽 dragover-in / drop child 判定同步按「目标允许 + 拖动节点 kind 合法」高亮。
- structRetype：class 仅在已有子节点时保留 children；tips 示例补充 class 嵌套 class 写法。
- E2E（e2e_struct.js 追加至 22 项）：class ＋子默认 class、namespace 拖入 class 被阻止；全部断言通过；`node --check` 通过。

### 调整：导出发布页去掉格式选项（固定 slb）+ 布局重排（2026-12-28 晚）

- export 的 format 下拉移除（导出固定 slb/binary）：XPUB_SECTIONS 不再含 format 字段；tips 说明改为「格式固定 slb，需 json 调试副本用 CLI --format binary+json 或 raw 加 format 键」；工具栏摘要改为「产物 slb（格式固定）· 产物形态 · 构建」。
- 布局重排为三卡：①「export · 导出控制」（模块名/导出目录/public 导出级别/版本组合 一行，executable/includeMetadata/stringPoolAsBlob 勾选一行，nativeDLL）；②「export · 高级选项（JSON，留空=缺省）」（binary/aot 半宽并排 + debugText 全宽）；③「publish · 发布设置」。新增字段类型 "json2"（半宽 JSON 块）。
- CSS：.form-grid .rawbox 高度改为 auto/min-height 64px（原全局 .rawbox 430px 是 raw 源码区专用，表单 JSON 块被误撑超高）。
- E2E（e2e_xpub.js 更新）：format 字段不存在、binary/aot 半宽、debugText 全宽、摘要含「slb（格式固定）」、写盘内容含 executable/versionMain；20 项全过；`node --check` 通过。

### 调整：export 高级选项 JSON 块改并行勾选/输入（2026-12-28 晚）

- export 高级选项不再用 JSON textarea，新增字段类型 "opts"（spec=4 元组 [子键, 标签, bool/text, 缺省/占位]）：固定选项并行勾选——binary（压缩 DataArea/写 DEBUG 段/严格摘要）、aot（启用 AOT/构建 dll）、debugText（六个快照开关，outputDir 已失效不渲染）；非固定项文本输入（aot.triple/cpu/features，留空不写入键）。
- 语义：键未配置 = 编译器缺省（勾选态直显缺省值并带「未配置 = 全按缺省」标注）；改动只写显式变化的键，对象清空自动 delete 整键。
- 实现：formFieldsHtml opts 分支 + bindFormFields [data-ok] 处理器（主 [data-sec] 绑定改 [data-sec][data-k] 选择器排除 opts 输入）；.optrow/.optchk/.opttxt/.optdef CSS；tips 更新。
- E2E（e2e_xpub.js 更新至 27 项）：无 format/无 JSON textarea、缺省勾选态直显（compressed on/strictDigest off/六快照 on）、取消勾选显式 false、features 文本写入、debugText.code false、写盘含三项改动；全过；`node --check` 通过。

### 调整：jsonc 全键覆盖查缺补漏（2026-12-28 晚）

- 对照 project-config-jsonc-guide.md §3 全字段骨架逐键核查，补齐页面缺失项：
  - publish 增 `libs`（逗号分隔精简携带清单，list 类型）与 `console`（三态下拉：未配置=沿用 GUI / true 双击必弹 / false 必不弹；下拉 true/false 写布尔、空值删键，通用 SELECT 绑定扩展三态布尔）。
  - 配置编辑页「顶层数组段」扩为「顶层数组 / 复杂段」5 块 JSON 编辑：dllImports / vmDlls / **systemCalls**（[{name,returnType,params,isVariadic⚠缺省true,cvmFunction,class}]）/ **plugins**（⚠ 顶层对象 {插件id:{…}}）/ **platform**（{targets,when,fallbackHint,require,variants,override}），标签注明结构形态与易错点。
  - 库与模块页新增「📦 模块依赖（type=module · spm 渠道）」卡：工具栏「📦 模块依赖」三步弹窗添加（name/channel/version），表格行内编辑 name/channel(official|git|url)/url/version + 🗑 删除——references 的 module 渠道条目此前完全无编辑入口。
- 键覆盖现状：project/source/compile/compileFiles/compileFilter/global(data/macro/replace/imports)/struct/references(含 module 条目)/dllImports/vmDlls/systemCalls/plugins/platform/export/publish/spm 全部落页；export.format 按用户决定固定 slb 不提供选项（CLI --format 可覆盖）。
- E2E：新增 e2e_cov.js 17 项（libs 编辑、console 三态布尔写/删、5 块顶层段、systemCalls/plugins JSON 解析、模块依赖卡/改名/添加/删除）；e2e_xpub/e2e_cfilter/e2e_struct/e2e_refs 回归全过；`node --check` 通过。

### 调整：工程树「编译清单 / 引用」分组层级化（2026-12-28 晚）

- 工程树里「编译清单」「引用」两组与子条目不再与目录平铺：组头升级为 `.tnode.tgroup`（组图标 + 名称 + 条目计数 pill + ▸/▾ 折叠开关），子条目包进 `.tnode-kids.tsub` 缩进连线容器，呈现明确的父子层级。
- 折叠：点组头 ▶ 折叠/展开该组（状态存 `S.treeGroupCollapsed`，键 = 工程序号:组标识）；点组名跳对应标签页（编译清单 → 编译文件，引用 → 库与模块）。组计数随条目增减自动更新（runChecks 后重渲染）。
- 实现：renderTree 构建编译/引用虚拟组节点（dirNodes.get(工程目录) 下挂）；#tree 点击委托增加 vg 分支（target.classList.contains("tw") 折叠、否则跳标签页）；CSS 新增 .tgroup/.tentry/.tsub（.tsub::before 竖线接管、.tentry 行样式与普通文件节点区分）。
- E2E：新增 e2e_tree.js——组头渲染（名称含计数、带折叠开关）、tsub 容器与条目数、折叠后条目隐藏（另一组条目仍显示=预期）、再展开恢复、组名点击跳标签页；全过；`node --check` 通过。截图 tree_1440.png。

### 调整：标签体系两层化——「工程配置 / 代码编辑」主层级 + 代码编辑多文件标签（2026-12-28 晚）

- 标签体系改为 VSCode 式两层：顶层主标签「⚙ 工程配置 / 📄 代码编辑」；工程配置层显示原有 7 个配置标签（概览/编译文件/库与模块/全局数据/结构声明/导出发布/配置编辑），代码编辑层显示打开文件的标签条——两层标签条互斥显示。
- 代码编辑升级为多文件：S.editors 数组（S.editor 始终指向激活对象，保存/还原流程零改动）——树中点击 .sl/.sp 新开一个编辑标签，重复打开命中已有标签直接激活；标签条显示文件名 + 未保存橙点 + × 关闭；点标签切换编辑器；脏文件关闭弹确认框（不保存关闭/取消），全部关闭显示空态引导。
- 流转规则：点 .sl/.sp 或打开代码 → 自动切到代码层级；点 .jsonc / 组头跳页 / switchTab(配置类) → 自动切回工程配置层级（switchTab("code") 重定向到 switchMainTab）；代码层级下 renderAll（保存/检查联动）保持编辑器状态。
- CSS：#mainTabs/#tabs/#codeTabs 三条样式 + .ctab/.cdot/.cclose；codeTabs 横向滚动防溢出。
- E2E：新增 e2e_mtab.js 13 项（初始层级、打开/重复打开/切换/脏点/关闭确认/空态、切回配置、switchTab 自动回流、renderAll 保态）全过；e2e_tree/e2e_cov/e2e_xpub/e2e_struct/e2e_cfilter/e2e_clickopen 回归 exit 0；`node --check` 通过。截图 mtab_1440.png。
