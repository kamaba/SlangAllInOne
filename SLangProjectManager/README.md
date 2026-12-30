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
| `slpm_server.c` | **★ 跨平台单文件 C99 源码**（2026-12-30 合并 Win32/Linux 两版）：共享主干用 `#if defined(_WIN32)` 分支自动按平台编译，无需 CMake；WinSock/BSD socket 双后端 + 自研最小 JSON 解析器 + Job 对象/进程组整树超时击杀 + 宽字符 shim 层（`x_fopen/x_stat/x_unlink/x_mkdir` 双平台包装） |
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

### 调整：工程树中工程目录独立图标与配色（2026-12-29）

- 工程目录节点（isProject）不再使用普通蓝色文件夹图标：新增 IC.proj / IC.projOpen——橙色（#f2a444）文件夹 + 内嵌齿轮圆环的「工程」图标，展开/收起两态。
- 名称配色同步区分：.tnode.proj > .nm 橙色加粗（选中态更亮 #ffc36b），与普通目录（蓝图标灰名）一眼区分；嵌套普通目录不受影响。
- E2E：e2e_tree.js 回归过；`node --check` 通过。截图 tree_1440.png 更新。

### 调整：底部终端拆双标签——CLI 终端 / 输出终端（2026-12-29）

- dock 头部 `<b>CLI 终端</b>` 改为双标签切换（.dock-tabs/.dtab）：「CLI 终端」= 命令行 / 编译过程日志 / 退出码；「输出终端」= 只承载运行时数据（程序 println / 运行结果），字体亮度略高于 CLI 区。
- 运行分流：运行 / 调试 Job（cliStart opts.rt）的 stdout 经 feedJobStdout 按行分流——isCliNoise 命中的编译日志（带时间戳的 [HH:MM:SS mmm] 行、[Info/Error/Warning] 标签行、[Completed/Failed] 汇总行、Compile completed/Front compile/[OK]/[exit]/[pid] 等标记行）留在 CLI 终端，其余行进输出终端；流式分块按不完整行缓冲（job.buf）续接，进程结束时 flush 残余行。
- 交互：首个运行时输出自动切到输出终端标签；后台产生运行时输出时输出终端标签亮橙点提示（切过去清除）；清空按钮只清当前标签；compile/test/publish 等非 rt Job 输出仍全量进 CLI 终端（行为不变）。
- E2E：新增 e2e_rtdock.js 11 项（双标签渲染/切换、日志分流、自动切签、行缓冲、清空作用域、非 rt 不分流、has-new 提示点、结束 flush）全过；`node --check` 通过。截图 rtdock_1440.png。

### 调整：库与模块「从树中点选模块」改为「添加工程内模块」弹窗选单（2026-12-29）

- 原「🌲 从树中点选模块」（进入树点击添加模式）替换为「📦 添加工程内模块」：点击弹出列表框，列出扫描树内全部 .slb 模块产物（文件名 + 完整路径，已引用条目标「已引用」pill 且不可选），顶部路径过滤框实时筛选；单击选中、双击直接添加，「取消 / 点遮罩」关闭。
- 确定添加：自动换算为相对工程的路径（../ 前缀），.module.slb 自动提取 name；加入后 markDirty + runChecks + 引用表刷新 + 存在性 toast；未点选时确定被拦截；扫描树无 .slb 时 toast 提示先编译其它工程。
- 编译文件页「从树中点选 .sl」添加模式不受影响（addBanner 文案同步去掉引用分支说明）。
- E2E：新增 e2e_pickmod.js 8 项（列表内容/已引用标记/过滤/点选添加/重复拦截/取消/空列表）全过；e2e_refs/e2e_cov/e2e_mtab 回归 exit 0；`node --check` 通过。截图 pickmod_1440.png。

### 调整：官方库预设点击反馈 + 模块依赖卡官方仓库检索（2026-12-29）

- 官方库预设 chip 点击后：引用表对应行滚动到可见并闪烁高亮 1.6s（.tb tr.flash，移除时行已消失则跳过）；chips 卡说明补充「点击 chip 切换引用：未引用 → 加入；已引用 → 移除」。此前行为本身正常（加入/移除 + toast），但表格在页面上方、chip 在下方，视觉上无反馈。
- 模块依赖卡新增「🌐 官方仓库检索」：关键字输入 + registry 输入（默认 https://www.simple-lang.top，可改）→ 经本地 CLI `spm search <关键字> --registry <地址>` 检索 → parseSpmSearch 解析 stdout（头行「名字␣␣版本」双空格规则 + 描述聚合 + install 行跳过）→ 结果卡片（名称/版本/描述）每项带「⬇ 安装」（spm install --registry，cwd=工程目录，成功后 rescan）与「➕ 加为依赖」（references 加 type=module {name, channel:official, version}）。
- spm CLI 配套修复（Project/Spm/RegistryClient.cs，已重发布 out\cli-release\spm.exe）：官网/后管门户 API 统一返回 {"msg":..,"data":...} 包裹，SearchPackages 原只认 {"packages":[...]} / 裸数组、ParsePackage 原不剥 data 对象 → 全部返回 null 报「索引不可达」。现 SearchPackages 兼容 {"data":[...]}，ParsePackage 兼容 {"data":{...}}。实测 spm search tensor --registry https://www.simple-lang.top exit 0 返回 Tensora 0.1.1。
- E2E：新增 e2e_spmsearch.js 9 项（chip 高亮/移除、解析三态、检索 argv、结果渲染、加为依赖、安装 argv）全过；e2e_pickmod/e2e_refs/e2e_cov 回归 exit 0；`node --check` 通过。截图 spmsearch_1440.png。

### 调整：编译文件「从树中点选 .sl」改为「添加工程内 .sl」弹窗选单（2026-12-29）

- 原「🌲 从树中点选 .sl」（进入树逐个点选）替换为「📄 添加工程内 .sl」弹窗：列出扫描树内<b>未加入编译清单</b>的 .sl/.s 源文件（已收录条目不出现；标题显示「N 个未收录 / 共 M 个」），路径过滤框实时筛选；单击选中、双击直接添加；取消 / 点遮罩关闭。
- 确定添加：换算相对工程路径，缺省 group=core / tag=base / priority=0 / ignore=false；markDirty + runChecks + 清单表刷新 + 存在性 toast；未点选时确定被拦截；全部已收录时 toast「都已在编译清单中」不弹列表。
- 工程内未收录 .sl 树卡（＋号写回入口）保留不变；addMode 添加横幅自此不再有触发入口（基础设施保留）。
- E2E：新增 e2e_picksl.js 7 项（按钮改名/标题计数/已收录排除/过滤/添加/关闭刷新/全收录提示）全过；e2e_cfilter 回归 exit 0；`node --check` 通过。截图 picksl_1440.png。

### 调整：global · imports（命名空间导入）迁至「库与模块」标签页（2026-12-29）

- 配置编辑页的「global · imports」卡移除，迁入库与模块页引用表下方独立卡（🌐 图标）：逗号分隔输入，onchange 即写入内存 global.imports（切分去空、清空=空数组）+ markDirty + toast 提示保存；写盘走工具栏「💾 保存到 .jsonc」。
- 配置编辑页 spm·registry 卡改为整宽（原与 imports 并排 grid2）；references/compileFiles 指引卡文案同步注明 global.imports 已迁至库与模块。
- E2E：新增 e2e_gimp.js 4 项（旧卡移除/新卡回显/写入与 dirty/清空空数组）全过；e2e_refs/e2e_cov/e2e_pickmod/e2e_spmsearch 回归 exit 0；`node --check` 通过。截图 gimp_1440.png。

### 调整：「顶层数组 / 复杂段」独立为「顶层段」标签页（2026-12-29）

- 配置编辑页的「顶层数组 / 复杂段（JSON 编辑）」卡（dllImports / vmDlls / systemCalls / plugins / platform 五段）迁出为独立标签页「顶层段」（renderRootTab，pane-root，位于导出发布与配置编辑之间）：每段一个 JSON textarea + 结构提示，留空 = 删除该键；工具栏自带「💾 保存到 .jsonc」真写盘（writeJsoncToDisk，失败引导回配置编辑手动保存）。
- 配置编辑页同步移除该卡与 rootjson 绑定，指引注释更新；CODE_PANES 增加 "root"。
- E2E：新增 e2e_roottab.js 5 项（配置页移除/标签存在/5 段齐全回显/plugins 对象解析写入/清空删键/非法 JSON 拦截）全过；e2e_cov 同步改判 pane-root（补 cfgNoRoot 断言）回归 exit 0；e2e_gimp/e2e_mtab/e2e_xpub 回归过；`node --check` 通过。截图 roottab_1440.png。

### 调整：「plugins / platform」独立为「插件与平台」标签页（2026-12-29）

- 「顶层段」标签页中的 plugins / platform 两段迁出为独立标签页「插件与平台」（renderPlugTab，pane-plug，位于顶层段与配置编辑之间），并升级为**结构化编辑**：
  - plugins：每插件一卡（✏️ 改 id / 🗑 删除 / ＋ 添加插件，保持键序）；name/version/path/abi/prefix 文本、enabled 勾选、onUnavailable 三态下拉（disable/warn/error，未配置=缺省）、lib 双形态切换（字符串形路径直给 ↔ 对象形 LibSpec：dir/select/delay/files）、插件级 platform 短写 JSON、capabilities 行编辑（type 下拉 + name，增删）、references/sources 逗号清单；提示 signLabelHandle 语法糖不单独编辑。
  - platform：targets/when/fallbackHint 逐字段编辑；require JSON textarea（字段间 AND / 数组内 OR 提示）；variants 行编辑（target/aot/require JSON，增删）；override 行编辑（key 重命名查重、值类型 bool/number/string 下拉 + 按类型解析写入，增删）；顶层数组兼容形态自动识别为整段 JSON 编辑并提示推荐改回对象形。
- 顶层段标签页剩 dllImports/vmDlls/systemCalls 三段，页脚指引更新；工具栏「💾 保存到 .jsonc」真写盘。
- 修复：onUnavailable 下拉选项补 value 属性（否则选中会把「warn · 降级 + 诊断」整串文案写进 jsonc）。
- E2E：新增 e2e_plugtab.js 12 项（标签存在/插件卡回显/字段编辑/capabilities 增删改/references 清空删键/lib 形态切换/添加插件保持键序/platform 字段+require+variants+override/类型切换解析/非法 JSON 拦截/数组兼容形态）全过；e2e_roottab 更新为 3 段断言 5/5；e2e_cov 改 vmDlls 解析断言重跑 exit 0；e2e_gimp/e2e_mtab/e2e_xpub 回归过；`node --check` 通过。截图 plugtab_1440.png。

### 调整：「compileFilter · 编译过滤」迁入「编译文件」标签页（2026-12-29）

- FORM_SECTIONS 中的 compileFilter 段（isAllGroup/isAllTag 勾选 + groups/tags 白名单 chip 与「从编译列表点选添加」下拉）迁出配置编辑页，独立为 CFILTER_SEC 常量，renderFilesTab 在编译清单表格下方渲染该卡（与 group/tag 列同页互为参照），bindFormFields(p, "#pane-files") 绑定 chip 移除与点选添加。
- E2E：e2e_cfilter.js 改判 #pane-files（switchTab("files")）11 项全过 exit 0；e2e_cov/e2e_roottab/e2e_plugtab/e2e_gimp/e2e_mtab/e2e_xpub 回归过；`node --check` 通过。截图 cfilter_1440.png。

### 调整：「spm · registry」迁入「库与模块」顶部（2026-12-29）

- 配置编辑页的 spm · registry 卡迁出，renderRefsTab 在工具栏下渲染为首张卡（#refRegistry，说明留空 = 内置缺省官方源）；onchange 即写内存（清空删整键 spm），保存走工具栏「💾 保存到 .jsonc」；下方「🌐 检索官方仓库」的 spmReg 输入框缺省值改为优先取配置的 registry，与卡联动。
- E2E：新增 e2e_regmove.js 5 项（配置页无残留卡/库与模块首卡即 registry/检索栏缺省联动/写入与清空删键/重渲染回显）全过；e2e_gimp 4/4、e2e_spmsearch 9/9、e2e_cov/e2e_cfilter/e2e_plugtab/e2e_roottab/e2e_mtab/e2e_xpub 回归过；`node --check` 通过。截图 regmove_1440.png。

### 调整：配置编辑页移除「references / compileFiles / global.imports」指引卡（2026-12-29）

- 该卡为跳转说明占位（条目编辑均已迁至专门标签页：编译文件 / 库与模块），按「拆出即删残留」规则整卡移除，refsSummary/gObj 死变量清理；references/compileFiles 汇总本就由「概览」健康检查项承载。
- E2E：e2e_cov/e2e_mtab/e2e_gimp/e2e_regmove/e2e_roottab/e2e_plugtab/e2e_xpub 全部回归过；`node --check` 通过。截图 cfgclean_1440.png。

### 新增：「插件与平台」本地插件检测 + spm 插件市场（2026-12-29）

- renderPlugTab 顶部新增「🔌 本地插件 · 检测与下载」卡（localPluginsScan/localPlugCardHtml）：扫描树内 plugin/<id>/plugin.jsonc 列出本地插件（id / plugin.jsonc 路径点击打开 / 本工程配置状态 pill：已配置·启用|禁用 / 未配置）；未配置项可「＋ 加入 plugins」写入 plugins 段（后续 2026-12-29 晚改为自动读 plugin.jsonc 预填，见下条）；「🔄 重新检测」走 rescanNow 后重渲染；空态提示。
- 卡内嵌「🌐 spm 插件市场」检索栏（#plgKw/#plgReg/#plgSearchBtn，缺省取配置 registry 或官方源）：spm search 解析（parseSpmSearch 复用）渲染结果卡，结果「⬇ 下载」走 spm install <名> --registry <地址>（cwd=CLI 根目录），成功后 rescanNow + 重渲染自动出现在本地列表。
- E2E：新增 e2e_pluglocal.js 7 项（检测/状态 pill/加入 plugins 默认值/检索解析/下载 argv+cwd+重检测/空态）全过；e2e_plugtab 首卡断言修正后 12/12；e2e_cov/e2e_regmove/e2e_roottab/e2e_mtab/e2e_spmsearch/e2e_gimp 回归过；`node --check` 通过。截图 pluglocal_1440.png。

### 新增：顶层段「🔍 检索库文件」弹窗快速添加（2026-12-29）

- renderRootTab 工具栏新增「🔍 检索库文件」按钮 → pickLibFile 弹窗：列出扫描树内全部库文件（.dll/.lib/.a/.so/.dylib/.sl，LIB_FILE_RE；.slb/.md 不计入），每条带扩展名 pill + 路径过滤框，行内两个快速按钮：「＋ dllImports」（path 自动换算相对工程路径、name=文件名去扩展）与「＋ vmDlls」（name=文件名，configuration=Release / platform=x64 缺省，project 留待补填）；已加入的按钮变 ✓ disabled（按 path / name 查重），弹窗保持打开可连续添加，每次添加即时刷新顶层段 textarea。
- E2E：新增 e2e_rootlib.js 6 项（弹窗列表计数/过滤/dllImports 写入与按钮态/vmDlls 写入/跨目录 ../ 换算/关闭后回显）全过；e2e_roottab/e2e_cov/e2e_plugtab/e2e_pluglocal/e2e_regmove/e2e_mtab 回归过；`node --check` 通过。截图 rootlib_1440.png。

### 改进：插件加入自动预填 plugin.jsonc，「＋ 添加插件」改为本地检索弹窗（2026-12-29）

- 「检查已有库后不再手动输入全名」：加入本地插件时自动读取该插件的 `plugin.jsonc`（plugEntryFromManifest，经 parseJsonc 兼容注释）预填 name / enabled / abi / prefix / onUnavailable / platform / lib / capabilities / references / sources / version / path 全部字段；manifest 缺失或解析失败回退缺省值（name=id、enabled=true、abi=1）并 toast 提示。plugAddFromLocal 为 async（readFileEntry 读文件），本地插件卡与弹窗的「＋ 加入 plugins」共用。
- 「＋ 添加插件」按钮改为**本地检测弹窗**（pickPluginAdd）：列出 localPluginsScan 检测到的插件（按 id 排序、路径展示），已配置行标「已配置」pill 且不给按钮，未配置行「＋ 加入 plugins」点选加入（成功后按钮变 ✓ 已加入 + 即时标已配置，弹窗保持打开可连续添加）；空态引导「🌐 spm 插件市场」下载后重新检测；弹窗内保留「⌨ 手动新建」兜底（id=newplugin 顺延，不读 manifest）。
- E2E：新增 e2e_plugprefill.js 6 项（弹窗列表/pill/预填含对象形 lib/按钮态/本地卡预填 abi=3/onUnavailable/手动新建兜底/坏 JSON 回退缺省）全过；e2e_pluglocal 断言改预填语义后 7/7、e2e_plugtab 添加插件断言改弹窗+手动新建后 12/12；e2e_rootlib/e2e_roottab/e2e_regmove/e2e_mtab/e2e_xpub/e2e_cfilter/e2e_cov/e2e_gimp/e2e_spmsearch 全套回归 exit 0；`node --check` 通过。截图 plugprefill_1440.png。

### 新增：「环境检测」独立大栏目（2026-12-29）

- cfg 层标签新增「环境检测」（data-tab="env"，位于概览之后；renderEnvTab，pane-env）——**不依赖选中工程**（未选工程时也渲染）：顶部「🧭 一键自检并关联」（envSelfCheck，按 本地命令服务 → CLI 根目录 → slang 工具链 → spm 顺序校验并自动校准，步骤逐条写入 CLI 终端 ✓/⚠/✗，全过 toast「环境已全部关联」）+「🔄 重新检测」（probeCli）。
- 四块统计 + 四卡：① 本地命令服务（服务地址/桥接形态；离线时给三种启动引导：双击 slpm-server.exe / 安装服务.ps1 注册 Windows 服务开机自启 / 启动CLI桥接.ps1 兜底，附浏览器 LNA 拦截说明）；② slang 工具链（slang.exe/spm.exe 路径；没有环境时给获取引导：官网 www.simple-lang.top 下载发布包 / 仓库 out\cli-release 开发构建，「🔎 探测并校准 slang.exe」按根目录→父目录→常见部署位置 /detect 定位并写回服务配置，服务离线时按钮禁用）；③ CLI 根目录（当前值 + 校验态，「📂 设置」需与扫描目录一致或其上级）；④ 浏览器与宿主能力（Windows / FSA 直写 / 当前模式 / 内嵌浏览器私网拦截提醒）。
- E2E：新增 e2e_envtab.js 9 项（标签+四卡渲染/离线引导三件套/下载引导/离线自检 ⚠ 步骤（stub /health 断网——本机真跑着 slpm-server 时在线分支会弹根目录模态）/重新检测在线回显/探测校准 toast/一键自检全 ✓ + toast）全过；e2e_mtab/e2e_plugtab/e2e_plugprefill/e2e_pluglocal/e2e_roottab/e2e_rootlib/e2e_regmove/e2e_xpub/e2e_cfilter/e2e_cov/e2e_gimp/e2e_spmsearch 全套回归 exit 0；`node --check` 通过。截图 envtab_1440.png。

### 修复：大目录扫描静默截断导致本地插件搜不到（2026-12-29）

- 现象：扫描 `D:\project\test\slang`（30494 个文件）后「插件与平台」本地插件检测为空——根因是 walkFsa 硬上限 `S.flat.size > 12000` 在递归中途静默停止，`plugin/<id>/plugin.jsonc` 子树没进扫描树。
- 修复：文件数上限 12000 → **60000**、目录深度 8 → **12**（覆盖大体积发布包 + 十余插件目录）；命中上限改为**显式提示**——`S.scanTruncated` 标志透出到三处：扫描统计行「⚠ 扫描不完整」（tooltip 说明后果）、「扫描完成」toast 转 warn 并附引导、本地插件检测空态（卡片与添加弹窗两处）追加「plugin/ 子树可能没扫进来——请重新打开文件夹或换更小的扫描目录」提示。
- E2E：新增 e2e_scantrunc.js 4 项（统计行 ⚠ / 插件空态截断引导 / 未截断无提示 / 字段缺省）全过；e2e_pluglocal/e2e_plugtab/e2e_mtab/e2e_envtab/e2e_cfilter 回归 exit 0；`node --check` 通过。

### 改进：本地插件改为固定结构 CLI 直读，不再依赖深扫描（2026-12-29）

- 依据 plugin 目录固定结构（`<CLI根>\plugin\<id>\plugin.jsonc`），本地插件检测改为**经本地命令服务直读**，不再依赖整树扫描：`localPluginsScanCli` 用服务端现成的 `/list`（path=`<CLI根>\plugin`，ext=`plugin.jsonc`，子树浅递归）列出全部插件清单，`/read` 逐个读 plugin.jsonc 内容（UTF-8），缓存到 `S.cliPlugins`（含 id / 相对路径 / 绝对路径 / manifest 文本）；目录不存在或无命中返回 null。
- 触发时机：切到「插件与平台」标签自动直读一次（仅真实 FSA 会话，demo/只读走扫描树）；「🔄 重新检测」优先 CLI 直读、失败回退重扫扫描树。卡片/添加弹窗标来源 pill（「CLI 直读」/「扫描树」）；「＋ 加入 plugins」优先用 CLI 读到的 manifest 文本预填（不再依赖扫描树文件句柄）。
- 实测：本机 7788 slpm-server `/list` 直读 `D:\project\test\slang\plugin` 命中 9 个 plugin.jsonc、`/read` 读回 echo 清单（含注释头），页面 `parseJsonc` 正常解析。
- E2E：新增 e2e_plugcli.js 7 项（自动直读 3 插件排序+内容/CLI 直读 pill/加入预填 abi=3/onUnavailable/重新检测直读/失败回退扫描树/弹窗列表/弹窗预填）全过；e2e_pluglocal/e2e_plugtab/e2e_plugprefill/e2e_scantrunc/e2e_mtab/e2e_envtab/e2e_cfilter/e2e_regmove/e2e_rootlib/e2e_roottab 全套回归 exit 0；`node --check` 通过。截图 plugcli_1440.png。

### 改进：顶层段「检索库文件」改为「扫描树 ∪ CLI 直读」弹窗（2026-12-29）

- 背景：顶层段（dllImports / vmDlls）原来的「检索库文件」只依赖扫描树，CLI 根目录下的库（尤其 `<CLI根>\plugin\<id>\lib\*.dll|*.so`）没扫进来就搜不到；且旧弹窗空态直接 toast 退出，没有可操作的列表。
- 改动：`pickLibFile` 重写——CLI 在线（真实 FSA 会话）时先 `cliListLibFiles` 经服务端 `/list` 直读两个目录：**当前工程目录** + **`<CLI根>\plugin`**（× 6 扩展名 dll/lib/a/so/dylib/sl）；`absToRelProj` 把绝对路径换算成相对工程的 `./`·`../` posix 相对路径。弹窗合并两源（CLI 直读条目优先，按 normPath 去重，rel+fname 排序），标题实时显示命中数；空态区分「检索中…」与「两源都无」（附引导文案）。「＋ dllImports / ＋ vmDlls」快速加入逻辑不变（path=相对工程路径，name=文件名去扩展）。
- E2E：新增 e2e_rootlibcli.js 3 项（CLI 直读填充 4 条按相对路径排序含 `../plugin/echo/lib/e.so` + `.sl` 计入 / 直读条目快速加入 dllImports+vmDlls / 路径过滤）全过；e2e_rootlib 更新为 data-rel2 按钮语义 + 排序断言 6/6；全套回归（roottab/plugcli/pluglocal/plugprefill/plugtab/mtab/cov/xpub/envtab/scantrunc/regmove/cfilter/pickmod/picksl/spmsearch/rtdock 等）exit 0；`node --check` 通过。截图 rootlibcli_1440.png。
- 备注：e2e_format/e2e_kv/e2e_cfg_full/e2e_dirpick/e2e_rtdock_dbg 为历史遗留旧用例，断言的是已按需求移除/搬走的旧 UI（导出格式选项、旧全局数据内联编辑器、旧手输目录框），不在现行回归清单内。

### 调整：「顶层段」标签页更名为「原生扩展」（2026-12-29）

- 用户反馈「顶层段」名称不明确。该页实际承载 dllImports（原生 DLL 导入）/ vmDlls（CVM 扩展 DLL）/ systemCalls（系统方法注册表）三段，更直观的名字是「原生扩展」。
- 改动四处可见文案：标签按钮「顶层段」→「原生扩展」；卡片标题「顶层数组 / 复杂段（JSON 编辑）」→「原生扩展（原生 DLL / CVM 扩展 DLL / 系统方法注册表）」；工具栏 hint 同步改写；保存 toast「顶层数组 / 复杂段已保存…」→「原生扩展段已保存…」；检索库文件弹窗说明「稍后在顶层段补填」→「稍后在「原生扩展」标签页补填」。pane id / data-tab=root / renderRootTab 等内部标识不变，旧链接与 E2E 选择器不受影响。
- 回归：e2e_roottab / e2e_rootlib / e2e_rootlibcli / e2e_cov / e2e_plugtab / e2e_xpub / e2e_regmove / e2e_cfilter / e2e_mtab 全部 exit 0；`node --check` 通过。截图 roottag_1440.png。

### 调整：「检索库文件」排除 plugin 目录（2026-12-29）

- 用户反馈：检索库文件时要把 plugin 目录除外——插件自带的库（如 `<CLI根>\plugin\<id>\lib\*.dll`）不该混进工程原生依赖候选列表。
- 改动：① `cliListLibFiles` 直读源去掉 `<CLI根>\plugin`，只查工程真实目录（/list 请求 12 次 → 6 次）；② 新增 `LIB_PATH_EXCLUDED_RE`（`(^|\/)plugin(\/|$)`），CLI 直读返回结果与扫描树来源统一过滤含 plugin 目录段的路径（`plugins2/` 等非 plugin 目录段不误伤）；③ 弹窗说明与空态文案注明「plugin 目录除外——插件自带的库不作为工程原生依赖候选」。
- E2E：e2e_rootlibcli 重写为 4 项（只查工程目录 / plugin 子路径过滤 / 快速加入 / 扫描树来源同样排除且 plugins2 不误伤）全过；roottab/rootlib/cov/plugtab/plugcli/pluglocal/plugprefill/xpub/regmove/cfilter/mtab/envtab/scantrunc/pickmod/picksl/spmsearch/rtdock 全套回归 exit 0；`node --check` 通过。截图 rootlibcli_1440.png。

### 调整：「检索库文件」不再收录 .sl 编译源文件（2026-12-29）

- 用户反馈：.sl 是编译文件（归「编译文件」标签页管理），不应在「原生扩展 → 检索库文件」里出现。
- 改动：`LIB_FILE_RE` / `LIB_EXTS` 去掉 `sl`（检索范围 = .dll/.lib/.a/.so/.dylib），直读 /list 不再请求 `.sl` 扩展，扫描树来源同步排除；弹窗说明与空态注明「plugin 目录与 .sl 编译源文件除外」。
- E2E：e2e_rootlibcli 4/4（不再请求 .sl 扩展 / 仅 mylib.dll 计入 / 快速加入 / 扫描树 .sl 与 plugin 段排除且 plugins2 不误伤）；e2e_rootlib 更新断言 4 个库文件（.sl 排除）6/6；roottab/cov/plugtab/xpub/mtab/pickmod 回归 exit 0；`node --check` 通过。截图 rootlibcli_1440.png。

### 改进：原生扩展三段改为「表格 + 属性」结构化编辑（2026-12-29）

- 用户反馈：添加条目后也要格式化显示，做成好看的表格 + 属性编辑，不要直接怼 JSON。
- 改动：renderRootTab 重写——三段各为一张 `.tb` 表格（列头带字段说明 + 条数 pill）：
  - **dllImports**：path / name / alias 逐格输入框，static 勾选框，functions 折叠展开编辑（`[{name,symbol,sig}]` JSON，summary 显示「N 个函数」），🗑 删除；
  - **vmDlls**：name / project 输入框，configuration（Release/Debug）与 platform（x64/x86/AnyCPU/arm64）下拉框，🗑 删除；
  - **systemCalls**：name / returnType / cvmFunction / class 输入框，isVariadic 勾选框（缺省 true），params 字符串数组用**逗号分隔输入框**（复杂形态自动切 JSON 折叠编辑），🗑 删除；
  - 每段「＋ 添加」追加缺省行并重渲染；单元格改动即写回 config（dirty 标记）并同步该段 JSON 源码区；JSON 源码降级为每段折叠区（advanced 兜底，改动后反向刷新表格）；空段显示「暂无条目」引导；单对象形态自动包装为数组编辑（dllImports 旧段名 lib 兼容读取不变）。
- E2E：新增 e2e_rootcells.js 6 项（三段表格渲染回显 / 单元格改值写回+源码同步+dirty / params 逗号解析+functions JSON 编辑 / ＋添加缺省行 / 🗑删除 / 空态引导）全过；e2e_roottab/e2e_rootlib/e2e_rootlibcli/e2e_cov/e2e_plugtab 等 19 套现行回归 exit 0；`node --check` 通过。截图 rootcells_1440.png。

### 调整：配置编辑 bool 项文案「支持 ++ / --」→「支持单行表达式使用 ++ --」（2026-12-29）

- isSupportDoublePlus 字段的显示文案按语义精确化：不是全局支持自增/自减，而是仅在单行表达式中使用 ++ --。

### 调整：环境检测拆分——顶栏全局弹窗 + 「工程环境」标签页（2026-12-29）

- 用户反馈：最上边也要有环境检测；工程配置里原「环境检测」应改成与当前工程相关的检查。
- 改动：
  - **顶栏全局入口**：新增「🩺 环境检测」按钮（任何时刻可用，不依赖选中工程）→ 宽版弹窗（showHtmlModal 新增 wide 参数，980px）承载原四卡（本地命令服务 / slang 工具链 / CLI 根目录 / 浏览器能力）+ 一键自检并关联 / 重新检测 / 探测校准 / 设置根目录，全部交互在弹窗内闭环（刷新时就地重建弹窗内容）。
  - **工程环境标签页**（原「环境检测」更名）：检查项全部与当前工程相关——统计行（入口 .sp / 配置 .jsonc / 编译文件与缺失数 / 引用与本地缺失数）、工程文件可达性卡、该工程的 CLI 快捷操作（编译/编译并运行/调试/测试/环境修复）、编译文件缺失就地列出、引用缺失就地列出，缺失项带「🔧 环境修复」与「管理 →」跳转；全局环境以摘要 chips（服务/slang/根目录）+「🩺 全局环境检测」按钮呈现。
  - renderEnvTab 重构为 envContentHtml + bindEnvContent 复用（无工程态 pane 仍渲染全局环境）；renderEnvTab 保留给无工程分支。
- E2E：e2e_envtab 重写为 8 项（工程环境页渲染/缺失列出/顶栏弹窗离线引导/离线自检 ⚠/弹窗内重新检测/探测校准/一键自检全 ✓ + 弹窗保持/工程页入口打开同一弹窗）全过；19 套现行回归 exit 0；`node --check` 通过。截图 penv_1440.png、envsplit_1440.png。

### 调整：「工程环境」标签页合并进概览（2026-12-29）

- 用户反馈：工程配置里的环境检查与当前工程相关，没必要独占一个标签页——合并到概览。
- 改动：
  - 删除「工程环境」标签与 pane-env（CODE_PANES 移除 env、标签按钮与容器删除、renderProject dispatch/cleanup 去除 env 分支），envContentHtml/bindEnvContent/openEnvModal/envSelfCheck 保留供全局弹窗复用。
  - 概览页并入环境要素：CLI 快捷操作卡更名「🖥 CLI 快捷操作与环境」，新增环境摘要 chips（🖥 服务 在线/离线、🛠 slang 已校准/未就绪、📦 spm 就绪/未就绪、📂 根目录 已校验/未校验）+「🩺 全局环境检测」按钮（#ovEnvCheck，打开与顶栏相同的全局弹窗）；存在性检查卡与编译文件/引用卡的缺失项就地带「🔧 环境修复」按钮（data-cli=fixenv）；data-cli 绑定域扩大为整个 #pane-overview。
  - 全局环境检测入口收敛为两处：顶栏「🩺 环境检测」按钮 + 概览卡内按钮，均打开同一宽版弹窗。
- E2E：e2e_envtab 再次重写为 8 项（env 标签移除 + 概览含摘要 chips/ovEnvCheck/存在性检查/fixenv/缺失列出、顶栏弹窗离线引导、离线自检 ⚠、stub 在线重新检测、探测校准、一键自检全 ✓ + 弹窗保持、概览入口开同一弹窗 + 在线态 chips 刷新）8/8 全过；34 套回归全部 exit 0；`node --check` 通过。截图 ovmerge_1440.png。

### 增强：resolveProj 历史根目录自动校正（2026-12-29）

- 背景：用户遇到「[定位失败] CLI 根目录 D:\project\lang 下找不到 MyApp1/MyApp.sp」——根目录 localStorage 残留旧值（D:\project\lang），而工程实际在 D:\project\test\slang\webproj\MyApp1（扫描目录 webproj 挂在 D:\project\test\slang 下）。根目录只能手动设置写入，历史残留错值后每次都要手动重设。
- 改动：resolveProj 增加「历史成功根目录」二次防线——
  - 新增 rootHistory()/addRootHistory()：定位成功时把当前根目录记入 localStorage `slang-pm-roothist`（去重、当前值置顶、保留最近 3 个）。
  - 当前根目录下全部候选（root+dir / root / root+扫描目录名+dir / root+扫描目录名）均 /exists 失败后，自动逐个尝试历史根目录的同一候选组合；命中即切换 S.cli.rootPath（写回 localStorage slang-pm-rootpath 并标记已校验），终端输出「[根目录自动校正] …已自动切换」+ toast，继续正常流程。
  - 无历史或历史均不命中时维持原引导（改根目录弹窗 + 已尝试列表），不误切根。
- E2E：新增 e2e_roothist.js 4 项（错值根目录自动校正到 webproj\MyApp1 并切换+持久化 / 校正终端输出与 toast / 成功定位记录历史置顶去重 / 无历史不误切根走原引导）4/4 全过；35 套回归全部 exit 0；`node --check` 通过。

### 增强：根目录反复弹窗治理 + slang.exe 位置探测候选（2026-12-29）

- 背景：用户反馈「已设置好 slang 目录，但编译并运行一直让输入」——实测服务在线、/exists 可达、正确根目录下链路一步定位成功；高频误因是把「探测并校准 slang.exe 位置」当成了「CLI 根目录」（两者是不同配置），叠加根目录设置成功但候选定位失败时每次点击都重复弹同一个输入框。
- 改动：
  - requireRootPath 弹窗标题改为「设置 CLI 根目录（工程所在根目录，非 slang.exe 位置）」，提示文案明确区分两个配置并给出工程路径推根示例；智能预填：历史成功根目录 > slang.exe 所在目录 > 扫描目录名，多个候选时在文案里列出；设置成功也记入历史。
  - resolveProj 二次防线扩展：除历史根目录外，自动探测 slang.exe 所在目录及其上级（服务指向部署包时根目录常与之一致），命中即自动切换。
  - 同一根目录值的重设弹窗每会话只弹一次（S.rootPromptFor 去重）；再次失败改为终端输出引导（重新点选扫描目录或换根目录），不再打断操作。
- E2E：e2e_roothist 4/4、e2e_envtab 8/8 复跑通过；35 套现行回归全部 exit 0；`node --check` 通过。

### 新增：slpm-server 静态文件伺服（官网 /pm → 本地工程管理链路，2026-12-29）

- 背景：官网（localhost:4321）导航「工程管理」→ `/pm` 检测页探测 `127.0.0.1:7788/health` 在线后自动跳转 `http://127.0.0.1:7788/工程管理.html`——但 `slpm_server.c` 的 GET 分派里只有 `/health`，其余一律 `resp_err("not found")`（32 字节 JSON），跳转必然失败。该静态伺服此前从未存在过。
- 改动（`slpm_server.c`）：
  - 新增 GET 兜底分支 → `h_static`：URL 路径 `%XX` 解码（支持中文文件名）；仅允许**单层文件名**（禁 `..`、子目录、绝对路径），`/` 与空路径默认回「工程管理.html」；按扩展名白名单回 Content-Type（.html/.htm/.md/.png/.ico/.js/.css/.json/.ps1），响应带 ACAO:* 与 Access-Control-Allow-Private-Network（与 JSON 端点一致）。
  - **编码坑**：文件名 `%XX` 解码后是 UTF-8 字节，宽化必须走现成 `utf8_to_wide`（CP_UTF8）；首版用 `_snwprintf(L"%hs")` 按 ANSI 代码页转换导致中文文件名 fopen 全失败（表象仍是 not found），已修。
- 构建坑：`构建slpm服务器.ps1` 是 UTF-8 无 BOM，Windows PowerShell 5.1 按 GBK 读会 ParserError——必须用 pwsh 7 执行；重建前先杀旧 slpm-server 进程（exe 被占用 + 端口占用）。
- 验证：`GET /工程管理.html` → 200 / 290845 字节 / text/html（含最新页面）；`GET /` → 同页；/health 正常；playwright 全链路（4321 首页 → 点导航「工程管理」→ /pm 探测 → 自动跳转 7788 → 页面加载、S.cli.online=true）通过。截图 pmchain_1440.png。

### 新增：服务未启动引导弹窗 + probeCli 状态修正（2026-12-29）

- 用户要求：工程管理页没发现 server 启动时要弹框提醒；用户没有这个服务时告知去官网下载并跑起服务，或走安装包模式。
- 改动：
  - 新增 `openSrvGuideModal()`：标题「本地命令服务未启动」，正文说明影响范围（编译/运行/调试/发布不可用，浏览/编辑不受影响）+ 两条启动路（① 双击同目录 slpm-server.exe 或管理员运行 安装服务.ps1 注册 Windows 服务开机自启；② 官网 simple-lang.top/download 下载发布包解压即用或安装包模式安装）+ 三按钮（🔄 重新检测——在线即自动关窗 / 🩺 打开环境检测 / ⬇ 下载发布包·安装包）。
  - 触发点：boot 探测离线时弹一次（每页加载最多一回）；顶栏「CLI ○ 离线」徽标点按探测仍离线时也弹。
  - **顺手修 probeCli 陈旧在线 bug**：原实现只在「从未连上过」时才置离线（`if (!S.cli.base)`），服务停掉后徽标永远显示在线、弹窗永不触发；改为以本轮探测结果为准（全部基地址失败 → base 清空 + 离线）。
- E2E：新增 e2e_srvguide.js 5 项（boot 离线弹窗含三条路要素 / 离线重检不误关窗 / 在线重检自动关窗 / 在线加载不弹 / 离线点徽标弹窗）5/5 全过；36 套现行回归全部 exit 0；`node --check` 通过。截图 srvguide_1440.png。

## Linux 版命令服务（单文件合并版，2026-12-30）

🔥 **2026-12-30 起 Win32 与 Linux 两版源码合并为单文件 `slpm_server.c`**（2698 行）：共享主干以 char*/UTF-8 为基座，平台差异收敛在头部 shim 层与 `#if defined(_WIN32)` 分支（约 30 处），**不需要 CMake**。合并前的分平台旧源文件归档（`legacy/`）已于合并验证完成后删除。HTTP 协议与端点两平台完全一致（`/health /run /start /poll /kill /detect /config /copy /exists /list /read /write /token /lsdir /tree` + GET 静态文件），页面侧零改动。平台差异对照：

| Windows 分支 | POSIX 分支 |
|----------|----------|
| WinSock 阻塞 accept（`sock_t`=SOCKET） | BSD socket，`SO_REUSEADDR`，忽略 `SIGPIPE`（`sock_t`=int） |
| CreateProcess + Job 对象整树击杀（`spawn_common`/`run_command` char* API 内部转宽字符） | `fork`+`execv`，子进程 `setpgid(0,0)` 独立进程组，超时/终止 `kill(-pgid, SIGKILL)` |
| 宽字符 UTF-16↔UTF-8 转换（`utf8_to_wide`/`wide_to_utf8`） | 全程 UTF-8 原生（文件名/内容零转换） |
| `%TEMP%` `slpm_out/err_*.log` 重定向 | `$TMPDIR`（默认 /tmp）`slpm_out_N.log` / `slpm_err_N.log` |
| SCM Windows 服务模式（`--service`）+ `rand_s` 动态 token | systemd 单元（见下）+ `/dev/urandom` 动态 token |
| `GetTempPathW`/`CreateFileW` 共享读 | `/proc/self/exe` 定位 base 目录，同款白名单扩展名 |
| `_wmkdir`/`FindFirstFileW` dirent shim | `opendir/readdir` 直用 |

### 编译（单文件两套命令）

```bash
# Linux / macOS
gcc -O2 -Wall -Wextra -std=c99 slpm_server.c -o slpm-server

# Windows（VS DevShell；advapi32 为 SCM 服务 API 必链）
cl /nologo /utf-8 /O2 /W4 /D_CRT_SECURE_NO_WARNINGS slpm_server.c /Fe:slpm-server.exe /link ws2_32.lib advapi32.lib

# 安装（exe 同目录放 工程管理.html，"/" 默认回它）
sudo mkdir -p /opt/slpm-server
sudo cp slpm-server 工程管理.html /opt/slpm-server/
```

systemd 单元 `/etc/systemd/system/slpm-server.service`（User=ubuntu，Restart=on-failure），
`systemctl enable --now slpm-server` 后监听 `127.0.0.1:7788`。

### 已验证（服务器 110.40.210.34，Ubuntu 26.04 / gcc 15.2，零警告）

- `/health`：自动探测到 `/opt/slang/slang`（候选：`<base>/../slang` → `/opt/slang`）
- `/run`：`["slang","MyApp"]` + cwd=webproj → 编译+VM 运行一体化，exit 0，stdout 完整回传（约 400ms）
- `/start /poll /kill`：异步 pid、增量输出、进程组终止均正常
- GET `/`：正确伺服 `工程管理.html`（293KB）
- 踩坑记录：清理旧实例不要用 `pkill -f slpm-server`（会误杀含该串的当前脚本自身），用 `fuser -k 7788/tcp`
- 踩坑记录：sudo cp 覆盖运行中的二进制会因 ETXTBSY 静默失败（`2>/dev/null` 还会吞错）——必须 stop → cp → start

### 单文件合并版验证（2026-12-30）

- Windows：MSVC `/W4` 零警告（slpm-server.exe 281,600 B）；本地 7799 测试实例冒烟全过——`/health`（自动探测 dev 版 slang/spm）、`/token` 32 位、`/lsdir` HOME、模拟远程（X-Real-IP）无 token 401 拒绝、带 token 访问 `C:/`、`/tree` 30000 条截断提示。
- Linux：`gcc -O2 -Wall -Wextra -std=c99` 零警告；合并版已替换 `/opt/slpm-server/slpm-server` 并 systemctl 重启（`stop → cp → start`）；外网 `https://simple-lang.top/slpm` 经 nginx 反代 `/health`、`/lsdir`、`/tree`（2595 文件）token 授权链路全过，slangPath 仍探测到 `/opt/slang/slang`。
- 合并工程文件（ authored 平台块 + 组装脚本）：`%TEMP%\slpm_merge\`（01_header / 02_paths / 03_spawn / 04_async / 05_tail + merge.js，行号切片基于合并前 Linux 版 `slpm_server_linux_archived.c`，该归档已删除）。

## 远程服务器连接（网页版 🌐 远程，2026-12-30）

网页版新增「🌐 远程」：输入目标地址 + 授权 token 连接远程 slpm-server，连接后所有操作（工程树 / 配置编辑 / 代码编辑保存 / 编译 / 运行 / 调试 / 发布 / 新建工程 / 模板写盘）与本地完全一致，仅数据源从本机磁盘换成远程端点（`/read` `/write` `/tree` `/lsdir`）。

### token 规则（server 端，Windows / Linux 版一致）

- 配置文件 `slpm-server.jsonc`（exe 同目录，四键：`listen` / `port` / `token` / `root`）里配置了固定 token → 一直可用；
- 未配置 → 首次启动动态生成 32 位 hex 随机 token，持久化到同目录 `slpm-token.txt`（重启沿用；删除该文件即重新生成）；
- token 可在服务器本机查询：`curl http://127.0.0.1:7788/token`（仅 loopback）；
- 授权边界：非回环来源的 POST 必须带 `X-Slpm-Token`（或 `Authorization: Bearer`）；`/health` 与 GET 静态页豁免；401 响应带 CORS 头（浏览器能读到错误体）；
- 生效来源判定：TCP 回环才信任 `X-Real-IP`（nginx 反代透传真实客户端 IP），直接连接的非回环客户端伪造该头无效。

### 网页侧流程

1. 点顶栏「🌐 远程」→ 填地址（支持 `IP[:端口]` 与带路径的完整地址如 `https://simple-lang.top/slpm`）+ token → 连接；
2. 连接时先 GET `/health` 探测，再用需授权的 `/lsdir` 做 token 实际校验（`/health` 免授权，不验 token）；
3. 远程服务器配置了 `root` → 直接用 `/tree` 整树扫描显示该目录（深度 12 / 30000 条上限，截断有提示）；未配置 → 弹「定位远程工作根目录」逐级导航（`/lsdir`），选定后写回服务器配置持久化再扫描；
4. 连接缓存 `localStorage["slang-pm-remote"]={base,token}`，刷新页面自动恢复远程连接；远程根目录缓存键 `slang-pm-remote-rootpath`；
5. 「🌐 已连远程」状态下可断开（回本地模式）、换服务器、重新定位根目录；本地 FSA「打开工程文件夹」在远程模式下被守卫阻止，防两套数据源混用。

### 服务器开放远程访问

- 配置文件改 `"listen": "0.0.0.0"` 并重启服务（Windows 版编译命令需追加 `advapi32.lib`）；
- 云服务器推荐 nginx 反代而非直放端口（例：`location /slpm/ { proxy_pass http://127.0.0.1:7788/; proxy_set_header X-Real-IP $remote_addr; ... }`，server 端仅回环连接才信任该头）；
- token 务必只发给可信使用者：远程 token 即可执行任意 slang/spm 命令与读写工作目录内文件。

### 已验证（2026-12-30）

- Linux 版（simple-lang.top/slpm，nginx 反代）：外网错 token → 401；正确 token → 连接直显 7 工程 / 2595 文件；`slang MyApp` 编译+运行 exit 0（Hello from MyApp!）；刷新自动恢复连接；远程 jsonc 读取（含 BOM）解析正常。
- 修复记录：`/read` 曾双重转义（Linux 版 `sb_json_str` 套在整体转义缓冲外），页面 `parseJsonc` 增加 UTF-8 BOM 剥离。
- 修复记录（2026-12-30 补）：`openCode` 读取链补 `e.remote` 分支——远程树中点击 `.sl` / `.sp` 文件此前报「无法读取该文件」（远程条目无本地 text 缓存且主读取链漏判 remote）；现统一走 POST `/read` 拉取并缓存（`e.text`），保存仍走 `/write`；「不在扫描树」的 CLI 兜底块同步补远程分支（路径统一正斜杠，原实现按 Windows 反斜杠拼接远程路径必错）。`.jsonc` 点击仍走配置页（`readFileEntry` 原本已支持 remote）。已验证：连 slpm219 后树点 `Object.sl` / `Core.sp` → 编辑器显示远程内容并各开标签，`Core.jsonc` → 配置页正常。
