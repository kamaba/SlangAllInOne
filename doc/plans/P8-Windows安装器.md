# P8 · Windows 安装器（Inno Setup 方案）

> 目标：把 `package\win32-release` 发布包打成 **单个 Windows 安装器 exe**，
> 安装后得到完整可运行的 SLang（宿主 + C VM + MLIR 工具链 + 标准库 module
> + 全部 plugin + 文档），并把**安装目录写入系统环境变量**。
>
> 本文为**执行前方案**（2026-12-07 用户指令：先写 .md 审核，批准后再实施）。
> 批准后本文档同步登记进 [00-总览与索引.md](00-总览与索引.md)。

---

## 一、现状审计：`package\win32-release` 内容确认（2026-12-07 实测）

**总量：485 文件 / 411.4 MB**。目录即布局标准 §7.1
（权威 = [package-layout.md](../../package/win32-release/md/project/package-layout.md)），
全部资源 exe 相对定位（`<exe>\lib\`、`<exe>\plugin\`、`<exe>\bin\`），
**安装到任意目录均可直接运行，无需额外配置**。

| 顶层项 | 大小 | 内容 |
|--------|------|------|
| `slang.exe` | 13.2 MB | 统合宿主（Front 编译 + C VM 执行，Native AOT 单文件） |
| `spm.exe` | 7.2 MB | 包/插件管理器（Native AOT 单文件） |
| `bin\` | 290.6 MB | `csimple_lang.exe` / `csimple_lang_dll.dll`（C VM）、`llc.exe`(111.7MB) / `mlir-opt.exe`(150.7MB) / `mlir-translate.exe`(29.5MB) / `mlir_float16_utils.dll`（MLIR/LLVM AOT 工具链） |
| `lib\` | 6.7 MB | **module 全量**：`Core/Math/Std` 的 `.slb` + `.module.slb` 双名（新旧名别名并存）+ `windows\{math_lib.dll, sqlite3.dll}` |
| `plugin\` | 90.8 MB | **plugin 全量**：见下表 |
| `md\` | 2.9 MB | ~93 篇用户文档（INDEX.md / 语法 / 插件 / 发布指南…） |
| `modules\` | — | **不存在**（正确：spm 用户包按需创建，`spm install -g` 时生成） |
| `vsix\` | — | **不存在**（正确：仅 release-slang.ps1 发版时暂存，不属于本包） |

### plugin 明细（5 个）

| 插件 | 大小 | 文件数 | 备注 |
|------|------|--------|------|
| `csharp_mono` | 36.5 MB | 25 | plugin.jsonc + slb 双落位（根 + `slang\`）+ mono 运行时 |
| `python_cpython` | 35.9 MB | 41 | ⚠️ 无 plugin.jsonc —— **属设计而非缺陷**：2026-11-29 起 python_cpython 内置进 Front 默认能力（`BuiltinPythonCpythonHandler`），仅需 `windows\` 运行体 + `slang\PythonCpython.module.slb` refModule 随包 |
| `php_embed` | 17.3 MB | 9 | plugin.jsonc + slb 双落位 + php8ts.dll 环境（2026-11-29 绑定） |
| `java_hotspot` | 1.0 MB | 40 | plugin.jsonc + slb 双落位 |
| `echo` | 0.1 MB | 2 | 最小示例插件 |

### 审计发现的冗余项（待决策 D3）

四个插件根目录各带一个 `package.zip`（csharp_mono 8.8MB / python_cpython 12.5MB /
php_embed 5.3MB / java_hotspot 0.3MB，**合计 ~27MB**）——这是 `plugin\<id>\package\`
构建时同步产出的 **spm 分发件**（供 registry 服务器上传用），运行期无任何代码引用
（全仓 grep 零命中）。装进安装器属纯死重。

### 结论

win32-release 已经是"一整个可运行的 slang 资源"的完整集合：**module（lib\*.slb）
与 plugin（plugin\*）均已在内**。安装器要做的就是：① 忠实搬运该目录；
② 安装时把安装目录注册进系统环境变量。无需改动打包链（csproj / build-packages.ps1）。

---

## 二、方案选型

| 候选 | 结论 |
|------|------|
| **Inno Setup（选定）** | 免费成熟、脚本即一个 .iss 文件、内置 `ChangesEnvironment` 广播 WM_SETTINGCHANGE、PATH 增删是官方 Examples 的标准场景、LZMA2 压缩好、卸载程序自动生成。对本需求（目录搬运 + 环境变量 + 卸载）零摩擦 |
| NSIS | 能做但 PATH 管理全靠手写宏，维护成本高 |
| WiX / MSI | 重量级，学习曲线陡，本需求不需要 MSI 的企业部署能力 |
| MSIX | 商店导向 + 沙箱限制，写系统 PATH 反而不直接 |

构建机唯一前置依赖：安装 Inno Setup 6（`winget install JRSoftware.InnoSetup`，
本机 2026-12-07 实测**尚未安装**）。ISCC.exe 编译期自动探测，缺失时报错并给出该提示。

---

## 三、交付物（批准后实施）

```
SlangAllInOne\
├── installer\win32\
│   └── slang-setup.iss              Inno Setup 脚本（唯一安装器源）
└── scripts\
    └── build-installer.ps1           构建入口（探测 ISCC → 预检 → 编译 → 出报告）
```

产物：`package\dist\slang_setup_<v>_win-x64.exe`（单文件自解压安装器；
与 release-slang.ps1 的 zip/tar.gz 归档同目录，`/package` 整体已 gitignore）。
首次实测（v0.0.76，2026-12-07）：载荷 874MB（剔除 9 个插件 spm zip + vsix 后）
→ LZMA2/max 固实压缩 175.7s → **217 MB**。

### 3.1 `slang-setup.iss` 要点

```ini
[Setup]
AppId={{安装时生成的固定 GUID，一旦发布永不变更（升级识别锚点）}}
AppName=SLang
AppVersion={#MyVersion}                     ; 由 build-installer.ps1 注入
DefaultDirName={autopf}\SLang                ; C:\Program Files\SLang
PrivilegesRequired=admin                    ; PerMachine（决策 D1）
ArchitecturesInstallIn64BitMode=x64compatible
Compression=lzma2/max
SolidCompression=yes
ChangesEnvironment=yes                      ; 安装/卸载后自动广播环境变量变更
WizardStyle=modern

[Files]
; 递归搬运 win32-release 全目录（含 plugin\ 与 lib\ 的 module）
Source: "{#PayloadRoot}\*"; DestDir: "{app}"; \
    RecurseSubdirs: yes; Excludes: "vsix\*, plugin\*\package.zip"   ; D3 待决策

[InstallDelete]
; 升级即净替换：先删三大系统目录再装新（杜绝旧 dll/slb 残留 —— 批次一致性铁律：
; C VM 与 lib\*.slb 版本错位会触发访问违规）；modules\ 与 spm.json 为用户数据，不在删除列表
Type: filesandordirs; Name: "{app}\bin"
Type: filesandordirs; Name: "{app}\lib"
Type: filesandordirs; Name: "{app}\plugin"

[Icons]
; 开始菜单 SLang\：终端（cmd /K 落在 {app}）+ 文档（md\INDEX.md）；卸载项 Inno 自动生成
```

### 3.2 环境变量注册（核心需求）

| 项 | 设计 |
|----|------|
| **PATH 写入** | 安装（`CurStepChanged(ssPostInstall)`）读 `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment` 的 `Path`（REG_EXPAND_SZ），按 `;` 拆分逐项比对（忽略大小写与结尾反斜杠），**不含 `{app}` 才追加**，原样写回 |
| 广播 | `ChangesEnvironment=yes` → Inno 自动 `SendMessageTimeout(HWND_BROADCAST, WM_SETTINGCHANGE, "Environment")`，新开的 cmd/终端即刻生效（已开窗口需重开，完成页注明） |
| **卸载清理** | `CurUninstallStepChanged(usPostUninstall)` 把 `Path` 按项拆分后**精确剔除本安装目录**（绝不动用户其他条目），同样广播 |
| 幂等 | 升级/重复安装不产生重复 PATH 项（比对后追加） |
| SLANG_HOME | **可选增强（决策 D2）**：同写一条 `SLANG_HOME={app}`（REG_SZ）。当前代码零引用（全仓无 SLANG_HOME 读取），但spm/文档/未来工具可用它免探测定位语言根；卸载时一并删除 |
| PerUser 变体 | 若 D1 选 PerUser：安装位 `%LOCALAPPDATA%\Programs\SLang`，PATH/SLANG_HOME 写 `HKCU\Environment`，免 UAC —— 实现时按 D1 结果分支 |

### 3.3 `build-installer.ps1` 要点

```
参数：-Version <x.y.z>（必填，与 release 版本号对齐）
      -PayloadDir（默认 ..\package\win32-release）
      -IncludePluginZip（开关，默认关 —— D3 选"排除"时的恢复门）
预检：
  1) ISCC.exe 探测（常见安装位 + 注册表 App Paths）→ 缺失即 fatal + winget 提示
  2) 载荷 must-list 核对：slang.exe / spm.exe / bin\csimple_lang_dll.dll /
     bin\llc.exe / bin\mlir-opt.exe / lib\{Core,Std,Math}.slb /
     lib\windows\sqlite3.dll / plugin\csharp_mono\plugin.jsonc …（缺件即 fatal，
     对齐 build-packages.ps1 布局校验哲学：宁可不编不可编残包）
编译：ISCC /DMyVersion= /DPayloadRoot= slang-setup.iss
报告：产物路径 + MB + SHA256（对齐 release-slang.ps1 输出风格）
```

---

## 四、决策点（2026-12-07 审核拍板：D1a / D2a / D3a / D4a 全按建议执行）

| # | 问题 | 选项 | 建议 |
|---|------|------|------|
| D1 | 安装范围 | a) **PerMachine**：`C:\Program Files\SLang`，写系统 PATH，需管理员（安装器右键"以管理员运行"自动提权）<br>b) PerUser：`%LOCALAPPDATA%\Programs\SLang`，写用户 PATH，免提权 | **a** —— 开发机工具惯例（Git/Python 同款），系统级 PATH 对所有用户生效 |
| D2 | 除 PATH 外是否加 `SLANG_HOME` 环境变量 | a) 加（卸载同步清除）<br>b) 只写 PATH | **a** —— 零成本，给 spm/未来工具留免探测锚点 |
| D3 | 插件目录内的 spm 分发件 `package.zip`（~27MB） | a) 安装器排除（zip 发布包不受影响，仅安装器瘦身）<br>b) 原样打入 | **a** —— 运行期零引用，省 27MB |
| D4 | 发版集成 | a) 本期仅手工 `build-installer.ps1` 产 exe，发版钩子（release-slang.ps1 追加第四资产）下期做<br>b) 本期一并挂进 release-slang.ps1 | **a** —— 先跑通安装器本身，链路化随后 |

---

## 五、验收标准

1. **构建**：`build-installer.ps1 -Version <v>` 一条命令产出单 exe；载荷缺件时预检 fatal。
2. **净机安装**：全新 VM 安装 → `C:\Program Files\SLang\` 与 win32-release 逐目录一致
   （除 D3 排除项）；新开 cmd：`slang --help`、`spm` 可直接执行（PATH 生效）；
   `echo %PATH%` 中安装目录**恰好出现一次**。
3. **E2E 可运行性**（在安装目录之外的任意 CWD 建临时工程）：
   jsonc references 纯名 `Core`/`Std` → 编译运行 exit 0（官方库直查命中安装位 `lib\`）；
   一个插件块（如 `@python_cpython(){}` 或 echo）编译运行成功（`plugin\` 生效）。
4. **升级**：装 v1 → 直接装 v2 → v1 独有文件（人为放置的旧 dll）被 `InstallDelete`
   清除；PATH 不重复；`modules\` 与 `spm.json` 用户数据保留。
5. **卸载**：卸载后程序目录内安装清单文件全清、PATH/SLANG_HOME 条目精确移除
   （用户其他 PATH 条目原样保留）、用户数据目录留残并在卸载完成页提示位置。

## 六、风险与备注

- **无代码签名**：SmartScreen 会提示"未知发布者"，官网下载页注明"更多信息→仍要运行"；
  签名证书属后续独立事项（费用/主体资质），不在本期。
- 安装器体积敏感于 bin\ 工具链（290MB→LZMA2 后预计 60~90MB），构建耗时数分钟属正常。
- 默认安装路径含空格（Program Files）：验收第 3 条显式覆盖此场景（此前包路径无空格，
  未实证过空格路径；exe 相对定位链本身不依赖 CWD，风险低但列入验收）。
- Python 插件 `python314._pth` 等相对结构随插件目录整体搬运，不受安装位影响（插件内
  相对路径自洽，2026-11-29 php/python 环境绑定时已按"随插件目录自包含"设计）。

## 七、依赖关系

- 上游：`build-packages.ps1`（或手动 publish）先产出新鲜 `package\win32-release` ——
  安装器不重编任何东西，只消费该目录。
- 版本对齐：`-Version` 与 GitHub Release 版本同源（release-slang.ps1 的 `-Version`）。
- 与既有 zip 发布包**并存不替代**：zip 供 CI/解压党，安装器供终端用户（D4 决定何时并入发版链）。

---

## 八、执行记录（2026-12-07 首版全链路落地）

### 8.1 交付物

| 文件 | 职责 |
|------|------|
| [scripts\refresh-win32-release.ps1](../../scripts/refresh-win32-release.ps1) | 一键：杀锁进程 → 重新 publish（含 module 重编）→ **全量 10 插件**镜像同步 → 校验 →（默认接安装器） |
| [scripts\build-installer.ps1](../../scripts/build-installer.ps1) | 载荷预检 → 净化暂存（剔 package.zip / vsix）→ ISCC 探测 → 编译 → 报告 |
| [installer\win32\slang-setup.iss](../../installer/win32/slang-setup.iss) | Inno Setup 安装器脚本（PATH/SLANG_HOME 注册、净替换升级、精确卸载清理） |

### 8.2 刷新实录（refresh-win32-release.ps1 首跑）

- **10 个插件全量同步**（比 csproj PackPlugins 的 5 个多出 masm_x64 / golang /
  typescript_nodev8 / javascript_quickjs / cplus_clang——这 5 个 dev 树有构建产物
  但从未随包；package\win32-release\plugin 由刷新脚本按 PackPlugins 同构布局补齐：
  剥 package\ 层 + plugin.jsonc + `slang\` refModule 投递 + 剔 pdb/副产物/phpsrc/pysrc）。
- module 重编批次 2026-12-07 10:35（Core 481KB / Std 680KB / Math 587KB），
  `slang.exe run Std.module.slb` 冒烟 exit 0。
- 终态：1130 文件 / 1030.5MB（plugin 762 文件 709.9MB，其中 cplus_clang 442.7MB
  随包 clang 工具链、masm_x64 167.2MB）。
- 安装器剔除项实测：9 个插件 spm 分发 zip + vsix\ ≈ 137MB 死重 → 暂存 874MB。

### 8.3 执行期踩坑（已修，复现即解）

1. **LSP 重启配额抢锁**：单次杀 slang.exe 后 IDE 会立刻拉起新进程，
   publish 末尾 WipeReleasePackage 删目录时 MSB3231（slang.exe Access denied）。
   修 = 刷新脚本改为循环杀到"连续两轮无进程"才放行（烧尽重启配额；
   release-local.ps1 Stop-SlangProcesses 同款）。跑完需重载 IDE 窗口恢复 LSP。
2. **PS1 必须 ASCII-only（仓库铁律的再实证）**：脚本注释里一个中文句号 `。`
   （UTF-8 E3 80 82 无 BOM，PS5.1 按 GBK 误读）吞掉了换行，把 `$must = @(`
   并进注释 → 数组起始符消失 → 后续 `)` 报"Unexpected token"且行号漂移。
   修 = 全脚本纯 ASCII（common.ps1 头注 "ASCII only" 即此因）。
3. **Inno 语法两处**：`RecurseSubdirs` 是 [Files] 的 **Flag** 不是参数
   （`Flags: recursesubdirs ignoreversion`）；REG_EXPAND_SZ 写入函数实名
   `RegWriteExpandStringValue`（不是 RegWriteExpandSZ）。
4. **本机下载链**：GitHub release 资产 CDN 连接被重置；files.jrsoftware.org 只挂
   .issig 签名。可行通道 = `ghproxy.net`（gh-proxy.com / ghfast.top 亦通）前缀镜像
   拉 innosetup-6.7.4.exe（10.1MB），`/VERYSILENT /SUPPRESSMSGBOXES /NORESTART`
   静默装到 `C:\Program Files (x86)\Inno Setup 6\`。

### 8.4 验收状态

- ✅ 构建：`refresh-win32-release.ps1`（含安装器）一条命令全绿；
  产物 `package\dist\slang_setup_0.0.76_win-x64.exe`（217MB，
  sha256 `19D9CAAC9814ED58806F97E6F793EEE0A0C5D9626EB66A236E5D57D0C9FC754B`）。
- ⬜ 待用户实测：净机安装 / PATH+SLANG_HOME 生效 / `@tag` 插件块运行 /
  升级净替换 / 卸载清理（§五 2-5 条目）。建议先双击安装器走一遍向导。
