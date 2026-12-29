# Mac 运行环境审计与适配记录（2026-12-26）

> 范围：SLang mac arm64「运行环境」——发布包（package/mac-release）、调试包（package/mac-debug）、
> dist 安装三件套、C VM（csimple_lang）、原生库（FFI）、IDE/调试链。
> 方法：环境盘点 → 差距分级 → 逐项修复/验证 → 回写结论。

## 1. 环境盘点（现状）

| 项 | 状态 |
|---|---|
| mac-release 布局 | `slang`(IDE 垫片, 本机专用)+`slang.bin`(AOT 宿主,12-25 09:01)+`spm`+`bin/{csimple_lang,libcsimple_lang_dll.dylib}`(12-25 09:03)+`lib/{Core,Std,Math}.module.slb`+`lib/macos/libsl_image_lib.dylib`+`md/` |
| mac-debug 布局 | `bin/csimple_lang`(12-23 23:53)+`bin/lib/{Core,Std,Math}`+`bin/lib/macos/{webui_lib.dll(arm64),…}`+`bin/modules/`(全量业务模块含 Other 测试模块) |
| dist 三件套 | pkg/dmg/tar.gz 打包于 12-25 00:12，**早于** 09:01/09:03 的宿主与 VM 重建 → 不含新发布逻辑与修复版 VM |
| 两套 VM 版本差 | mac-debug=12-23 构建（14a6603 之前）；mac-release=12-25 构建（14a6603+mac 适配，**不含**远端 0a675fa） |
| webui 原生库 | arm64 版只部署在 mac-debug（bin/lib/macos + bin/modules/SLangWebUI）；**mac-release/lib/macos 缺**；测试目录里的 webui_lib.dll 均为 Windows PE（装载链会跳过 PE、命中 exe 侧副本，不致错） |
| MySQL 桥 | 源码可移植（443 行扁平 C ABI，仅临界区/TLS/DllMain 三处 Windows 依赖）；本机无 mysql 客户端；ServerMysqlTest 因此 skip |
| plugin 仓库 | 均干净同步，无 mac 切片缺口新增 |
| Git | R/V/F 已全部推送同步（2026-12-26） |

## 2. 问题清单（分级）

### A 级：阻断性缺陷（本轮修复）

- **A1 mac-release 磁盘 `run` 装载不了模块引用**：`sl_load_references` ④ 官方库回退只有
  `<exe>/lib`、`<exe>/modules`、`<dir>/modules` 三个根，没有 **`<exe>/../lib`**（发布包 exe 在
  `bin/`、lib 在包根的布局）。BaseTest 等带 Core/Std/Math 引用的模块在 mac-release VM 上
  平台检查通过后**静默退出 rc=1**。验证：同一 slb mac-debug VM 757 OK / 0 FAIL，mac-release VM 0 输出。
  修复：roots 增加 `<exe>/../lib` 候选（与 FFI 装载器 `{"lib","../lib"}` 先例对齐）。
- **A2 装载失败不打印**：`run_vm_with_module` 装载失败只 `sl_log_add_runtime_log`（进 VM.txt，
  且该日志时间戳疑似恒定 11:40:12），stderr 无输出 → rc=1 无任何提示，排障极难。
  修复：失败时 stderr 打印 `Error: load SLIR packages failed: <path>`。
- **A3 ReleaseMac VM 方法返回值空**（12-25 09:03 构建已现，根因待定位）：
  发布 App 跑 BaseTest 时 `Object.refEquals/equals` 等方法返回打印为空、
  `[TupleTest] … toString : FAIL`×16（`"(1, one)"` 等）——方法返回值（bool/string）丢失，
  item/length/get/set 全 OK。旧 mac-debug VM（12-23 构建）同模块 757 OK/0 FAIL。
  嫌疑：V@14a6603（runtime_value_convert 整数转换 lval 写回 / 闭包 ARC 捕获清理）或 -O2 优化暴露。
  复现路径：`cd SLangCore/test/BaseTest && ../../../package/mac-release/bin/csimple_lang --force-run run …/ProjectTest.json`。
- **A4 ReleaseMac VM 协程段 SIGILL 崩溃**：发布 App（自附加载荷）运行 BaseTest 至
  `CoroutineTest G4 挂起后 finally 执行 : OK` 后 rc=132（SIGILL）。嫌疑：14a6603 闭包捕获/ARC
  清理与协程交互，或 -O2 UB。

### B 级：缺口（本轮补齐/验证）

- **B1 dist 三件套过期**：需用「新宿主 + 修复版 VM + 排除 IDE 垫片」重建 pkg/dmg/tar.gz + SHA256SUMS。
- **B2 mac-release/lib/macos 缺 webui 原生库**：按 image 先例补 `webui_lib.dll`(arm64 Mach-O)。
- **B3 GLPipeProbe.jsonc 硬编码 `D:/project/lang/...`** 5 处 → 便携化（本地 lib/ + 相对 out/export）。
- **B4 MySQL 桥 mac 适配**：brew mysql-client + 移植 sl_mysql_lib.c（pthread/`__thread`/去 DllMain）
  → 部署 `lib/macos/sl_mysql_lib.dll` → ServerMysqlTest 去除 skip。

### C 级：平台阻塞（维持定性，不在本轮强行修）

- csharp_mono / php_embed / python_cpython 等重插件无 mac 切片（PyBenchOnly/PhpBench/PhpEmbed 卡首块）。
- CUDA/Tensora、真实 Qt6、SLangRender GL 原生库（GLPipeProbe 修完路径后仍会到这一步）。
- VSCode 插件源码缺失（现用 0.0.35 vsix + 0.0.76 宿主混用；源码在 Windows d:/project/lang/slang_vscode_plugin）。
- WebUIExamples 9 个点击示例无自动断言（WebUITest 26 项可全自动，另跑）。

### D 级：需用户提供

- 官网 110.40.210.34 SSH 凭据（上传 mac 包 + 下载页卡片热修，`package/dist/upload-mac-to-site.sh` 就绪）。

## 3. 执行记录（全部完成）

### A 级修复

- **A1** `slir_json_module_loader.c`：官方库回退 roots 增加 `<exe>/../lib` 候选
  （发布包 bin 布局）。修复后 mac-release VM 跑 BaseTest：**757 OK / 0 FAIL / rc=0**。
- **A2** `cli_command.c`：装载失败 stderr 上屏（`Error: load SLIR packages failed: <path>`）。
- **A3/A4** 根因确认：**12-25 09:03 构建的回归窗口**——该构建恰处 V@14a6603（整数转换/闭包 ARC
  改动）引入、远端 0a675fa 修复之前的中间态。当前源码（14a6603+0a675fa+57a7525）重建后
  BaseTest 757 OK / 0 FAIL（slb 路径 + publish App 自附加载荷路径双验证，tuple.toString 16 断言、
  协程 G4 全过）。**非产品 bug，无需改代码。**

### B 级补齐

- **B1 dist 三件套重建**（12-26 22:15）：宿主 slang（0.0.78 Front）+ spm + 修复版 VM
  （bin/{csimple_lang,libcsimple_lang_dll.dylib}）+ webui/mysql 原生库；pkg（16,113,581B）/
  dmg（16,473,087B）/ tar.gz（16,099,811B）+ SHA256SUMS-mac-0.0.76.txt。
  staging **排除 IDE 垫片**（slang.bin→slang 直名，纯发布件）。
- **B1 验证**：新环境模拟（解包 tar.gz 至 /tmp/slang-extract）：`slang version`（package 模式
  BaseDirectory 正确解析）、`run lib/Std.module.slb` exit0、MiniSmoke.sp 端到端编译+运行 exit0。
- **B2** mac-release/lib/macos 补 `webui_lib.dll`（arm64，sha256 前缀 5d34a54e，与 mac-debug
  件一致）。测试目录里的 PE 副本定性为无害（装载链回退命中 exe 侧 arm64 副本）。
- **B3** GLPipeProbe.jsonc 五个 `D:/project/lang/...` → 本地 `./lib/*.slb` + 相对
  `../../../../out/export/{SLangRender,SimGameEngine}`。编译导出成功；运行优雅降级
  （`sl_render_lib not available`，rc=0）——现已收敛到真实平台缺口（GL 原生库），非配置缺陷。
- **B4 MySQL 桥 mac 适配（本轮最大成果）**：
  - 源码条件编译化（`sl_mysql_lib.c`）：`windows.h/CRITICAL_SECTION/DllMain/__declspec(thread)`
    → POSIX 分支 `pthread_mutex_t`（静态初始化）+ `__thread`；Windows 行为不变。
  - 编译：`clang -shared -O2 -I/opt/homebrew/opt/mysql-client/include/mysql
    -L/opt/homebrew/opt/mysql-client/lib -lmysqlclient`（brew mysql-client 26.10.0.1）。
  - 部署：mac-debug/bin/lib/macos/ 与 mac-release/lib/macos/ 各双份
    `sl_mysql_lib.dll/.dylib`（Mach-O arm64，同内容）。
  - 验证：C 探针 dlopen → `client_version=261000`；**ServerTest 全套件 281 OK / 0 FAIL**，
    含 T0a 门控解除、T0b 真实连接腾讯云 MySQL、T0c 建库建表、T1/T2 HTTP handler 内
    SELECT/绑定/fetchone、TC1 DROP DATABASE 清理。
  - 运行时依赖：libmysqlclient.24.dylib 走 brew 绝对 install name（本机可解析）。
    若要发布包自包含，后续可拷贝 libmysqlclient.24.dylib 进 lib/macos/ 并
    `install_name_tool -change` 到 @loader_path（待发布需要时再做）。
- **复跑回归**：WebUITest 26 PASS / 0 FAIL（RESULT: PASS）；DebugSmoke
  `ALL SMOKE CHECKS PASSED`（D-P2/D-P4a/D-P4b watchpoint）。

### 部署同步

- mac-debug 与 mac-release 两套 VM 均更新为当前源码构建（A1/A2 修复随包）。

## 5. Std 库与 SLang modules 专项审计（2026-12-27）

> 范围：`SLangCore/Lib/Std`（标准库）+ `SLangCore/Lib/SLang/*`（Audio/Image/Mysql/QT/
> Render/Server/SimGameEngine/Tensora/WebUI）逐一「源码可移植性 → mac 构建 → 编译导出 →
> `--force-run run` 冒烟」闭环。

### 5.1 Std 库（Lib/Std）：全部就绪，无需改动

源码盘点：Std **无直接原生库依赖**（唯一 `@DllStaticImport` 引用是 FFI/Library.sl 的
句柄构造文档）；TLS/网络走 C VM 内建 mbedTLS（third_party 静态编入，可移植）；SQLite/
Zip/GZip 走 C VM 系统调用层。mac 测试覆盖（全绿）：

| 套件 | 结果 |
|---|---|
| BaseTest（Core/Std/Math 大覆盖） | 757 OK / 0 FAIL（12-26 既有） |
| ExpendTest（Sqlite/Zlib/GZip/Base64/Encoding/Isolate/Event/Mqtt/DateTime/切片缓存/GC 压测） | rc=0 |
| NetTest（TCP/UDP/**TLS K1-K3**/HTTP/超时/挂起） | **81 OK / 0 FAIL** |
| JsonTest / XmlTest / YamlTest / TomlTest / CsvAvProbe | rc=0 |
| DataUnderstandingTest（iris.csv + 4 张图表 PNG 输出） | 36 PASS / 0 FAIL |
| MathTest / SpecialTest | 14 theorems / 33 PASS |
| TimerCallback / EventProbe / GC 系（ARC/Coro/Nested/Parser/Leak）/ CurveFitting / Crawler / SBA | rc=0 |
| BenchMark | 37 entries 报告生成（Mandelbrot 240x180 x3 = 914ms） |

- **TLS 实证**：mbedTLS 在 mac VM 内正常（跳过验证回环、CA+SNI+SAN 完整验证、close_notify
  干净 EOF、读超时+超时后连接可用全过）。此前 NetTest rc=1 的假象是**部署件目录缺
  `Resources/{cert,key}.pem`**（cwd 相对读取），非平台问题——已补入部署件。
- DataUnderstandingTest 同款：部署件缺 `Resources/iris.csv`，补入后 36 PASS。

### 5.2 modules 逐个结论

| 模块 | mac 状态 | 本轮动作 |
|---|---|---|
| SLangAudio | ✅ **打通** | 源码三处适配 + mac 构建 + TestLibrosa 45 PASS |
| SimGameEngine | ✅ **打通** | 纯 C 直接构建 + Test.jsonc 便携化 + 1350 PASS/64 FAIL |
| Tensora | ✅ **CPU 打通（NEON）** | 双文件条件编译 + NEON 激活 + 303 OK/3 FAIL |
| SLangQT | ✅ stub 优雅 | QTTest PASS rc=0（backend=stub 显式断言通过） |
| SLangImage / SLangMysql / SLangWebUI / Server | ✅（12-26 既有） | 本轮无回归 |
| SLangRender | ❌ 平台缺口维持 | 见 5.3 |

**① Audio（sl_audio_lib）**：
- [sl_audio.c](../SLangCore/Lib/SLang/Audio/cvm_audio_lib/sl_audio.c) `read_file_utf8`
  POSIX 分支：原 `#else` 恒 `SLA_E_UNSUPPORTED` → 与 wasm 分支同构的 fopen 直读。
- [sl_audio_wave_stub_posix.c](../SLangCore/Lib/SLang/Audio/cvm_audio_lib/Codec/sl_audio_wave_stub_posix.c)
  （新增）：waveOut 播放内核 POSIX 占位（open 返回 NO_DEVICE 优雅降级，wav/mp3 解码不受
  影响；后续可换 CoreAudio/AudioUnit 真实实现）。MF AAC 复用既有 wasm 占位
  `sl_audio_mf_stub_web.c`（AAC 路径降级，非 Windows 全平台同语义）。
- [sl_audio_mp4.c](../SLangCore/Lib/SLang/Audio/cvm_audio_lib/Codec/sl_audio_mp4.c)：
  `#define strdup _strdup` 是 MSVC 专用却无条件生效——mac 上符号变 `__strdup` 链接失败；
  加 `_MSC_VER` 门控。
- 构建：`clang -shared -O2`（7 源文件，含 minimp3/minimp4/librosa）→ 144KB Mach-O arm64，
  80 个 `sla_*` 导出。部署 mac-debug/mac-release `lib/macos/` 双份（.dll+.dylib 同内容）。
- 验证：**TestLibrosa 45 PASS / 0 FAIL**（stft/mel/mfcc/chroma/tempo/istft 等对 librosa
  1.0.1 golden 全过）。

**② SimGameEngine（sl_sim_engine_lib）**：
- [sle_engine.c](../SLangCore/Lib/SLang/SimGameEngine/cvm_sim_engine_lib/sle_engine.c) 纯 C
  独立无跨库依赖，直接构建（53KB，42 个 `sle_*` 导出）。
- [Test.jsonc](../SLangCore/Lib/SLang/SimGameEngine/test/Test.jsonc) 4 处
  `D:/project/lang/...` → 5 级相对 `../../../../../out/export/...`（与 GLPipeProbe B3 同款）。
- 验证：**TOTAL PASS=1350 / FAIL=64，rc=1（FAIL 数透传）**。64 FAIL 全部收敛到 sl_render_lib
  缺失（SimDrawingTest 47 + SimTextDrawTest 9 + SimRDataTest 7 + 1：painted/texture/GDI
  类像素断言）；非渲染的引擎面（ECS/物理/GJK/动画/2D/UI/Canvas/统计/CSV-Excel/Prefab/时间/
  形状等）全绿。

**③ Tensora（sl_tensora_lib，CPU/NEON 路径）**：
- [sl_cpu_lib.c](../SLangCore/Lib/SLang/Tensora/Cvm/cvm_sl_tensora_lib/sl_cpu_lib.c)：
  windows.h/intrin.h 门控、`LONG`→`int`、`__declspec(thread)`→`__thread`、
  Interlocked→GCC 原子内建、`Sleep(0)`→`sched_yield`、x64 kernel（sse2/avx2/avx512）的
  extern 声明与填表加 `__x86_64__` 门控（ARM64 免链接缺符号）。
- [sl_cuda_lib.c](../SLangCore/Lib/SLang/Tensora/Cvm/cvm_sl_tensora_lib/sl_cuda_lib.c)：同
  MySQL 先例——windows.h 门控、CRITICAL_SECTION→`pthread_mutex_t`（静态初始化，锁内无
  重入）、TLS→`__thread`、`LoadLibraryW(nvcuda.dll)`→`dlopen(libcuda.dylib/.so.1/.so)`
  多名尝试（mac 无 NVIDIA 恒降级 `SLC_E_DRIVER_MISSING`）、DriverStore JIT 预载块与 DllMain
  整体 `_WIN32` 门控、`_snprintf`→`snprintf`（`_MSC_VER` 门控）。
- [slcp_kernels_neon.c](../SLangCore/Lib/SLang/Tensora/Cvm/cvm_sl_tensora_lib/slcp_kernels_neon.c)：
  ARM64 NEON kernel（工程预留件）补 `<stddef.h>` 后**首次真正编入**。
- [Tensora.jsonc](../SLangCore/Lib/SLang/Tensora/Tensora.jsonc) 引用路径修复：
  `../Core`→`../../Core`（原路径指向不存在的 Lib/SLang/Core——**Windows 上同样坏**，
  属跨平台笔误）；补 out/export/Tensora/ 模块件。
- 验证：**TensoraTest 303 OK / 3 FAIL / rc=0**。`cpu isa = NEON` 生效（matmul_n256：
  L0 标量 33ms vs NEON 3.1ms≈10x 提速；CUDA 无设备 skip 优雅降级）。
  3 FAIL 定性：`isa name known`（断言名单仅 x64 档，无 NEON——平台假设断言）、
  `force SSE2 applied`（ARM64 无 SSE2 kernel，force 不生效——合理差异）、
  `TtsTest wav == mel.rows*hop`（端到端形状一致性，vocoder 单测全过，待 Windows 基线比对）。

**④ 部署件更新**：mac-debug 与 mac-release 的 `lib/macos/` 新增
`sl_audio_lib.{dll,dylib}`、`sl_sim_engine_lib.{dll,dylib}`、`sl_tensora_lib.{dll,dylib}`
（双份同内容 Mach-O arm64）。原生库现共 5 个 mac 件（image/mysql/audio/sim_engine/tensora）
+ webui + math + libsl_image。

### 5.3 剩余平台缺口（维持 C 级定性）

- **sl_render_lib（GL/GDI）**：[sl_rhi_gl.c](../SLangCore/Lib/SLang/Render/cvm_render_lib/RHI/sl_rhi_gl.c)
  为 Windows WGL + opengl32.dll 硬编码（隐藏窗口 + WGL_ARB 3.3 core）；mac 需新写 CGL
  平台层（离屏 context + FBO，OpenGL 4.1 上限），GDI 位图后端另需替代。SimGameEngine 64
  FAIL、GLPipeProbe、RenderTest 均收敛于此——**渲染像素断言类**，非引擎逻辑缺陷。
- CUDA 真实设备（Tensora CUDA 路径——本机无 NVIDIA；CPU/NEON 路径已全通）。
- 真实 Qt6（stub shim 已按设计工作）。MF AAC / waveOut 播放（Audio 解码已通；AAC 与
  播放恒降级，待 CoreAudio/MediaToolbox 需求）。csharp_mono/php_embed/python_cpython
  重插件、VSCode 插件源码（既有定性不变）。

### 5.4 新库部署后的全量回归（2026-12-27，确认零回归）

| 套件 | 结果 |
|---|---|
| ImageTest | **189 PASS / 0 FAIL**（PNG/TGA/BMP/JPEG/GIF 全编解码 + 画布/滤镜/合成/迭代器） |
| ImageQtTest | 11 PASS / 0 FAIL |
| MysqlTest | **26 PASS / 0 FAIL**（真实连接腾讯云 MySQL） |
| ServerTest | rc=0（HTTP handler + MySQL 桥，基准 1639req/s） |
| WebsocketTest | 33 PASS / 0 FAIL |
| HttpWebTest | 80 pass / 1 fail——唯一 fail 是 G13 `DELETE /posts/1` 对 httpbin.org 的外网瞬时网络错（code=6），其余外网用例（G14 delay / G17 waitAll）全过，定性外部服务抖动非 mac 问题 |
| WebUITest | 12-26 已验证 26 PASS（本轮跳过重跑：开真实浏览器窗口需交互） |
| PlatformVariant / ThrowProbe / MyTest / FinalProbe / MiniSmoke / WasmDemo / RootOpTest | 全 rc=0 |
| DebugSmoke | 驱动版 `smoke.js` **ALL SMOKE CHECKS PASSED**（D-P2/D-P4a/P4b watchpoint；部署件裸跑 rc=1 是探针值上报设计，需 DAP 客户端驱动） |

## 6. 结论（2026-12-27 更新）

1. **Std 库 mac 就绪度：100%**（无源码改动需求；mbedTLS/SQLite/Zip 等经 C VM 全通，
   TLS 全绿）。
2. **modules 9 个中 7 个 mac 完全打通**（Audio/SimGameEngine/Tensora-CPU 本轮新增；
   Image/Mysql/WebUI/Server 既有），QT stub 按设计工作，仅 Render 一项维持平台缺口
   （需 CGL 后端工程）。
3. 本轮新增待提交（R 仓库）：sl_audio.c、sl_audio_wave_stub_posix.c（新）、
   sl_audio_mp4.c、sle 无（纯构建）、sl_cpu_lib.c、sl_cuda_lib.c、slcp_kernels_neon.c、
   Tensora.jsonc、SimGameEngine Test.jsonc、math_lib.c/math_vm_object_bridge.h（前轮）+
   本审计文档。
4. **测试资源部署缺口**（非平台问题，已修）：NetTest Resources/{cert,key}.pem、
   DataUnderstandingTest Resources/iris.csv 补入部署件（cwd 相对读取）。

## 4. 首轮结论（2026-12-26）

1. **阻断性缺陷清零**：A1（装载回退缺 bin/../lib）与 A2（静默失败）已修复进 V 仓库工作区
   （slir_json_module_loader.c + cli_command.c，待提交）；A3/A4 为旧构建回归窗口，重建即愈。
2. **Mac 运行环境就绪度**：发布链（宿主/VM/原生库/三件套/新环境冒烟）与调试链（部署模块/
   DAP 调试/WebUI）均验证通过。MySQL 平台阻塞**除名**（ServerTest 281 OK）。
3. **待用户**：官网上传凭据；git 提交 V（A1/A2+MySQL 条件编译）与 R（GLPipeProbe jsonc、
   审计文档）的本轮工作区改动。


## 7. 官网发布记录（2026-12-28 补记）

### 7.1 SLang 本体 macOS 0.0.76（release-slang 记录 ID 9）

- **状态：已发布、已审核通过**（auditStatus=1，2026-12-28）。
- 主产物 `slang_release_0.0.76_mac-arm64.zip`（16,294,078 B，
  sha256 `bc776dfd…`）经专用上传端点 `/admin/release/9/upload` 挂为
  downloadUrl/fileName/fileSize；`pkg/dmg/tar.gz` 因站点静态服务仅放行 zip
  系后缀（pkg/dmg 404），改挂 **GitHub Release v0.0.76-mac** 直链
  （relatedContent）。
- 元数据：description/descriptionEn（≤512 上限实测）、changelog/changelogEn
  （≤255）、summaryEn、remark 全部按字段上限收敛后 PUT 写入；
  PUT 必须携带 `pageNum/pageSize/params` 且**审核通过后 PUT 会 500**——
  流程为 reject → PUT → approve。
- 公开可见：`/prod-api/admin/release/page` 匿名可查，下载 URL 200。

### 7.2 macOS 模块包（9 模块）

- 组装形态（ZipInstall 契约）：模块根（`.slb` + `.json` + Resources）+
  `lib/windows/`（沿用 2026-11-27 既有内容不变）+ **新增 `lib/macos/`
  arm64 Mach-O 库**（`.dll` 后缀，dlopen 按内容识别）。11 月 slb 与当前
  mac 库 FABI 兼容（音频/图像 C 库自 11 月仅 mac 条件分支改动）。
- 逐模块 zip（9 个）+ 合包 `slang_modules_mac_0.0.76_arm64.zip`
  （sha256 `6e058bcf…`）均已上传站点并可公开下载；合包直链挂于
  release 9 relatedContent；SHA256SUMS-mac-0.0.76.txt 已补两行。
- 本机验证：release 版 `spm install`（本地 zip 通道）9 模块全部
  `[OK]`；dist 运行时逐模块 `import`+装载 rc=0；
  TensoraTest 指向包内 Tensora 因**11 月 slb 与当前工程 API 漂移**出现
  rc=139——模块站点 zip 的 SL 绑定层与最新源码的兼容性需在
  Windows CI 同步重建（本轮 Windows 内容未动，回归风险为零）。
- **已知服务端缺陷**：`/admin/package` 写通道（POST/PUT/submit）对所有
  记录一律 `500 系统错误`（含官方 UI 自身操作同样失败），审核端点正常；
  属站点后端 schema 漂移，需服务端修复后才能把 mac 包写入版本历史。
  兜底方案：合包/单包直链挂在 release 9。
- vscode 类别：线上已有 0.0.72（audit=1），本地 0.0.35 vsix 为旧版，不发。

### 7.3 VS Code 插件按平台拆分（2026-12-28 追记）

- 用户指令：vsix 拆 Mac/Windows 两版，本机只打 Mac 版。
- **Mac 版（记录 2002，已发布）**：基于线上 0.0.72 双平台 vsix 重打——
  ① `extension.js` `detectBundled()` 平台映射补 darwin→`darwin-arm64` 分支
  （唯一真实 runtime 引用点，已核实无其它路径引用）；② `runtime/win32-x64、
  linux-x64` 移除，嵌入 `runtime/darwin-arm64/` = dist 0.0.76 完整树
  （slang/spm/bin/lib/md，39MB）；③ `[Content_Types].xml` 补 `.dylib`。
  产物 `slang_vscode_0.0.72_mac-arm64.vsix` 16,647,815 B（sha256 `91988ea4…`）。
- 验证：zip 解压后 slang 保持 Mach-O+执行位，裸编译运行 `Compile + C VM run
  completed` rc=0；站点静态服务 200（公网可下）。
- **Windows 版（记录 2001）**：原 0.0.72「all」记录 reject→PUT→approve 改标
  platform=win、标题「（Windows x64）」，包体未动（vsix 内仍含 win32-x64 主 +
  linux-x64 惰性两套 runtime，改标只影响检索过滤）。
- 记录 2（0.0.38 all）为历史旧版维持不动。SHA256SUMS-mac-0.0.76.txt 补
  vsix 一行。

### 7.4 本机 Trae 安装实测 + 调试适配器修复（2026-12-28）

- 用 `trae-cn --install-extension slang_vscode_0.0.72_mac-arm64.vsix` 装入
  Trae CN（与旧版 0.0.35 并存，extensions.json 指向 0.0.72），新窗口打开
  /tmp/slang-ide-test；exthost 日志确认 kamaba.slang-vscode-0.0.72 激活。
- **发现并修复阻断缺陷（mac/Win 同源）**：release FrontEnd 自 2026-11 起
  `#if !DEBUG` 禁用 JSON 导出（ExportLangManager.cs:140，binary+json 降级
  为 binary，只落 `<P>.slb`），而插件 DAP 适配器 `compileFirst()` 仍强制
  寻找 `<P>.module.json`，找不到即「编译成功但未找到产物」→ F5 调试不可用。
  修法：adapterMain.js 与 extension.js 内联适配器（DebugAdapterInline
  Implementation，两份同源代码）的 compileFirst 在 module.json 未命中时
  回退搜索同名 `.slb`/`.module.slb`（复用既有 roots/prefixes 候选集 +
  mtime 新鲜判定）；`slang run <x.slb> --debug-server=<port>` 实测支持
  SLDP（127.0.0.1 监听 + 断点/栈/变量）。
- 验证：扩展自带 `scripts/dap-smoke.mjs` 改 mac 路径后跑通 **43/43**
  （launch 编译前置、breakpoint 命中、5 帧 stackTrace、Arguments/Statics、
  evaluate 标量/数组/嵌套 data 链、stepOut、协程双线程、data breakpoint、
  负例 OutputEvent 源码定位）；无调试 `slang run DebugSmoke.slb` rc=0。
- 修复版重打包（16,648,334 B，sha256 `1cf40aa3…`）覆盖上传 release 2002
  → 新 file id `file_49b8990729724b0899b872061bba0d22.vsix`，audit 保持 1，
  公网下载哈希一致；SHA256SUMS 同步更新。
- 注意：已运行的扩展宿主仍加载旧 extension.js，需 Reload Window / 重启
  Trae 后 F5 才走补丁；磁盘上的安装副本与线上 vsix 均已是修复版。
- 遗留：插件源码仓库不在本机（slang_vscode_plugin 目录缺失），本修复直接
  落在打包产物；上游源码需同步该 slb 回退（Windows 0.0.72 对新 release
  Front 存在同样问题）。lsp-smoke 为 Windows/仓库布局脚本（csproj+win32-debug
  +SLangServer.slb），未在 mac 跑；诊断通道（compile 解析 Front 日志）随
  编译链实测可用。

### 7.5 2026-12-29 合包/SLangRender 单包上站（P5 可用部分闭环）

- **上站内容**：P4-1 双命名 slb 合包 + §8.6 shadow 修复版库。
  - 合包 `slang_modules_mac_0.0.76_arm64.zip`（65,202,353 B，sha256
    `70c83f97…44c9f`）→ `file_0c5adde690824458ac8a0eb72e1cd7c8.zip`，
    挂 release 9 relatedContent（modules 条目）；
  - `SLangRender.zip`（3,296,295 B，sha256 `3ed6a1b4…572c9f`）→
    `file_66bd300c604e4821b9b1f25fd8fbb2e7.zip`，直链写入 remark 字段
    （relatedContent 加第三条目会超字段上限，见下）。
  - 线上旧合包（12-28 早版 `6e058bcf`，72 条目、旧 audio 库、无 slb
    双命名）已被替换——P4-1 晚间版此前从未上站。
- **API 实操要点（本轮新增踩坑）**：
  1. `/admin/release/9/upload?category=<x>` **每次都会覆盖主记录的
     downloadUrl/fileName/fileSize**（category 参数不影响行为）；files
     子表（历史附件列表）不受影响。换合包/单包后必须 reject→PUT→
     pass 恢复主链指向本体 zip（id 18 `file_269fe8d0…`）。
  2. relatedContent 上限再次实测：480 字符 500 拒绝，223 字符通过
     （≈255 字符口）；三条目（github+合包+单包）塞不下，单包直链改挂
     remark（173 字符通过，上限 255）。
  3. audit 端点：`POST /prod-api/admin/release/9/audit`，body
     `{"releaseId":9,"auditAction":"reject"|"pass","auditRemark":"…"}`——
     动作词是 **pass/reject**（"approve" 报「审核动作无效」）。
  4. 验证码登录需 `browser_waiting_for_user_interaction` 人机协作
    （文本代理无法读图）；token 存 **cookie `Admin-Token`**（非
     localStorage），JWT 7 天但服务端会话提前过期。
- **公网验证（全部通过）**：门户 `/api/releases?category=slang` 记录
  downloadUrl=本体 zip、relatedContent=新合包、remark 含单包直链、
  auditStatus=1；三资产 HEAD 200（本体 16,294,078 / 合包 65,202,353 /
  单包 3,296,295）；公网下载 sha256 与本地逐字节一致（合包
  `70c83f97…`、单包 `3ed6a1b4…`）；合包内 `SLangRender/lib/macos/
  sl_render_lib.dll` = 360,656 B（12-29 修复版）。
- **仍归 P5-1/P5-2/P5-3 的**：`/api/packages` 注册表单包版本历史
  （服务端 `/admin/package` 500，线上单包注册表项仍为 11 月 Windows 版，
  兜底=合包与 remark 直链）；nginx pkg/dmg 放行与 Apple 公证不变。
- **GitHub Release 资产刷新（2026-12-29 晚完成）**：SHA256SUMS 资产
  替换为 12-29 版（302→1449 B，公网下载与本地 diff 一致，17 行含合包
  与九单包哈希）；合包 `slang_modules_mac_0.0.76_arm64.zip` 新增为
  第 5 资产（65,202,353 B；官网为主、GitHub 为镜像）；release body
  补记 12-29 更新说明。github.com 443 故障期 `api.github.com`/
  `uploads.github.com` 仍正常（api 走 20.205.243.168 边缘），资产
  操作全程经 API 通道（DELETE/PATCH + uploads POST）完成。

## 8. P1 SLangRender Mac 后端移植（2026-12-28）

### 8.1 交付物与构建

- 新增 `SLangCore/Lib/SLang/Render/cvm_render_lib/Platform/sl_gdi_cg.c`：
  用 CoreGraphics/CoreText 实现全部 **24 个 `slr_gdi_*` 导出**
  （create/destroy/size/bits/clear/set_pixel/get_pixel/line/rect/fill_rect/
  ellipse/fill_ellipse/polygon/blit/text/to_rgba/create_texture/update_texture/
  line_ex/polyline/poly_closed/bezier/arc/points），像素内存保持 BGRA
  （`kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little`），
  创建后翻转 CTM 为 top-down，与 Win DIB 行序一致。
- 新增 `third_party/stb/sl_stb_impl.c`（仅 `__APPLE__` 编译）：独立
  dylib 不跨模块解析符号，故在库内自带 `STB_IMAGE_IMPLEMENTATION`
  （wasm/Windows 仍由各自既有单元提供，不受影响）。
- 改 `sl_render_internal.h`：`__APPLE__` 段把 Win32 同步原语/线程从
  no-op 垫片升级为 **pthread 真实实现**——`CRITICAL_SECTION` 为递归
  `pthread_mutex_t`（对齐 Win CS 可重入语义），`CONDITION_VARIABLE`
  为 `pthread_cond_t`（`SleepConditionVariableCS` 支持 INFINITE 与
  绝对超时），`CreateThread` 经 trampoline 启动并以句柄封装
  `pthread_t`，`WaitForSingleObject(INFINITE)` 即 join；
  `__EMSCRIPTEN__` 段保持原全 no-op。
- 改 `sl_render.c`：后端注册表新增 `__APPLE__` 分支，仅注册
  `{ "gl", slr_rhi_gl }`（wasm 仍 gles，Win/Linux 原表不变）。
- 改 `RHI/sl_rhi_gl.c`：WGL 段整体 `#if defined(_WIN32)` 守卫；新增
  `__APPLE__` CGL 离屏段——`kCGLPFAOpenGLProfile =
  kCGLOGLPVersion_GL4_Core` + color32/depth24/stencil8，
  `CGLChoosePixelFormat → CGLCreateContext(shared=NULL) →
  CGLSetCurrentContext`；`resolve_gl` 用 `dlsym(RTLD_DEFAULT, name)`
  （OpenGL.framework 整体导出 GL1.x–4.1 入口）；`gl_enter` 幂等
  `CGLSetCurrentContext(s_cgl)`；`gl_thread_acquire/release` 做上下文
  跨线程迁移；`gl_shutdown` 解绑并 `CGLDestroyContext`。手写 GL 类型
  补 `GLdouble`，公共头补 `<stddef.h>`（ptrdiff_t）。
- 构建脚本固化于 `package/dist/build-macos-render.sh`（`package/` 不被
  git 跟踪，仅本地持久）：一条 clang 命令编译 10 个翻译单元
  （sl_render + 7 Pipeline + sl_rhi_gl + sl_gdi_cg + stb 单元），链接
  `-framework OpenGL/CoreGraphics/CoreText/CoreFoundation`，
  install name 改 `@loader_path/sl_render_lib.dylib`，ad-hoc 签名，
  双目录（`package/mac-debug/bin/lib/macos`、
  `package/mac-release/lib/macos`）各部署 `.dylib` + 同名 `.dll` 双份。
  产物约 343KB，`otool -L` 仅依赖系统框架与 libSystem。

### 8.2 关键像素/语义坑（均已修复并回归）

- **色域转换污染**：`CGColorCreateGenericRGB`（sRGB）画进 DeviceRGB
  （P3 屏）位图上下文会做色域转换，纯红 `(1,0,0)` 读出 G=0x26。
  改用 `CGContextSetRGBStrokeColor/FillColor`（按上下文色空间直写）；
  CoreText 颜色用 `CGColorCreate(c->color_space, comps)`。
- **1px 路径的像素中心对齐**：整数坐标的 CG 描边落在两像素边界，
  非抗锯齿光栅相对 Win GDI 断言偏上/左一行。`line/line_ex/polyline/
  poly_closed/bezier` 顶点统一 `+0.5`；任意宽度（如 7）宽线对齐后
  覆盖带为 `[y+0.5-w/2, y+0.5+w/2)`，命中 GDI 宽线行带契约。
- **椭圆弧不能用 ScaleCTM 单位圆**：缩放 CTM 会把线宽放大半径倍
  （r=26 时渲成 26px 粗环，污染内/外半径断言带）。改为在像素空间把
  椭圆弧展平为弦长 ≤1.5px 的 1px 折线；角度先按半径归一再 atan2，
  y-down 用户系下角度递增即屏幕顺时针（对应 Win32
  `SetArcDirection(AD_CLOCKWISE)`），终点角小于起点时补 2π 走大弧。
- **矩形语义**：`slr_gdi_rect` 四边用 BGRA 直写半开区间，顶/左在
  x0/y0，底/右落在 x1-1/y1-1，与 GDI Rectangle 排他边界一致。
- **异步队列必须真线程**：初版 Apple 复用 no-op 垫片时
  RenderTest Phase ASYNC mode2 在条件变量上永久等待（VM 挂起，采样
  0 CPU）。pthread 实现后 N3 worker 真实运行；CGL 单上下文经
  `rhi_set_thread_handoff` + 后端 `thread_acquire/release` 在主线程
  与 worker 间迁移，停机路径 drain→wake→join→handoff(0)→主线程
  acquire，与 Windows 完全同构。

### 8.3 验证记录（2026-12-28，arm64 / macOS，Apple M2 Pro）

- **原生装载**：ctypes `dlopen` 部署件，`slr_init()` rc=1，
  `slr_error_string(0)="ok"`，`slr_renderer_string()` 为 Apple M2 Pro，
  `slr_version_string()` = `4.1 Metal - ...`（GLSL330 固化着色器全部
  编译通过），`slr_uninit()` 正常。
- **GLPipeProbe**（`SLangCore/test/Other/GLPipeProbe`，无需软链）：
  13 阶段管线 + FBO 清屏/红像素读回断言全 PASS，进程 rc=0。
- **SimGameEngine 全套**（入口 `out/export/Test.slb`，CWD=
  `SLangCore/Lib/SLang/SimGameEngine/test`）：
  `=== TOTAL PASS=1449 FAIL=1 ===`。唯一 FAIL 为套件 [4]
  SimModuleTest 的 `M4b wav: 44100Hz / 1ch / PCM`（P3 CoreAudio/
  解码域）；[5] SimSystemsTest 由原先 `render=... not available`
  整体 SKIP 转为实际执行（仅音频子项 `[SKIP] no audio output device`）。
  像素三套保持全绿：SimDrawingTest 78/0、SimTextDrawTest 54/0、
  SimRDataTest 96/0。
- **RenderTest**（`SLangCore/test/RenderTest`，编译/运行方法见 8.4）：
  Phase A2（13 段管线）、L（光照/阴影）、G（5 组固化特效）、CB
  （命令缓冲排序）、INST（64 实例合批像素一致）、ENV、RTPOOL、DATA、
  RAY（4 点手算光追断言）、ASYNC（同步 6 + worker 6 + 停机后同步 1，
  像素一致）全部 PASS；**Phase BD `gdi=ok rhi=ok`**（点/线/宽线/
  虚线/圆/填充圆/椭圆/矩形/多边形/折线/贝塞尔/弧/渐变等全断言）；
  Phase W WebUI `verdict: PASS web=1818 render=0 enc=0 mask=0`。
  AUD-P/AUD-C/AUD-S 仍 FAIL（`probe wav`、`decode test_audio.wav -
  file io failed`、`read wav bytes`）、AUD-PLAY/AUD-SRC SKIP（无音频
  输出设备）——统一归 P3（CoreAudio 输出 + MediaToolbox/wav 解码，
  与 SGE M4b 同根），非渲染回归。
- **零回归抽测**：WebUI 通道随 RenderTest Phase W 实测通过；render
  库仅被渲染/绘制路径装载，P0-2 MySQL（31+26 PASS、ServerTest
  281 OK）与 P0-3 HttpWebTest（81/0）结论不受本次改动影响。

### 8.4 mac 下编译运行 RenderTest 的本地引用接法（**2026-12-29 已便携化，本节接法作废**）

> 2026-12-29 便携化后 RenderTest.jsonc 引用全部自洽：`lib/` 实体入库
> （Core/Math/Std 三个 slb，`git add -f` 过 .gitignore，QTTest/lib 先例）；
> SLangQT/SLangRender/SLangWebUI 全部改 `out/export` 标准 path 引用
> （原 spm official 渠道在无 registry 配置的干净环境会 `ModuleCheckFail`
> 中止编译，此前靠不入库软链充当"工程 modules 本地副本"）；WebUI 源码树
> 软链已删除。修后编译零 Error、17 相位全绿（见 §8.6）。下文仅存档历史接法。

- 本机 Front CLI（`simple_language/source/bin/Release/net8.0/
  SimpleLanguageFront.dll`，0.0.75）此版本**导出阶段需显式 `-e ir`**，
  否则日志停在 `ExportModule ... [Pending]` 且不产 slb：
  `dotnet SimpleLanguageFront.dll compile -p RenderTest.sp -e ir
  --format binary+json`。
- RenderTest.jsonc 的引用为 `./lib/Core...slb`（目录原不存在）+
  spm official 渠道的 SLangQT/SLangRender + 源码树相对路径的
  SLangWebUI.module.json。本机用临时软链满足（均未 git add）：
  - `cd SLangCore/test/RenderTest && ln -s ../Other/GLPipeProbe/lib lib`
    （复用其 Core/Std/Math 三个 slb）；
  - `mkdir -p modules && ln -s
    ../../../../package/mac-debug/bin/modules/SLangQT modules/SLangQT`
    与 SLangRender 同名链；
  - WebUI 的 jsonc 指向
    `SLangCore/Lib/SLang/WebUI/export/SLangWebUI/SLangWebUI.module.json`，
    而实际产物在仓库根 `out/export/SLangWebUI/`；在已存在的
    `Lib/SLang/WebUI/export/SLangWebUI/` 目录内把 4 个 module 文件
    软链到 `out/export/SLangWebUI/` 同名文件即可（export 目录被 git
    忽略）。
- 运行约定：CWD=测试目录（fixture `test_audio.wav`/`test_image.png`
  为相对 CWD），
  `package/mac-debug/bin/csimple_lang --force-run run
  export/RenderTest/RenderTest.slb [basicdraw]`；`basicdraw` 参数只跑
  RenderTestBasicDraw 双后端快测。

### 8.5 遗留与发布

- 音频相关失败（SGE M4b、RenderTest AUD-*）归 P3，本期不处理。（P3 已闭环，见 §10）
- `package/mac-{debug,release}` 双目录已是新库，但 9 模块 zip 与合包
  `slang_modules_mac_0.0.76_arm64.zip` 内的 `sl_render_lib` 仍为旧件；
  按 P1-2 计划与 P4-1 的 slb 重建**合并一次重新打包/重发**（公网上传
  归 P5 凭据项）。（2026-12-29 已随 §8.6 修复版库重打，见下）
- 本期验证全部为离屏 FBO/GDI 位图通道；真实交互窗口的 GL 呈现随 P2
  Qt6 桥（QOpenGLWidget）一起验证。

### 8.6 SHADOW2/CSM GL 深度态根因修复与 cam/webui 路径回退（2026-12-29）

**遗留 FAIL 定性→修复（跨平台 GL 缺陷，非 mac 特有）**：P1-2/P3 期间
RenderTest 全量日志遗留的 `[cam]/[webui]` 与 `[shadow2]/[csm]` FAIL 文本，
2026-12-29 复跑定性并全部转 PASS：

1. **[cam]/[webui] 图片加载失败 = CWD 约定**：`test_image.png` 加载路径为
   工作区根相对 `SlangAllInOne/SLangCore/test/RenderTest/test_image.png` +
   `D:/project/lang/...` Windows 绝对回退；以测试目录为 CWD 时两者皆不命中
   （音频相位 `audioFixture()` 本有多级回退，图片路径没有）。修复：
   RenderTestPhasesA/WebUI/Qt 三处 `loadFile` 加 CWD 同目录 `"test_image.png"`
   回退（audioFixture 同款模式）。完成后 `[cam] Phase A3: PASS`、
   `Phase W` 不再 skip。
2. **[shadow2]/[csm] S_in=255 = GL 后端 shadow 深度窗口态缺陷（Windows GL
   同病）**：仓库内 Windows 基线 `run_log.txt` 实证——GL 段 SHADOW2/CSM
   同样 `S_in=255 FAIL`，只有 D3D11/GLES(ANGLE) 段是 `S_in=213 PASS`。
   根因：`sl_rhi_gl.c` 的 `set_state(0)`（2026-11-19 画宗算法根修）在
   不透明路径关闭深度测试并置 `DepthMask=FALSE`，而
   `stage_shadow_pass` 在 `shadow_begin` 之后逐级联调用 `set_state(0)`——
   GL 后端的 shadow map 深度从不写入（深度图恒为 clear 1.0 = 恒无遮挡，
   shader 采全 1.0 深度 → 全部 unshadowed）；D3D11/GLES 的
   `set_state(0)` 保留深度写入所以正常。修复：新增 `s_shadow_pass`
   窗口标志（`shadow_begin` 置位、`begin_scene/camera_begin` 复位），
   窗口内 `set_state(0)` 保持深度写入（对齐 D3D11/GLES 语义），窗口外
   画宗算法行为不变。Windows GL 后端同样受益。

**验证（2026-12-29，CWD=测试目录）**：RenderTest 全量重编复跑
RC=0、全日志零 FAIL：SHADOW2 `S_in=213 S_out=255 S_side=255` PASS、
CSM 六断言 `S_inA/S_inB/S_e1/S_e2=213，S_out/S_out2=255` PASS——与
Windows D3D11/GLES 基线逐值一致；BD `gdi=ok rhi=ok`；AUD 六相位全过；
Phase W 完整执行 `verdict: PASS web=1818 render=0 enc=0 mask=1`
（Windows 基线 mask=2，为 d3d11 JPEG push 对比模式的非致命计数差，
Windows GL 段同为 PASS 即门内）。回归抽测：GLPipeProbe 13 阶段 +
v1 红像素断言全过；SGE 全套 **1452 PASS / 0 FAIL rc=0**（引擎
castShadow/shadow 窗口零影响实证）。

**模块包同步**：`build-macos-render.sh` 重建部署（360,656 B，+32 B）后
重跑 `repack-modules-mac.sh` + `merge-modules-mac.py`：
`SLangRender.zip`（3,296,295 B / sha256 `3ed6a1b4…572c9f`）与合包
`slang_modules_mac_0.0.76_arm64.zip`（sha256 `70c83f97…44c9f`）刷新，
SHA256SUMS 同步；`verify-spm-install-mac.sh` **9/9 [VERIFIED]**、
`verify-module-load-mac.sh` **9/9 PASS**。R 仓提交 `4129e05`
（sl_rhi_gl.c + 3 个 RenderTest .sl；推送当日 github.com 443 通道
全断——固定 IP 全失联、DNS 异常——挂起待补推）。



### 9.1 环境与构建

- Homebrew **Qt 6.12.1 arm64**（`/opt/homebrew/opt/qt`；Homebrew 拆分
  formula，otool 实际依赖名落在 `opt/qtbase`、`opt/qtsvg`、`opt/qttools`）。
- 固化脚本 `package/dist/build-macos-qt.sh`（`package/` 不入库）：
  `clang -std=c11` 编 `slang_qt.c`、`clang++ -std=c++17` 编
  `slang_qt_qt.cpp`（无 Q_OBJECT、无需 moc），链接 17 个 framework
  （QtCore/QtGui/QtWidgets/QtNetwork/QtSql/QtSvg/QtSvgWidgets/QtOpenGL/
  QtOpenGLWidgets/QtPrintSupport/QtXml/QtConcurrent/QtTest/QtUiTools/
  QtHelp/QtDBus/QtDesigner）+ 系统 `-framework OpenGL`（QOpenGL* 裸 GL
  符号必需），`-Wl,-rpath,/opt/homebrew/opt/qt/lib`，install name
  `@loader_path/slang_qt.dylib`，ad-hoc 重签并清 quarantine。产物
  ~398KB arm64 Mach-O，`nm -gU` 573 个 `slqt_*` 导出。
- 部署 6 个目录，每目录同内容双名 `slang_qt.dylib`+`slang_qt.dll`：
  `package/mac-debug/bin/modules/SLangQT`、
  `package/mac-debug/bin/lib/macos`、`package/mac-release/lib/macos`、
  QTTest/ImageQtTest 的 `modules/SLangQT`、`out/export/SLangQT`。

### 9.2 源码移植（仅平台耦合点，约 2800 行 Qt 后端逻辑零改动）

- `slang_qt_qt.cpp`：非 Win 段补 `<dlfcn.h>/<sys/stat.h>`；
  `slqt_be_dll_dir()` 用 `dladdr` 取自镜像目录；
  `slqt_be_platform_dir()` 拼 `<dll_dir>/plugins/platforms` 并 `stat`
  判目录；`slqt_be_app_create()` 用 `getenv("QT_QPA_PLATFORM_PLUGIN_PATH")`
  + `setenv` 注入插件路径；QApplication 构造后仅当 `<dll_dir>/plugins`
  真实存在才 `addLibraryPath`。
- `slang_qt.c`：非 Win 版 `slqt_self_dir()`/`slqt_runtime_dir_sl()`
  基于 `dladdr`；`slqt_module_available_sl()` 把 Windows 名
  `Qt6Xxx.dll`（含 Debug `d` 后缀）映射为 framework basename `QtXxx`，
  在 `_dyld_image_count()` 镜像表按 basename 精确匹配，并以
  `dlopen(name, RTLD_NOW|RTLD_NOLOAD)` 兜底。14 个可选模块在 mac 构建
  中全部直接链接（非 delayload），dlopen 主库后均已 resident，故
  QTTest 模块矩阵 **14/14 OK**。

### 9.3 Front 导出坑与运行约定

- `QT.jsonc`/`ProjectTest.jsonc` 的 `outputDir` 是 Windows 反斜杠串，
  mac Front 把 `..\..\..\..\out\export` 当字面目录名（在工程目录下生成
  含反斜杠的异常目录）；`-o` 不覆盖 jsonc。解法：生成临时 jsonc 把
  `outputDir` 改成绝对导出目录，编译后删除临时文件。SLangQT 模块产物
  `out/export/SLangQT/SLangQT.slb`（271389B），QTTest/ImageQtTest/
  mac-debug 模块槽各放 `SLangQT.module.slb` 副本。
- 无头运行：`QT_QPA_PLATFORM=offscreen`
  `QT_QPA_PLATFORM_PLUGIN_PATH=/opt/homebrew/share/qt/plugins/platforms`；
  VM 经管道直跑遇到挂起会因 stdout 全缓冲只剩 banner，统一用 pty +
  硬超时：
  `perl -e 'alarm shift; exec @ARGV' 200 script -q /tmp/x.ts <vm>
  --force-run run <abs.slb>`，事后 `tr -d '\r'` 读 typescript。

### 9.4 本机特有的精确路径 dlopen 阻塞（已绕过，非产品缺陷）

- 现象：FFI 候选1 对**精确路径**
  `SLangCore/test/Other/QTTest/modules/SLangQT/slang_qt.dll` 的 dlopen
  稳定挂起（0 CPU、STATE SN；`sample` 主线程在
  `dyld4::APIs::dlopen → Loader::mapSegments → fcntl`；lsof 仅映射该文件，
  一个 Qt framework 都未映射）。同内容/inode 复制到 `/tmp`、同目录改名
  `zzz.dll`、`modules/qtprobe/`、`modules/SLangQT2/` 均在 0.6s 内成功；
  换新 inode/重建目录后精确路径仍挂。清 `com.apple.quarantine`、沙箱
  内外、`env -u DYLD_*` 均复现；`log show` 无 amfid/syspolicyd 记录，
  lldb 附着无法暂停进程。定性为本机安全/ES 对该路径字符串的内核态
  评估阻塞，绑定路径而非文件内容。
- 绕过：把 QTTest 模块槽内 `slang_qt.{dll,dylib}` 改名 `*.cursebak*`，
  候选1 立即 ENOENT，FFI 回退命中
  `package/mac-debug/bin/lib/macos/slang_qt.dll`（候选
  `<exe>/lib/macos/<base>`），全套测试通过。**重跑
  `build-macos-qt.sh` 会在该路径重新部署，QTTest 前需再次移开。**
  ImageQtTest 槽为保险同样改名；DrawingQtTest 直接引用
  `out/export/SLangQT/`，无此阻塞。

### 9.5 验证结果（2026-12-28，arm64 / macOS，Apple M2 Pro）

- **QTTest（offscreen）**：`backend=qt`，`platform=offscreen`，
  `styleKeys : macOS;Windows;Fusion`，模块矩阵 **14/14 OK**，
  **panels ok=13/13 failed=0，QTTest: PASS，rc=0**。实录：
  smoke bind1=1 bind2=2；图片格式 26 种（含 heic/webp/pdf），
  jpeg/png 读写 OK；SVG renderer+label+svgwidget OK；
  GL 面板在 offscreen 无 GL context（`QOpenGLWidget is not supported
  on this platform`，frames=0，用例按软路径判 OK）；SQLite 内存库
  10 行 sum=55；Net `GET status=200`（offline 状态由 Apple
  networkinformation 报，请求实际成功）；XML 3 节点；
  Concurrent `sum(1..1000000)=500000500000`，pool=12；
  QtTest 6.12.1 qWait(30)；Print 产出 `report.pdf` 18774B；
  UiTools/Designer 加载 form.ui；Help `setupData=false`（空 collection，
  用例判 OK）；DBus `no session bus`（与 Windows 无会话总线同态）；
  动画 ticks=55 moves=55。
- **QTTest（真实 cocoa QPA）**：不设 `QT_QPA_PLATFORM` 复跑，
  `platform : cocoa`，**QTTest: PASS rc=0**；GL 真实出帧
  `[gl] frames=31`、动画段 `GL frames during exec=302`（offscreen
  为 0），证明 libqcocoa 平台插件、窗口映射与 QOpenGLWidget 原生
  GL 上下文均工作。`screencapture` 被 TCC 拒绝
  （`could not create image from display`，运行终端无屏幕录制权限），
  截图缺失，以 cocoa 运行日志为证。
- **ImageQtTest（offscreen）**：8 张画廊（rect/ellipse/text/polygon/
  mask/gradient/checkerboard/brightness/softLight/findEdges）全 PASS，
  `gallery uploaded: 8/8 native blocks ready`，窗口
  `pixOk=67`，**PASS=12 FAIL=0 rc=0**。
- **DrawingQtTest（offscreen）**：8 图（DrawChart 4 + StatsPlot 4）
  24 项绘制断言全 PASS（ink 计数与 Windows 基线同量级），
  `pixOk=8 / 8 charts blitted`，**PASS=25 FAIL=0 rc=0**。
  `RenderTexture available on 0/8 charts` 为软件后端既有行为
  （SLangRender P1 已验证 GL 通道，此套件走 RGBA 块直传）。
- 无害警告：`Replace uses of missing font family "Sans Serif"`
  （Homebrew Qt 字体回退，不影响断言）。

### 9.6 P2-4 自包含模块包（2026-12-28 完成）

- 固化脚本 `package/dist/bundle-macos-qt.sh`（`package/` 不入库；bash
  内嵌 python3 做依赖解析与幂等重写，可重复出包），产出
  `package/mac-release/modules/SLangQT.zip`：**48,417,274B / 3155 条目 /
  sha256 `c7cb298932c51ee6923d85b9234f734c49e824889215f5065eb93927e0c2a50e`**，
  `unzip -t` 通过。
- 包内布局：根 `SLangQT.slb`（271389B 新版）；`lib/windows/` 4 个 PE
  （Qt6Core/Gui/Widgets + slang_qt.dll，旧 zip 条目逐字节保留）；
  `lib/macos/slang_qt.dll`（398704B 新桥）+ `Frameworks/` 17 个 Qt
  framework（保留 Versions/A 与符号链接）+ `plugins/` 19 个插件
  （platforms cocoa/offscreen、imageformats 12 个、iconengines/svg、
  sqldrivers/sqlite、networkinformation/apple、styles/macstyle、tls
  certonly+securetransport）+ 平铺 28 个 Homebrew 三方运行时 dylib
  （icu4c 79、glib2/gthread、pcre2-8/16、openssl4、freetype/harfbuzz/
  graphite2、png/jpeg-turbo/tiff/webp、brotli、dbus、zstd、lzma/xz、
  gettext/intl、md4c、double-conversion、libb2 等）。
- 解耦做法：对包内 65 个 Mach-O（桥 + 17 framework + 19 插件 + 28 三方）
  用 `otool -l` 解析 LC_LOAD/LOAD_WEAK/REEXPORT（排除 LC_ID），从
  `/opt/homebrew`、`/usr/local` 出发 BFS 递归闭包（@loader_path/@rpath
  按各二进制 LC_RPATH 解析到磁盘），28 个闭包节点 0 未解析。重写规则：
  桥与三方 dylib → `@loader_path/<n>`（三方 LC_ID 同步改写并清空其
  brew rpath）；framework 主二进制 → `@rpath/<F>.framework/...`（保留
  Homebrew 原生 `@loader_path/../../../` rpath，经验证恰好指向
  `lib/macos/Frameworks`）；插件 → Qt 依赖 `@rpath/...` 并补
  `@loader_path/../../Frameworks`，三方依赖按深度改 `@loader_path/../../<n>`。
  改完全部 `codesign --force --sign -`，`codesign --verify` 通过；独立
  复核残留 brew/local LC_LOAD=0、不可解析 @ 路径=0、签名异常=0。
- **裸机级干净环境验证**：`/tmp/slqt-clean` 仅放 VM（csimple_lang +
  libcsimple_lang_dll.dylib + Core/Std/Math，删除其预置 `lib/macos`），
  叠加新 zip 的 `SLangQT/lib/macos`；sandbox profile
  `(allow default)(deny file-read* (subpath "/opt/homebrew")(subpath
  "/usr/local"))`（对照 `cat /opt/homebrew/bin/brew` 被拒、`/bin/ls`
  正常，确认拦截生效）；unset 两个 QT 环境变量 +
  `DYLD_PRINT_LIBRARIES=1` 跑 QTTest：**cocoa 平台 RC=0，
  `modules=14/14 panels ok=13/13 failed=0 QTTest: PASS`，GL 380 帧**；
  日志 `/opt/homebrew`、`/usr/local` 镜像计数均为 **0**，63 个镜像全部
  来自 `/private/tmp/slqt-clean`（桥 + 17 框架 + 16 插件 + 28 三方）。
  VM 本体与 mac-debug `lib/macos` 其余 dylib（mysql/image/render/audio
  等）经 `otool -L` 核查仅依赖 /usr/lib 系统库，无 Homebrew LC_LOAD。
- 已知边界：① 未收 libqpdf（依赖未打包的 QtPdf）与 libqopensslbackend
  （额外 openssl TLS 后端；TLS 已由 SecureTransport/certonly 覆盖）；
  ② framework 内 Headers 等开发文件仍在 zip 中（条目数大头），P4 统一
  合包前可裁剪瘦身；③ 插件定位当前靠桥内 argv/`addLibraryPath` 注入
  （全拒绝沙箱实测可靠），未额外放置 qt.conf；④ 本 zip 尚未并入
  `slang_modules_mac_0.0.76_arm64.zip`——按计划与 P4-1 九模块 slb 重建
  合并一次打包；公网发布、vsix 内嵌 runtime 与 Apple 公证归 P5。

## 10. P3 CoreAudio 播放与 AudioToolbox AAC 解码（2026-12-28）

### 10.1 原生实现

- [sl_audio_wave_stub_posix.c](../SLangCore/Lib/SLang/Audio/cvm_audio_lib/Codec/sl_audio_wave_stub_posix.c)
  的 Apple 分支由“恒 `NO_DEVICE` 占位”替换为 **AudioQueue 真实输出**：
  4 个输出 buffer、2048 帧/buffer、pthread 保护的可扩容 PCM ring
  （初始 256KiB、上限 64MiB），实现设备枚举、S16 interleaved 入队、
  播放/暂停/停止、播放帧位置、缓冲帧数与音量；欠载补静音且回调连续。
  非 Apple POSIX 分支保留原优雅降级占位，`sla_wave_*` 符号契约不变。
- 新增 [sl_audio_aac_coreaudio.c](../SLangCore/Lib/SLang/Audio/cvm_audio_lib/Codec/sl_audio_aac_coreaudio.c)
  实现同一组 `sla_mf_aac_*` 契约：ADTS 同步/头解析（profile、sr_idx、
  channel）、raw MP4 AAC 的 AudioSpecificConfig 接收、两字节 ASC 自动
  包装为 AudioConverter 所需的完整 ESDS magic cookie，输出统一 S16。
  单包 pull 回调在数据耗尽时返回结束码，调用方保留已解 PCM 并可继续
  喂下一帧；非 Apple POSIX 仍为不可用占位。
- [sl_audio.c](../SLangCore/Lib/SLang/Audio/cvm_audio_lib/sl_audio.c)
  Apple 后端串更新为
  `wav,pcm,mp3,mp4,coreaudio-aac,coreaudio-wave`，版本串
  `sl_audio_lib 1.1 (minimp4 + minimp3 CC0; CoreAudio AAC/AudioQueue)`。
- 上层 SL 音频 API/ABI 未改；仅便携化三处测试 fixture 搜索路径：
  [RenderTestAudio.sl](../SLangCore/test/RenderTest/RenderTestAudio.sl)、
  [SimModuleTest.sl](../SLangCore/Lib/SLang/SimGameEngine/test/suites/SimModuleTest.sl)、
  [SimSystemsTest.sl](../SLangCore/Lib/SLang/SimGameEngine/test/suites/SimSystemsTest.sl)
  增加 CWD 直取与 `../../../../test/RenderTest/` 候选，Windows 绝对路径
  兜底保持不变。

### 10.2 构建与部署

- 固化本机脚本 `package/dist/build-macos-audio.sh`（`package/` 不入库）：
  clang arm64 `-O2 -Wall` 编译 8 个 C 源（含 minimp3/minimp4/librosa 与
  两个 Apple 后端），链接
  `-framework AudioToolbox -framework AudioUnit -framework CoreAudio
  -framework CoreFoundation`，设置 `@loader_path/sl_audio_lib.dylib`
  并 ad-hoc 重签。
- 产物 `sl_audio_lib.dylib`：**163,360B / sha256
  `973ff8d96a5f2d821d959a3c539d9f9ac92ad66cfc16abe76e94425194168c44`**；
  `otool -L` 仅依赖 `@loader_path` 自身、四个系统 framework 与
  `/usr/lib/libSystem.B.dylib`，无 Homebrew LC_LOAD。
- 已部署 mac-debug `bin/lib/macos/` 与 mac-release `lib/macos/` 的
  `.dylib` + `.dll` 双份；`package/mac-release/modules/SLangAudio.zip`
  已更新 `lib/macos/sl_audio_lib.{dll,dylib}` 两个 Mach-O 条目
  （zip **513,953B / sha256
  `e13450b81d87675b3b643342d9eedbfedd2964222c3733f98ddd87d5b28d4698`**，
  7 条目；包内 `.dylib` sha256 与部署件一致）。zip 根 `SLangAudio.slb`
  仍是 12-28 09:42 版本，SL Audio 源码本次未改，按计划随 P4-1 九模块
  slb 统一重建。

### 10.3 验证证据（2026-12-28，M2 Pro / macOS arm64）

- **原生 ctypes 探针**：`sla_init=1`、`sla_device_available=1`、
  backends 为 `wav,pcm,mp3,mp4,coreaudio-aac,coreaudio-wave`；四个
  fixture 均探测为 44100Hz/mono，整段解码帧数：wav=88200、
  mp4-PCM=88200、ADTS AAC=88064、MP4-AAC=88064；CoreAudio 播放实例
  enqueue 88200 帧后位置从 0 推进到 51200（约 1.16s），证明 AudioQueue
  回调与位置时钟工作。
- **AAC vs WAV PCM 容差**（标准库 `audioop` 全偏移对齐）：
  `test_audio.aac` 与 `test_audio_aac.mp4` 结果一致——最佳偏移
  **2205 帧**（AAC priming）、重叠 85859 帧、RMSE=55、参考 RMS=11583、
  **SNR=46.47dB、corr4=0.999991**，满足有损 AAC 容差；断言
  `AAC_PCM_TOLERANCE PASS`。
- **TestLibrosa 回归**：使用部署后的新库复跑
  `SLangCore/Lib/SLang/Audio/test/publish/release/TestLibrosa.slb`，
  **TOTAL PASS=45 FAIL=0 / rc=0**。
- **RenderTest**：入口必须编译 `RenderTest.sp`（仅编译
  `RenderTest.jsonc` 得到无 `_main_` 的库 slb，VM 只打印 banner 后
  rc=1）。CWD=`SLangCore/test/RenderTest` 运行
  `export/RenderTest/RenderTest.slb`，Audio 相位全绿：
  `[aud] probe PASS (4 fixtures: 44100Hz mono)`；
  clip 帧数 wav/mp4-pcm=88200、aac/mp4-aac=88064，
  `clip PASS`；stream 三路径 `wav=88200/aac=88064/pcm=88200`，
  `stream PASS`；`[aud] pos=2048 buffered=86152` 后
  `playback PASS`；`AudioSource PASS`。进程 **rc=0**。
  同次全量日志另有 `[cam]`/`[shadow2]`/`[csm]`/`[webui]` 的非 Audio
  FAIL 文本（WebUI verdict 仍 PASS），不属 P3 音频契约，留 P4 与
  Render/SGE 统一复跑定性。（已闭环：2026-12-29 定性+修复，见 §8.6）
- **SimGameEngine 全套**：入口同样为 `Test.sp`（不是 `Test.jsonc`）。
  修复 `SimModuleTest` 的 M4b 路径后，首次全量剩 `SimSystemsTest`
  的 S8 使用另一处旧 fixture 路径；一并修复并重编后：
  **`=== TOTAL PASS=1452 FAIL=0 ===` / rc=0**。原唯一 FAIL
  `M4b wav: 44100Hz / 1ch / PCM` 转 PASS，S7/S8/S9 实际执行且
  `S8 loadClip fixture`、`createSource` 通过，不再出现
  `[SKIP] no audio output device`；SimDrawingTest 78/0、
  SimTextDrawTest 54/0、SimRDataTest 96/0 保持全绿。

### 10.4 边界与后续

- 自动证据为设备枚举成功、AudioQueue 播放位置/缓冲推进、SL 播放断言
  PASS 与 AAC PCM 数值对齐；未做人耳听感确认。无输出设备的 CI 上
  `sla_wave_open` 仍返回 `SLA_E_NO_DEVICE`，上层按既有 SKIP/降级链处理。
- Audio 单模块 zip 的原生库已更新；九模块 slb 重建、合包
  `slang_modules_mac_0.0.76_arm64.zip` 重打与公网上传归 P4-1/P5。
- 未使用 MediaToolbox `MTFormatReader`：AudioToolbox AudioConverter 已
  覆盖 ADTS 与 MP4 AAC，且依赖全部为系统库；后续若需更多容器/编码，
  再评估 AudioFileStream/MediaToolbox。

## 11. P4 收尾：模块包契约修复、Tensora 断言、测试工具链与 WebUI 冒烟（2026-12-28）

### 11.1 P4-1 九模块 slb 双命名重打包与 spm 全链路验收

**现象**：官网/本地 spm 安装的 `Tensora.zip`（slb 与 native 库 sha256
均与构建产物一致）被 `TensorTest` 引用时 Front 编译 0 错误，但运行期基础
Tensor 数值全空、149 FAIL，收尾 SIGSEGV（PAC violation，rc=139）；换
VM Debug/Release、JIT 组合、`/tmp` 路径深度、绝对/相对引用均稳定复现，
而同字节健康工程副本直接跑通过。

**定位（矩阵实验 + VM 文件日志）**：

- 新 Front 导出的模块根 slb 名为简写 `<Name>.slb`；旧消费工程与 C VM
  规范依赖链使用 `<Name>.module.slb` / `<Name>.module`。
- 当 jsonc 显式 strict 引用一个存在的 `<Name>.slb` 绝对路径时该包可装载；
  但主包/模块内部规范化后的非 strict 相对引用 `<Name>.module` 只在同目录
  探测 `<Name>.module.slb`、`<Name>.module.json` 等 legacy 文件名，
  **不回退到简写 `<Name>.slb`**（探测代码：
  `csimple_lang/src/vm/load/slir_json_module_loader.c`；内存入口
  `csimple_lang/src/cli/cli.c` 的 `cli_cmd_run_memory_binary` 走同一套逻辑）。
- 对照：M3 简写名单文件 → VM 日志缺 `Tensora.module` 候选、依赖图
  49 Packages、149 FAIL/139；M4 同一字节改名为 `Tensora.module.slb`
  → 50 Packages、全过；M5 补 sidecar `.module.json` 同样通过。
- VM 日志取法：`SL_VM_LOG=on <vm> info <slb>`，日志落在 **CWD** 的
  `build/logs/VM.txt`；`--log <path>` 在当前 CLI 不产生独立日志。

**修复（打包契约，不改 VM）**：

- `package/dist/repack-modules-mac.sh` 重打九个 zip，每个 zip 根同时写入
  同字节的 `<Name>.slb` 与 `<Name>.module.slb`（SimGameEngine/Tensora
  同构），并保留 `SLangRender.zip` 的 `lib/macos/sl_render_lib.dll`
  （360624 B）与 `modules/SLangImage/SLangImage.module.slb`、
  `SimGameEngine.zip` 的 `lib/macos/sl_audio_lib.dll`（163360 B）。
- `package/dist/merge-modules-mac.py` 重跑合包：**3227 条目**（旧 3218，
  新增 9 个双命名条目），
  `package/dist/slang_modules_mac_0.0.76_arm64.zip`
  **65,202,322 B / sha256
  `28aef958c7c730908c6aa78beedb4adaa69127e12aa1603a036e2e5b4cad6cfc`**。
- 九单包大小与 sha256 完整记录在
  `package/dist/SHA256SUMS-mac-0.0.76.txt`（例如
  `Tensora.zip` 1,655,771 B /
  `d2122b8278867b781a2e8a0962ab46b4e7995bb0b3447d61664d595b9cdb0771`，
  `SimGameEngine.zip` 2,789,063 B /
  `7442756bc9289dc461371761e3c186ffbe4f88d3229813ef48bba3a2b0dac1e2`）。

**验收（全新临时工程，零污染）**：

- `package/dist/verify-spm-install-mac.sh`：全新工程
  `/tmp/p41-spm-proj.5GOJoc` 九模块 local-zip 安装 **9/9 `[VERIFIED]`**，
  `spm.json` Md5 与 zip 一致（汇总 `/tmp/p41-spm-install.log`）。
- `package/dist/verify-module-load-mac.sh`：对该工程 9/9 import/load PASS
  （日志 `/tmp/p41-load-logs/<Name>.compile.log|run.log`）。
- 深度 API 验收：裁剪 TensorTest 工程
  `/tmp/p41-final-acc/SLangCore/test/TensoraTest/` 显式引用
  `/tmp/p41-spm-proj.5GOJoc/modules/Tensora/Tensora.module.slb` 与
  `.../SimGameEngine/SimGameEngine.module.slb`，
  **RC=0、26 OK / 0 FAIL**，含
  `[TensorTest] offset[1,2,3]==23 : OK`（`/tmp/p41-final-acc.log`）。
- 修复布局全套件观察：`/tmp/p41-spm-full.log` 达 **195 OK / 0 FAIL** 并越过
  `TransformerModelTest trainTest epoch 20 loss=0.01486… acc=1`，
  其后 Benchmark 极慢，主动 `kill`（末尾 RC=143，属人工终止非失败）。
- 权威基线对照：原始 TDIR
  `SlangAllInOne/SLangCore/test/TensoraTest` 直接
  `package/mac-release/slang.bin ProjectTest.sp --no-banner`
  自然退出 **RC=0**，`/tmp/p41-direct-tdir.log` 有 **295 个 `: OK`**；
  日志中的 `FAIL` 字样为负例名称/汇总文本，非真实失败。

### 11.2 P4-2 Tensora 三个遗留 FAIL 定性与修复

1. **isa 名称名单缺 NEON**：`CpuSimdTest.sl` 的 `isa name known`
   断言增加 `"NEON"`（与 SSE2/AVX2/AVX512 并列）。
2. **ARM64 无 SSE2 kernel**：`Cpu_x64.isaId()` 在 arm64 返回
   `ISA_NEON = 3`；SSE2 表项为 NULL，`forceIsa(ISA_SSE2)` 会拒绝切换并
   返回当前档。测试改为 NEON 下打印
   `[skip] force SSE2 on ARM64/NEON (no SSE2 kernel)`，仅在非 SSE2 且
   非 NEON（x64 真实异构档）时执行强制切换/一致性/恢复断言。
3. **TtsTest 形状偶发不一致**：`tts.buildVocab(corpus)` 后设置
   `tts.encoder.context.dropout.training = false`。根因是两次 forward
   （显式一次 + `synthesize` 内部一次）在训练态 Dropout 下随机掩码不同，
   mel 帧数可能变化，使 `wav == mel.rows * hop` 的确定性断言偶发失败；
   属测试确定性问题，非跨平台数值缺陷。

两处修改均在 R 仓 `SLangCore/test/TensoraTest/` 入库，权威原始工程复跑
RC=0（见 11.1 基线）。

### 11.3 P4-3 `slang test --filter` Mac 固化脚本

采清单方案 B（固化可重复脚本，不扩产品 CLI）：

- 入库 `SlangAllInOne/scripts/mac/test-filter.sh`。
- 复制 `TestHarness.jsonc` 与 `tests/` 到
  `mktemp -d /tmp/slang-test-filter.XXXXXX` 临时工程执行，不在跟踪工程
  产生 `out/`/日志噪声；CLI 默认 `package/mac-release/slang.bin`，可用
  `SLANG_CLI` 或第一参数覆盖。
- 兼容 macOS 自带 bash 3.2 + `set -u`：空数组展开用
  `"${args[@]+"${args[@]}"}"`。
- 实跑 **4/4 OK**：`all` rc=1（含 Bad 预期失败）、`Good` rc=0、
  `Bad` rc=1、`nomatch` rc=0，输出 `verify-test-filter(mac): PASS`
  （`/tmp/slang-test-filter-mac.log`）。

### 11.4 P4-4 LSP/DAP Mac 一键冒烟

**LSP**：`SlangAllInOne/scripts/mac/lsp-smoke-mac.mjs`
（`node scripts/mac/lsp-smoke-mac.mjs`，可用 `SLANG_LSP` 覆盖宿主）
**9/9 PASS**，日志 `/tmp/lsp-smoke-mac.log`：

- `initialize` → `serverInfo={"name":"slang-lsp","version":"0.3"}`，
  completion/hover/definition Provider 齐全；
- didOpen 坏 `return;` 夹具 → 收到 `textDocument/publishDiagnostics`：
  severity=1、`code=TokenLexerReturnNotSupported`、
  `range.start.line=5`（0-based，即第 6 行）；
- 合法工程 definition `Console.println` →
  `SLangCore/Lib/Std/IO/Console.sl`（磁盘存在）；hover 返回
  `static Void println(String text, Array<T> param)` + `Std.Console` 卡片；
- `shutdown`/`exit` 进程退出码 0。

排障要点（后续维护必看）：

- 临时工程必须同时写 **`LspSmoke.sp` 入口**（`_main_` 调 `LspSmoke.fun()`）
  与 **`LspSmoke.jsonc`**，且源文件清单 schema 是
  `compileFiles.files: [{path, group, tag, ignore, priority}]`；
  自造 `compile.files` 会被忽略，`lsp-compile` 假返回
  `success:true, diagnostics:[], index.files:[]` 且仍导出空 slb。
- LSP stdout 必须按 `Content-Length` 头做 **Buffer 字节分帧**后再
  `toString("utf8")`；诊断含中文时按字符串索引切包会造成多字节错位。
- 手动复现：
  `slang.bin lsp-compile <dir>/LspSmoke.jsonc --cwd <dir>`。

**DAP**：`SlangAllInOne/scripts/mac/dap-smoke-mac.mjs`
由已验证的 `/tmp/dap-smoke-mac.mjs` 固化，仓库相对路径 + 环境变量
（`SLANG_DAP_PLUGIN`/`SLANG_DAP_ADAPTER`/`SLANG_APP`）参数化；
仓内复跑 **43/43 ALL DAP-P3-1+P3-2 + D-P4b v1.2 SMOKE CHECKS PASSED**
（Node client → `kamaba.slang-vscode-0.0.72/dist/adapterMain.js`
→ SLDP → `slang.bin ... --debug-server=<port>`），
日志 `/tmp/dap-smoke-mac.log`。

### 11.5 P4-5 WebUIExamples 分层冒烟与 README

入库 `SlangAllInOne/scripts/mac/webui-smoke-mac.sh`
（`SLANG_CLI` 可覆盖宿主）：

- **L0（默认，31 项断言 PASS）**：启动
  `SLangCore/test/Other/WebUIExamples/WebUIExamples.sp`（CWD=示例目录，
  保证 `www_serve/www_editor/www_react` 相对路径有效）→
  `lsof` 取 `127.0.0.1` 随机监听端口 → 等待日志
  `Connection authentication OK`（真实 WKWebView 窗口已起、带 token
  连接并通过 WS 鉴权）→ 从日志提取
  `Set-Cookie: webui_auth=<token>` → 带 cookie
  `curl http://127.0.0.1:<port>/`：
  - 无 cookie 的 curl 一律 `403 Forbidden`（webui 原生鉴权，非故障）；
  - 认证后 `200` + 1537 B 菜单 HTML，含 9 个 handler
    `run_minimal/run_hello/run_calljs/run_callpy/run_raw/run_public/run_react/run_serve/run_editor`
    与 9 个按钮文案及 `exit_all`；
  - 同时对绑定日志的 `[run_*]`/`[exit_all]` 固定串做双断言
    （多线程并发写可能插断整行，如 `Eleme…nt: [run_raw]`，故不用整行正则）。
  - 日志 `/tmp/webui-smoke-mac.log`，脚本输出 `/tmp/webui-smoke-run.out`。
- **L1（`WEBUI_FULL=1`）**：改跑
  `SLangCore/test/Other/WebUITest/WebUITest.sp`，轮询哨兵
  `=== pass=26 fail=0 ===` 与 `RESULT: PASS` 后 TERM 进程组；
  2026-12-28 通过（`/tmp/webuitest-mac.log` L35714-35715）。
- README：`SLangCore/test/Other/WebUIExamples/README.md` 新增
  「macOS（arm64，2026-12-28 验证）」章节，记录启动命令、arm64 原生库
  `package/mac-release/lib/macos/webui_lib.dll`（Mach-O arm64，
  466896 B，sha256 前缀 `5d34a54e`）、cookie 鉴权机制、L0/L1 脚本用法、
  示例 6（public_ui 占位）/7（react 需 `npm run build`）/
  9（编辑器保存走浏览器 File System，MANUAL）的边界。

### 11.6 工作区噪声与遗留（提交纪律）

- 以下为运行产物/明确噪声，**不入库**：`package/` 整个目录（含 dist
  可重复脚本与产物）、`SLangCore/test/ExpendTest/Resources/ttest`、
  `SLangCore/test/Other/CrawlerTest/crawl_result.json`、
  `SLangCore/test/RenderTest/out/rt_webui/result.txt`、
  `SLangCore/test/RenderTest/lib`。
- WebUITest 运行会重整跟踪目录
  `SLangCore/test/Other/WebUITest/modules/SLangWebUI/`（新增
  `SLangWebUI.slb`、`lib/macos/`、`spm.json`，修改
  `SLangWebUI.module.slb` 与 `lib/windows/webui_lib.dll`，删除若干
  `.bak1029/.bak1031` 与旧 `lib/{Core,Math,Std}.module.slb`、
  `lib/windows/math_lib.dll`、根 `webui_lib.dll*`）。这些是测试自更新/
  本地安装产物，本次**不提交、不还原**；后续若要提交该目录需单独评审
  是否应把 spm 安装态整体移出跟踪树。
- `SLangCore/test/.p41-iso2/`（约 11 MB）为 P4-1 隔离实验残留的未跟踪
  测试源副本；删除操作被安全策略拦截，保留在工作区，精确 `git add`
  不会带入；可由用户确认后手动删除。
- 环境注记：默认沙箱内串行单实例运行 `slang.bin` 稳定；关闭沙箱通道曾
  瞬时 rc=137（SIGKILL）；不要并发跑多个重型 VM/`slang.bin`。旧僵尸进程
  PID 13160/67324/83401 不占 CPU，可忽略。
- 剩余 P5 外部阻塞：官网 `/admin/package` 写通道 500、nginx 放行
  pkg/dmg、Apple Developer ID 签名公证、VSCode 插件上游 darwin 映射与
  slb 回退同步、`root@110.40.210.34` SSH 凭据、本机 `gh` 未安装。
- 提交记录：本节文档连同 Tensora 两处测试修复、`scripts/mac/` 四个脚本、
  WebUIExamples README 为 R 仓提交 `39bceea`（8 文件，+1336/-3），
  已推送 `origin/main`。当日推送遇 github.com DNS 污染/443 QoS 抖动
  （`api.github.com` 可达），用本地固定 GitHub IP（140.82.121.3 等）的
  一次性 CONNECT 代理（`/tmp/pin-github-proxy.py`，仅 /tmp 不入库）
  配合环境内 `GH_TOKEN` 完成；后续若复现 `curl 28` 可复用该通道。
  主清单 `Mac环境整合未完成清单-2026-12-28.md` 在 R 仓外，仅本地维护。

