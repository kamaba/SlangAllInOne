# CLI 指令说明（slang / spm / csimple_lang）

> 本文按当前源码实现校准（2026-12-05）。`slang.exe --help` 仍有滞后：命令列表缺少
> `test` / `lsp-compile`，`--format` 说明错误，`pack-modules` 布局写错等；遇到冲突
> 以本文和源码为准。旧 `cx` 命令体系未实现，已由 `slang` 宿主 + 独立 `spm` 取代。
>
> 三个可执行文件（发行包布局见 `md/project/package-layout.md`）：

| 程序 | 来源 | 职责 |
|------|------|------|
| `slang.exe` | `SlangAllInOne`（内嵌 Front 编译器 + C VM 进程内驱动） | 编译、运行、发布、测试、脚手架、工程配置、LSP、stdlib 打包 |
| `spm.exe` | `Project\Spm`（2026-10-30 自 `slang spm` 独立） | 包/插件管理、registry 检索、admin 平台 sync |
| `csimple_lang.exe` | `csimple_lang`（C VM） | 运行模块包；`bin\csimple_lang_dll.dll` 通常由 slang 进程内调用，exe 形态用于调试/CI |

***

## 1. slang（宿主主入口）

### 1.1 命令一览

| 命令 | 用途 |
|------|------|
| `slang <project>` | 编译 + 运行一体化（默认内存交接，`--export-mode temp/output` 走磁盘） |
| `slang compile <project>` | 只编译，导出到 jsonc 配置的目录 |
| `slang run <module>` | 运行已编译的 `.slb` / `.json`（可省略 `run`） |
| `slang run-disk <module>` | `run` 的兼容别名 |
| `slang info <module>` | 查看模块元数据 |
| `slang publish <project>` | 发布工程，产物按 `debug` / `release` 分目录 |
| `slang test <project>` | 跑 `tests/` 用例，支持 `--filter` |
| `slang project <sub>` | 工程配置 / 扫描（见 §1.5） |
| `slang new project/class <Name>` | 脚手架（见 §1.4） |
| `slang lsp [--stdio]` | 内嵌 LSP 3.17 服务器 |
| `slang lsp-compile <project>` | 单次编译，stdout 输出结构化 JSON |
| `slang ffi-check <contract>` | FFI 契约 + 可选 DLL 导出表校验 |
| `slang pack-modules` | 标准库打包到 `<dest>/lib/` |
| `slang pack-docs` | 用户文档打包到 `<dest>/md/` |
| `slang spm <sub>` | 兼容提示（请用独立 `spm.exe`） |
| `slang version` | 宿主 / Front 版本 + C VM 配置与路径 |
| `slang help` | 帮助（文本可能滞后） |

> 细节：`slang <project>` 若首个参数是已存在的 `.slb` / `.json`，等价转入 `slang run`；
> `publish` 默认 `both` 形态、`Release` 配置，纯模块强制只出 `slb`。

### 1.2 通用选项

| 选项 | 说明 |
|------|------|
| `-p, --project <path>` | 工程路径（目录 / `.sp` / `.jsonc`） |
| `--export-mode <output / temp / memory>` | 交接三态；`compile` 默认 `output`，裸工程编译+运行默认 `memory` |
| `--format <json / binary / binary+json>` | 别名 `json+binary`；未传时取 jsonc `export.format`（Front 默认 json，Release 强制 binary）。磁盘总是 `.slb`，json 系另写 `.json` 调试副本 |
| `-O0..-O3` | Front 优化级别 |
| `-t, --test` | 占位：C VM 解析但不切换 `_test_` 入口，目前仍跑 `_main_` |
| `--no-banner` / `--force-run` / `--debug` / `--strict-plugins` | 横幅 / 平台检查 / trace / 插件禁用升级为错误 |
| `--debug-server=<port>` | 磁盘链启动 SLDP 调试服务器；`info` 与内存链不携带 |
| `--cvm <Debug / Release>` | C VM 构建树；未指定取 `publish.config`（默认 `Release`） |
| `--mode <exe / slb / both>` | `publish` 产物形态（默认 `both`） |
| `--dest <dir>` | `publish` 输出目录 / 打包根目录 |
| `--config <Debug / Release>` | 仅 `pack-modules`；Debug 额外带 `.json` |
| `--no-libs` / `--gui` | `publish` 不带标准库 / 强制 GUI exe |
| `--filter <text>` | 仅 `slang test`：用例名子串（忽略大小写） |
| `-- [args...]` | 之后的参数透传给 `Project._inputArgs` |

> `slang` 不识别 C VM 专有选项（如 `--quiet`、`--force-json`、`--vm-stats`、JIT 族、
> `--log`、`--disable/--enable/--set/--override-file/--no-override` 等）；需要使用时请直接
> 调用 `csimple_lang.exe`，见 §3。

### 1.3 示例

```text
slang new project MyApp                                        # 脚手架（四件套）
slang new project MyLib --kind module --no-guide               # 库模块：跳过 .sp/同名 .sl
slang project info MyLib/MyLib.jsonc --json                    # 工程信息 + 配置节点树
slang project scan . --json --depth 4                          # 结构化目录扫描
slang project set MyLib/MyLib.jsonc --key project/desc --value demo
slang project set MyLib/MyLib.jsonc --key project/desc --remove                       # 删除键
slang project set MyLib/MyLib.jsonc --key compileFiles/files/[1] --value "New.sl" --insert
slang project guide MyLib/MyLib.jsonc --desc "库模块说明"       # 补建/重生成项目说明 .md
slang project scan . --json --exclude out,publish              # 额外排除目录
slang SlangAllInOne\SLangCore\test\BaseTest\ProjectTest        # 编译+运行（内存交接）
slang MyProject --export-mode temp                             # 临时目录导出后运行
slang MyProject -- arg1 arg2                                   # 程序参数透传
slang compile MyProject --format binary                        # 仅编译，SLB
slang compile MyProject --format binary+json                   # SLB + .json 调试副本
slang run publish\MyApp\release\MyApp.slb                      # 只运行编译产物
slang test MyProject                                           # 跑工程 tests/ 用例
slang test MyProject --filter login                            # 只跑名字含 login 的用例
slang info out\export\ProjectTest\ProjectTest.slb              # 模块元数据
slang lsp-compile MyProject/MyProject.sp --cwd MyProject       # LSP 结构化诊断
slang publish MyProject --mode exe --cvm Release               # 发布 exe
slang publish MyProject --mode slb                             # 只发模块包
slang pack-modules --config Release                            # 标准库打包
slang pack-docs                                                # 用户文档打包
```

### 1.4 `slang new project` 选项（CLI 先行，IDE 向导同源）

无选项时落盘内容及字节形态与旧版完全一致（app + 四件套）。选项只由 CLI 解析，IDE 侧只组装参数。

| 选项 | 说明 |
|------|------|
| `--kind app/module` | `module` 缺省不建 `.sp` 与同名 `.sl`，`compileFiles.files[]` 为空数组，`export.format` 写入 `binary`；guide 中 `.sp` 专属段落改为库模块说明。`application` 等同 `app`。 |
| `--no-guide` | 完全不使用 `.md`：不生成、不重生成、不占位；已存在的 `.md` 不触碰。 |
| `--guide-description <text>` / `--desc` | 写入 guide 的 `AI-DESCRIPTION` 区（显式给出时覆盖保留区）。 |
| `--no-sp` / `--with-sp` | 跳过 / 保留 `.sp`（module 缺省跳过，`--with-sp` 可保留）。 |
| `--no-entry-source` / `--with-entry-source` | 跳过 / 保留同名 `.sl`；跳过时 `compileFiles.files[]` 为空数组。 |

冲突预检只覆盖「本次真正要写」的文件；跳过项不动且不参与检查。stdout 用 `Created:` / `Skipped:` /
`Regenerated:` / `Next:` 报告结果；退出码 `0` 成功、`1` 文件冲突、`2` 参数/名称非法。
名称须满足 `^[A-Za-z_][A-Za-z0-9_]*$`。

### 1.5 `slang project` 命令组（工程配置/扫描 CLI 真源）

| 子命令 | 说明 |
|--------|------|
| `project info <path> [--json]` | 工程锚点 / 类型 / 模块名 / 状态 + `compileFiles` 逐项存在性 + 配置节点树。`--json` 输出单行 JSON（含 `nodeCount/fileCount/referenceCount`）。解析失败时 `state=parseError`，附 `errorLine/errorColumn/errorOffset`，退出码 1。 |
| `project scan <dir> [--json] [--depth N] [--exclude <a,b>]` | 递归扫描 `*.jsonc`（内置排除 `.git/node_modules/out/publish/build/bin/obj/.codebuddy` 与 `plugin.jsonc`；`--exclude` 追加逗号分隔的目录名；深度缺省 8，上限 2000 文件 / 200 工程）。 |
| `project get <path> --key <a/b/[i]/c> [--json]` | 读一个键，返回 `{type,value,raw,note}`。 |
| `project raw <path> --key <a/b>` | 读一个节点的原始片段（只读）。 |
| `project set <path> --key <a/b> --value <text> [--add]` | 改一个键：`--value` 为 JSON 字面量或纯文本（纯文本自动加引号）；只替换值区间，**注释、缩进、键顺序、BOM 原样保留**。`--add` 新增缺失键/段：最长已存在祖先为 object → 插入成员（中间缺失段构造嵌套 object），为 array → 只支持末尾追加元素（`[i]` 必须等于当前元素数）。`--add` 遇已存在键报错退出 1，缺失键不带 `--add` 报错退出 1。 |
| `project set <path> --key <a/b> --remove` | 删除已存在的 object 成员或数组元素；只动该成员区间与相邻逗号，注释、缩进、键顺序、BOM 原样保留；键不存在退出 1（不需要 `--value`）。 |
| `project set <path> --key <a/b/[i]> --value <text> --insert` | 向已有数组插入元素：末段必须是 `[i]`，`i` 不大于当前元素数；`i == 元素数` 等价末尾追加，否则插到原 `[i]` 元素之前并补逗号、沿用同数组缩进。越界或父节点不是数组退出 1。`--add` / `--remove` / `--insert` 互斥。 |
| `project guide <path> [--desc/--description <text>]` | 对已存在工程补建/重生成同名 `.md` 项目说明；已有说明的 AI 描述区原样保留；新建 UTF-8 BOM，重生成保持原 BOM 形态。 |
| `project copy <path> --name <New> [--dest <dir>]` | 复制工程为新名副本：`--dest` 缺省同父目录；副本内 jsonc/sp 改名为 `<New>`，同步 `project.name` / `export.moduleName`。目标已存在退出 1、名称非法退出 2。 |
| `project rename <path> --name <New>` | 原位改 `.jsonc`/`.sp` 名 + `project.name` / `export.moduleName` 同步；目标已存在退出 1。 |
| `project delete <path>` | 递归永久删除工程目录（无回收站；盘根/异常路径拒绝）。 |

`<path>` 可以是 `.jsonc`、`.sp` 或工程目录；节点路径用 `/` 拼接、数组索引写 `[i]`，例如
`export/moduleName`、`compileFiles/files/[0]/path`。`--json` 结构化输出可直接被编辑器 / 脚本消费。

### 1.6 产物布局（compile / publish / pack-modules）

**`slang compile`**（磁盘导出）：目录解析序为 `--export-mode temp` → `<cwd>\_temp\<module>\` →
环境变量 `SIMPLELANG_EXPORT_OUTDIR` → jsonc `export.outputDir/<moduleName>` → `<cwd>\out\export`；
产物为 `<Module>.slb`，json 系格式额外写 `<Module>.json` 调试副本。旧名 `<Module>.module.slb/json`
仅读取侧兼容，不再作为主产物名。

**`slang publish`**：根目录 = jsonc `publish.outputDir`（缺省 `publish`，相对工程目录）或 `--dest`，
再拼小写配置子目录 `<debug|release>\`。每次只清空重建当前配置子目录，另一配置保留。子目录内：

- `<Module>.slb` —— 模块包，启动用 `slang run <path>.slb`；
- Windows：`<Module>.exe` —— `csimple_lang.exe` 副本 + SLB 载荷 + u64 长度 + `SLVMAPP1` trailer；
- Linux：`<Module>` —— 无扩展名的可执行文件，与 exe 同目录平铺；
- `lib\<windows|linux|...>\sqlite3.dll` —— 来源链：VM exe 同目录 → 包内 `lib\<平台>\` → 平铺 `lib\`；
- `lib\<Core|Std|Math>.slb`、`lib\windows\math_lib.dll`、主模块及引用模块的原生库；
- `plugin\`、`modules\`、`qt.conf` / Qt 运行目录（若启用 `qtRuntime`）。

`<Module>` 命名优先级：`export.moduleName` > `project.name` > `.sp` 文件名。
`.module.json` 调试副本不进发布包（只留在工程 export 目录供调试/引用）。

**`slang pack-modules`**：输出**平铺**到 `<dest>\lib\`，无按模块子目录、无 `out\export\` 镜像：

- 每种模块必带 `<名>.slb`，并额外写旧名别名 `<名>.module.slb`；
- `Debug` 额外带 `<名>.json`，并写旧名别名 `<名>.module.json`；
- `Math` 另拷 `lib\windows\math_lib.dll`；
- 编译顺序固定 Core → Std → Math，每个模块起干净子进程
  `slang compile <project> -O3 --format binary+json --no-banner`。

### 1.7 已知 `--help` 滞后（以源码为准）

| `--help` 说法 | 源码事实 |
|---------------|----------|
| `--format <binary>` 为“默认” | 合法值 `json/binary/binary+json`（别名 `json+binary`）；未传时取 jsonc `export.format`（Front 缺省 json，Release 强制 binary） |
| 命令列表未列 `test` / `lsp-compile` | 两者均已实现，`test` 支持 `--filter` |
| `pack-modules` 打包到 `<dest>\out\export\` | 实际平铺到 `<dest>\lib\`，含新旧名别名与 `lib\windows\math_lib.dll` |
| `project` 只列 info/scan/get/set/raw | 还实现 guide/copy/rename/delete |
| `run <module>` 只写 `.slb` | `run` 接受 `.slb` / `.json`；`run-disk` 与裸模块文件甚至不查后缀 |
| `--debug-server` 说明只给 run/裸工程 output/temp | `info` 会解析但完全不转发；内存链也不携带 |
| `version` “Show Front/Backend versions” | 首行是宿主版本，后端只打印配置/路径，无数字版本 |
| `--cvm` “default Debug” | 未指定时取 jsonc `publish.config`，缺省 `Release` |

***

## 2. spm（包/插件管理器，独立 CLI）

`spm` 于 2026-10-30 自宿主子命令独立为 `Project\Spm` 工程，部署位 = `slang.exe` 同目录。
安装位约定：

- 包（module 编译产物）→ 工程侧 `<工程>\modules\<名>\`；语言侧 `<lang>\modules\<名>\`（`-g` 全局共享）
- 插件（plugin.jsonc + 原生库 + 多层扩展）→ `<lang>\plugin\<id>\`（全局共享）

### 2.1 顶层命令与别名

| 命令 | 别名 | 说明 |
|------|------|------|
| `spm install <url/package> [--registry <url>] [-g]` | `add` | URL 直拉 zip；按名安装走四级查找（见下） |
| `spm search <keyword>` | `find` | 先精确命中再全量索引过滤 name/description |
| `spm list` | `ls` | 列出工程位与语言侧已装包 |
| `spm outdated` | `check` | 本地 `modules\<名>\spm.json` 版本与服务器对比 |
| `spm remove <package> [-g]` | `uninstall` | 删除包目录 |
| `spm config registry [<url>]` / `spm config server [...]` | — | 查看/设置全局 registry / 服务器列表（存 `<lang>\spm.json`） |
| `spm sync [core/vscode/plugin/package/all ...] [name] [--server <url>]` | `update` | admin 平台 md5 校验同步，见 §2.3 |
| `spm plugin <sub>` | `plugins` | 插件子域，见 §2.2 |
| `spm version` | — | 打印 `spm 0.3.2` 与语言目录 |
| `spm help` | `--help` / `-h` | 帮助 |

`spm install` 按名查找顺序：

1. URL 直下：下载 zip 解压；
2. 目标目录已安装：对比 md5 后跳过；
3. `<lang>\modules\<名>.zip`：md5 校验 + 解压（离线本地 zip，记录进 `spm.json`）；
4. `<lang>\modules\<名>\` 已存在：移入工程 `modules\<名>\`（项目模式）；
5. 服务器 `GET /api/packages/<名>`（回落 `<reg>/<名>.json`）取 meta 链接，或 `<reg>/<名>.zip`。

registry 解析优先级：`--registry` 参数 > 工程 jsonc `"spm"."registry"` > `<lang>\spm.json` 全局。

### 2.2 插件命令

| 子命令 | 别名 | 说明 |
|--------|------|------|
| `spm plugin list` | `ls` | 列出已装插件（读 `plugin\<id>\plugin.jsonc`） |
| `spm plugin search <id>` | `find` | 服务器查插件元数据（`GET /api/plugins/<id>`） |
| `spm plugin info <id>` | — | 查看插件详情 |
| `spm plugin probe <id>` | — | 环境探测：插件支持平台 vs 当前 OS/arch |
| `spm plugin install <id/url> [--registry <url>]` | `add` | 下载插件 zip 解压到 `<lang>\plugin\<id>\` |
| `spm plugin remove <id>` | `uninstall` | 删除插件目录 |

### 2.3 sync（admin 平台同步，md5 校验）

对比 admin 平台 md5 与本地缓存，不一致即重新下载（下载先验 md5 再解压）：

- `core`（本体）→ 合入 `<lang>\`；
- `vscode` → `%USERPROFILE%\.vscode\extensions\`；
- `plugin` → `<lang>\plugin\<id>\`；
- `package` → `<lang>\modules\<名>\`。

缺省 `all`；plugin/package 接受名字过滤（`spm sync plugin echo`）。缓存：`<lang>\spm-cache\`。
服务器按序尝试（不可达/404 → 下一个），全部失败时逐服务器列出失败原因。服务器解析优先级：
`--server` > `spm config server` > 内置默认。

### 2.4 声明式依赖（工程 jsonc `references` type=module）

工程 jsonc 的 `references` 支持声明式模块依赖：
`{ "type": "module", "name": "SLangWebUI", "channel": "official|git|url", "url": "", "version": "0.0.53" }`。

编译（`slang compile` / `slang publish`）装载引用前自动执行模块检查：

1. 工程 `modules\<名>\` 已存在且版本一致（url 渠道未声明 version 时目录存在即可）→ 跳过；
2. 解析目标下载地址后对比全局 `<exe>\modules\<名>\` 清单，url + 版本均一致 → 复制全局模块到工程位（不下载）；
3. 未命中按渠道下载指定版本到工程位（official = registry 按 name+version 检索 / git = 仓库 tag 归档 / url = 直链）；
4. 下载失败降级本地已有版本（Warning，工程位优先）或中止编译（Error，后续阶段跳过、产物不导出）。

语法与语义详见 `md/project/project-config-jsonc-guide.md` §4.9。

***

## 3. csimple_lang（C VM 运行时）

发行包中 C VM 以 `bin\csimple_lang_dll.dll` 形态由 slang 进程内驱动（内存/磁盘两种装载通道）；
`csimple_lang.exe` 独立 CLI 主要用于调试与 CI：

| 命令 | 说明 |
|------|------|
| `csimple_lang run <module.slb/module.json> [选项] [-- args...]` | 运行模块包（磁盘装载按后缀认双通道；裸文件路径 = run 简写） |
| `csimple_lang info <module>` | 显示模块元数据 |
| `csimple_lang plugin list/info <module>` | 模块的插件清单 / 插件详情 |
| `csimple_lang version`（`--version` / `-v`） | 版本信息 |
| `csimple_lang help`（`--help` / `-h`） | 帮助 |

run 可用选项（**仅 C VM 直接调用时支持，`slang` 不接受这些专有选项**）：

| 选项 | 说明 |
|------|------|
| `--no-banner` / `--quiet` | 关闭横幅 / 抑制 info 级日志 |
| `--debug` / `--force-json` | 详细 trace / 强制 JSON 通道（都关闭“优先 SLB”偏好） |
| `--force-run` | 跳过硬性平台检查 |
| `--strict-plugins` | 插件禁用升级为错误 |
| `--debug-server=<port>` | 启动 SLDP 调试会话（NDJSON；强制关 JIT） |
| `-test` / `--test` | 解析到 `opts->test`，但入口选择仍未接入 `_test_`，当前等价于 `_main_`（占位） |
| `--log <path>` | 写 VM 日志到指定路径（缺省 auto） |
| `--disable <keys>` / `--enable <keys>` | 禁用 / 强制通过平台条件（逗号列表，可重复） |
| `--set <k>=<v>` | 覆盖探测到的平台值（如 `--set memory=256`） |
| `--override-file <p>` / `--no-override` | 从 JSON 文件加载平台覆盖 / 忽略 jsonc、env、CLI 覆盖 |
| `--vm-stats` | 退出时打印 opcode 动态执行计数（仅非 Release 构建有计数） |
| `--jit` / `--no-jit` / `--jit-stats` / `--jit-warmup` / `--jit-verify` / `--jit-threshold=N` / `--jit-methods=...` | JIT 开关与调参（Release+JIT 构建默认开启） |
| `-- [args...]` | 之后的参数收进 `Project._inputArgs` |

Debug 构建无命令时缺省进入 run。

***

## 4. Front 内部命令面（开发参考）

Front 编译器（`SimpleLanguageFront`，内嵌于 slang.exe）自带的命令面在开发构建中直接可用：
`compile`（`c`/`build`/`b`）、`export`（`e`，仅导出 IR）、`clean`、`version`、`help`；选项含
`-e ir`、`--export-mode`、`--format`、`--token`、`--lang <zh|en>` 等。发行形态下这些能力经由
`slang compile` / `slang publish` 暴露，`run` / `new` 归宿主。

***

## 5. 版本策略

本体（Front / C VM / 宿主）三个锚点同步演进；VSCode 插件、其他插件、包各自独立版本，
**不再使用“四端统一版本号”的旧表述**。当前本体与 VSCode 的数值恰巧相同，但不保证同步。

`slang version` 输出宿主自身版本、Front 版本字符串，以及 C VM 的构建配置与目录路径；
它**不打印 C VM 数字版本**，因此不能作为三锚点一致性校验工具。

***

## 6. 旧 `cx` 命令体系对照（历史）

| 旧 cx 设想 | 现状 |
|------------|------|
| `cx init <pkgname>` | `slang new project/class`（原生脚手架） |
| `cx install/list`（包管理） | 独立 `spm.exe`（§2） |
| `cx repl` | 未实现 |
| `cx run <file.cx>` | `slang <project>`（编译+运行）/ `slang run <module>`；脚本扩展名为 `.sl` |
| `cx build` | `slang compile` |
| `cx test` | `slang test <project>`（支持 `--filter`） |
| `cx fmt` | 未实现 |
| `cx gui` | 未实现为独立命令（GUI 编辑器为独立产品 SLangCodeEditor） |

***

新增命令或参数变更时，以源码实现为准并同步更新 `SlangAllInOne\Program.cs` 的 `PrintHelp()`；
同时检查本文、官网 `/docs/cli` 中英文正文是否一致。
