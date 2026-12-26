using System.Diagnostics;
using System.Text;
using System.Text.Json;
using SimpleLanguage.ExportLanguage;
using SimpleLanguage.Project;
using SlangAllInOne.Backend;
using SlangAllInOne.FrontEnd;

namespace SlangAllInOne.Publish;

/// <summary>
/// slang publish：工程级发布命令（类比 dotnet publish），配置源 = jsonc
/// 顶层 "publish" 段（ProjectConfig.PublishSection，Front 解析承载），
/// CLI 旗标可覆盖。产物两形态（md/project/publish-guide.md）：
///
///  - slb：&lt;Module&gt;.module.slb 模块包，`slang run &lt;path&gt;.slb` 启动；
///  - exe：&lt;Module&gt;.exe 应用（载荷附着式）= csimple_lang.exe 副本 +
///    尾部附着的 SLB 载荷（"SLVMAPP1" trailer，C VM main() 自检执行，
///    cli_app_payload.h）。
///
/// 发布目录（布局规则 2026-10-22 定稿）：&lt;outputDir&gt;\&lt;debug|release&gt;\
/// 两型并存（配置子目录每次发布清空重建，publish 根保留其它配置）；子目录内：
/// exe + slb + lib\ + plugins\——lib\ 平铺平台无关的 *.module.slb，原生库按
/// 平台细分落 lib\&lt;windows|linux|macos|android|ios&gt;\（.dll/.so/.dylib/.a），
/// 一个发布目录可承载多平台运行体，运行时按当前平台查找连接库
/// （C VM sl_platform_dir_name / sl_preload_associated_dlls / FFI 候选链，
/// 平铺 lib\ 为兼容位）。
///
/// 流程：Front 编译（--format binary+json，R15：slb 主产物 + json 调试
/// 副本，json 不进发布产物）→ 按 mode 组装发布目录（清空重建）。
/// </summary>
internal static class PublishCommand
{
    /// <summary>与 C 侧 cli_app_payload.h 的 SLVM_APP_PAYLOAD_MAGIC 一致。</summary>
    private static readonly byte[] AppPayloadMagic = Encoding.ASCII.GetBytes("SLVMAPP1");

    public sealed class Options
    {
        public string ProjectPath = "";
        /// <summary>CLI --mode 覆盖（exe|slb|both；"" = jsonc/缺省 both）。</summary>
        public string Mode = "";
        /// <summary>CLI --dest 覆盖（"" = jsonc publish.outputDir，相对 jsonc 目录）。</summary>
        public string DestPath = "";
        /// <summary>CLI --cvm 覆盖（"" = jsonc publish.config，缺省 Release）。</summary>
        public string CvmConfig = "";
        /// <summary>CLI --no-libs 覆盖（null = 走 jsonc includeLibs）。</summary>
        public bool? IncludeLibs = null;
        /// <summary>CLI --gui 覆盖（null = 走 jsonc publish.gui；--gui 仅强制开）。</summary>
        public bool? Gui = null;
        public int OptimizeLevel = -1;
    }

    public static int Run(Options opts)
    {
        string? repoRoot = Program.GetRepoRoot();

        /* Step 1: Front 编译（磁盘导出，R15 binary+json；json 副本留在
         * 工程 export 目录作调试对照，不进发布产物）。 */
        var result = FrontendService.Compile(opts.ProjectPath, EExportMode.OutputDir,
            opts.OptimizeLevel, "binary+json");
        if (!result.Success || result.ModuleSlbPath == null)
        {
            return 1;
        }

        /* Step 2: 读取 jsonc publish 段（Front 已在进程内解析）。 */
        var pub = ProjectManager.config?.Publish ?? new ProjectConfig.PublishSection();
        string? mode = NormalizeMode(string.IsNullOrWhiteSpace(opts.Mode) ? pub.Mode : opts.Mode);
        if (mode == null)
        {
            Console.WriteLine($"Unknown publish mode: '{(string.IsNullOrWhiteSpace(opts.Mode) ? pub.Mode : opts.Mode)}' (expected exe|slb|both)");
            return 1;
        }
        string cvmConfig = string.IsNullOrWhiteSpace(opts.CvmConfig) ? pub.Config : opts.CvmConfig;
        if (!string.Equals(cvmConfig, "Debug", StringComparison.OrdinalIgnoreCase)
            && !string.Equals(cvmConfig, "Release", StringComparison.OrdinalIgnoreCase))
        {
            Console.WriteLine($"Unknown publish config: '{cvmConfig}' (expected Debug|Release)");
            return 1;
        }

        /* Step 2b: 纯模块判定（jsonc "export"."executable"，缺省 true = 应用
         * 工程）。false = 纯模块（类似 DLL，供消费方 references 引用，非可
         * 运行应用，如 SLangCore\Lib\SLang\* 全家族）——publish 恒不产 exe：
         * mode exe/both 自动降级 slb（CLI --mode 也不豁免——工程形态声明
         * 优先于发布形态请求；publish-guide.md §2.1）。 */
        bool exportExecutable = ProjectManager.config?.Export?.Executable ?? true;
        if (!exportExecutable && mode != "slb")
        {
            Console.WriteLine("[info] export.executable=false: pure module (dll-like) - executable artifacts skipped, publishing slb only");
            mode = "slb";
        }
        bool includeLibs = opts.IncludeLibs ?? pub.IncludeLibs;
        bool gui = opts.Gui ?? pub.Gui;
        /* Console 三态（publish.console）：未配置(null) = 沿用 gui 既有行为；
         * 显式 true/false 覆盖 gui 对 PE 子系统的决定（true 保 Console 子系统
         * 双击弹窗 / false 打 GUI 补丁不弹）。从 linux shell / windows cmd 启动
         * 不受影响——子系统只决定进程创建时是否自动分配控制台，已有终端时
         * Console 继承父控制台 / GUI 由 C VM AttachConsole 挂回，原行为一致
         * （publish-guide.md §5.2）。 */
        bool? console = pub.Console;
        /* CLI --gui 仍是最高优先级的「强制无 cmd 窗口」覆盖（§3），
         * 其后才是显式 console，最后回落 gui。 */
        bool windowsSubsystem = opts.Gui == true ? true : (console.HasValue ? !console.Value : gui);

        /* Step 3: 发布目录（jsonc 目录 = sp 所在目录；清空重建避免陈旧文件）。
         * 注意 ProjectManager.projectPath 语义 = 工程目录（ProjectCompile.
         * LoadProject L47），不是 .sp 文件路径——这里做双形态防御。 */
        string projectPathRaw = ProjectManager.projectPath;
        string projectDir = (projectPathRaw.EndsWith(".sp", StringComparison.OrdinalIgnoreCase)
            ? Path.GetDirectoryName(Path.GetFullPath(projectPathRaw))
            : Path.GetFullPath(projectPathRaw))
            ?? Environment.CurrentDirectory;
        string publishDir = string.IsNullOrWhiteSpace(opts.DestPath)
            ? Path.GetFullPath(Path.IsPathRooted(pub.OutputDir) ? pub.OutputDir : Path.Combine(projectDir, pub.OutputDir))
            : Path.GetFullPath(opts.DestPath);

        /* 配置子目录（2026-10-22 发布规则）：publish 根下分 debug\ / release\
         * 两型并存——同一工程可同时保有 Debug（可调试）/ Release（发布）两套
         * 产物；仅本配置子目录清空重建，publish 根与另一配置不动。 */
        publishDir = Path.Combine(publishDir, cvmConfig.ToLowerInvariant());

        string moduleName = ResolveModuleName();

        if (Directory.Exists(publishDir))
        {
            Directory.Delete(publishDir, recursive: true);
        }
        Directory.CreateDirectory(publishDir);

        Console.WriteLine($"=== slang publish (mode: {mode}, config: {cvmConfig.ToLowerInvariant()}) ===");
        Console.WriteLine($"Project:  {opts.ProjectPath}");
        Console.WriteLine($"Module:   {moduleName}");
        Console.WriteLine($"Output:   {publishDir}");

        int failures = 0;

        /* Step 4: slb 产物（`slang run <path>.slb` 启动）。 */
        if (mode == "slb" || mode == "both")
        {
            // 2026-11-25 命名简化：发布产物 <Module>.slb（读取侧仍兼容旧名）。
            string destSlb = Path.Combine(publishDir, moduleName + ".slb");
            File.Copy(result.ModuleSlbPath, destSlb, overwrite: true);
            Console.WriteLine($"[OK]  slb:  {moduleName}.slb  (start: slang run \"{destSlb}\")");
        }

        /* Step 4b: 主模块原生依赖 stage（2026-11-27 纯模块实录修复）：
         * Audio publish 后只剩孤 slb，拷进消费工程 FFI 预载 sl_audio_lib.dll
         * 全线报错——vmDlls 产物 dll / dllImports 第三方 dll 必须随包自洽
         * （"类似 DLL 的库模块"语义：拷走即用）。对所有 mode 生效：exe
         * 应用自产 vmDlls 此前同样缺件（引用 stage 只覆盖"被引用的"模块，
         * 主模块自身恒缺），见 StageMainModuleNatives。module.json 调试
         * 副本不进发布包（2026-11-27 定稿：C VM 装载 slb 优先，json 冗余
         * 且巨型——Audio 实录 13.9MB）。 */
        StageMainModuleNatives(result.ExportDir, publishDir, projectDir);

        /* Step 5: 可执行产物（载荷附着式应用）。export.executable=false（纯模块，
         * 类似 DLL）已在 Step 2b 降级 slb，恒不进本步。当前宿主系统产出对应目标：
         * Windows &lt;M&gt;.exe、Linux/macOS 无扩展名 &lt;M&gt;，均附着同一份 SLB；
         * C 侧 cli_app_payload.c 使用 Win32 / /proc/self/exe /
         * _NSGetExecutablePath 自检。 */
        if (mode == "exe" || mode == "both")
        {
            if (OperatingSystem.IsMacOS())
            {
                failures += PublishMacApp(repoRoot, cvmConfig, moduleName,
                    result.ModuleSlbPath, publishDir);
            }
            else
            {
            /* 5a. Windows 应用 exe（csimple_lang.exe 模板）。 */
            string? cvmExe = LocateCvmExe(repoRoot, cvmConfig);
            if (cvmExe == null)
            {
                Console.WriteLine("[FAIL] csimple_lang.exe not found (neither <app dir>\\bin\\ nor a csimple_lang build tree).");
                Console.WriteLine("       Build the C VM first: powershell scripts\\build-vm-win.ps1 -Config " + cvmConfig);
                failures++;
            }
            else
            {
                string appExe = Path.Combine(publishDir, moduleName + ".exe");
                AttachPayload(cvmExe, appExe, File.ReadAllBytes(result.ModuleSlbPath));
                Console.WriteLine($"[OK]  exe:  {moduleName}.exe  (template: {Path.GetFileName(Path.GetDirectoryName(cvmExe))}\\{Path.GetFileName(cvmExe)}, payload attached)");
                if (windowsSubsystem)
                {
                    PatchSubsystemWindows(appExe);
                    string reason = opts.Gui == true ? "--gui" : (console.HasValue ? "console=false" : "gui");
                    Console.WriteLine($"[OK]  {reason}:  PE subsystem Console -> Windows (no cmd window on double-click; see publish-guide.md §5.1)");
                }
                else if (console == true)
                {
                    Console.WriteLine("[OK]  console=true:  keep PE subsystem Console (cmd window on double-click; shell/cmd launch unchanged)");
                }

                /* C VM exe 唯一动态依赖（delay-load）：按布局规则落
                 * lib\<平台>\（2026-10-22 平台细分）——运行期 exe 经
                 * sl_preload_associated_dlls 按 <exe>\lib\<平台>\ 预装载
                 * 绑定（平铺 lib\ 为兼容位）。 */
                string? sqlite = FindSqlite3Dll(cvmExe);
                if (sqlite != null)
                {
                    string destPlat = Path.Combine(publishDir, "lib", HostPlatformDir());
                    Directory.CreateDirectory(destPlat);
                    File.Copy(sqlite, Path.Combine(destPlat, "sqlite3.dll"), overwrite: true);
                    Console.WriteLine($"[OK]  lib:  {HostPlatformDir()}\\sqlite3.dll  (from {Path.GetRelativePath(AppContext.BaseDirectory, sqlite)})");
                }
                else
                {
                    Console.WriteLine("[WARN] sqlite3.dll not found near the C VM exe; the published app needs it at runtime.");
                }
            }

            /* 5b. Linux 应用可执行文件（build\{config}Linux\bin\csimple_lang 模板，
             * unix 无扩展名形态）。与 Windows exe 同目录平铺——共享 lib\*.slb /
             * modules\ 等相对 base_dir 的装载布局。PE/gui 补丁不适用（非 PE 文件）；
             * Linux VM 动态依赖（系统 libsqlite3.so.0 等）由目标机系统解析
             * （全自洽携带见 release-slang 包流程，publish 不重复预置）。 */
            string? cvmLinux = LocateCvmLinuxExe(repoRoot, cvmConfig);
            if (cvmLinux == null)
            {
                Console.WriteLine($"[FAIL] Linux C VM binary not found (csimple_lang\\build\\{cvmConfig}Linux\\bin\\csimple_lang; the other config tree is probed too).");
                Console.WriteLine("       Build it first (WSL): powershell scripts\\build-vm-linux.ps1 -Config " + cvmConfig);
                failures++;
            }
            else
            {
                string appLinux = Path.Combine(publishDir, moduleName);
                AttachPayload(cvmLinux, appLinux, File.ReadAllBytes(result.ModuleSlbPath));
                Console.WriteLine($"[OK]  linux: {moduleName}  (template: {Path.GetFileName(Path.GetDirectoryName(Path.GetDirectoryName(cvmLinux)))}\\bin\\csimple_lang, payload attached)");
            }
            }

            /* 官方标准库 lib\（引用 Core/Std/Math 时必须；应用 exe 运行时按
             * <exe>\lib 官方直查解析引用——双平台 exe 共享同一 lib\ 平铺）。 */
            if (includeLibs)
            {
                failures += CopyLibs(repoRoot, publishDir, pub.Libs);
            }
        }

        /* Step 6: 引用模块 stage（2026-10-22 发布规则）：主模块的
         * moduleReferences 里非系统库引用（如 ExpendTest -> SLangServer）
         * 原样相对路径在发布目录必然错位——装载期静默跳过会让引用方
         * 全线失效（ServerP1Test 实录）。按 CSimpleVMTest 同款把导出
         * 产物 stage 进发布目录，C VM 装载器回退链 <pkg>\<name>.module.json
         * basename 直查即命中（slb 优先重定向）。
         * module.json 不可用时（Release FrontEnd 淘汰 json 副本，2026-11-19）
         * 内部回落 jsonc references——不再以 json 产物存在为前置条件。 */
        StageReferencedModules(result.ModuleJsonPath, publishDir, repoRoot, projectDir);

        /* Step 7: 插件产物（Front 导出已按 plugin\<id>\ 布局落到模块
         * export 目录；整目录拷贝，应用 exe 相对自身目录解析）。 */
        if (!string.IsNullOrEmpty(result.ExportDir))
        {
            string pluginsSrc = Path.Combine(result.ExportDir, "plugin");
            if (Directory.Exists(pluginsSrc) && Directory.EnumerateFileSystemEntries(pluginsSrc).Any())
            {
                CopyDirectory(pluginsSrc, Path.Combine(publishDir, "plugin"));
                Console.WriteLine("[OK]  plugin:   copied from module export (plugin\\)");
            }
        }

        /* Step 7b: 字符串直给 lib 插件的 cvm 运行位 stage（2026-11-02 规则）。
         * lib 对象插件 Front 导出期已按 plugin\<id>\<平台>\ 落到 export
         * 目录（Step 7 随包）；字符串直给插件 dev 期原位装载（相对路径指向
         * 仓库 plugin\ 树）——发布目录里必然错位，需把 cvm 运行位搬进发布包，
         * C VM 装载回退链 <pkg>\plugin\<id>\<平台>\ 兜底命中。只带 cvm 部分
         * （package\<平台>\ 整树：cvm 主库 + 同目录解析的运行期依赖 BCL/jvm
         * 等），剥 package\ 层平铺为 plugin\<id>\<平台>\（PackPlugins 同形）；
         * frontend 承载（plugin.jsonc frontendNative.lib，仅 Front 编译期
         * @tag 路由用）不进发布包。普通 `slang app.jsonc`（dev）不经此路径
         * ——slang.exe 入口按仓库 plugin\ 树原位解析，行为不变。 */
        StageStringLibPlugins(projectDir, publishDir);

        /* Step 8: 工程 modules\ 整目录拷贝（2026-10-29 spm 规则）：工程
         * 经 slang spm install 装的包（modules\<名>\<名>.module.slb|json）
         * 随发布包携带，C VM 装载器 ④ 回退链 <dir>/modules 直查命中
         * （Front 导出的引用相对路径也按同布局解析）。 */
        {
            string modulesSrc = Path.Combine(projectDir, "modules");
            if (Directory.Exists(modulesSrc) && Directory.EnumerateFileSystemEntries(modulesSrc).Any())
            {
                CopyDirectory(modulesSrc, Path.Combine(publishDir, "modules"));
                Console.WriteLine("[OK]  modules:  copied from project (modules\\)");
            }
        }

        /* Step 8b: Qt 运行库部署（jsonc "qtRuntime" 段，2026-11-03）：把
         * Qt SDK 的模块 dll 与插件分类复制进发布包自身运行目录（缺省
         * modules\SLangQT\，slang_qt.dll 同位槽，FFI 装载用
         * LOAD_WITH_ALTERED_SEARCH_PATH 依赖从该目录解析）——发布版不再
         * 引用系统 Qt 安装。qt.conf（exe 同位）重定向插件搜索并抑制
         * 编译期烘焙的 SDK 前缀（双保险：后端另有 dll 同位 addLibraryPath）。
         * qtRuntime.enabled=true 时缺 SDK / 缺模块按 FAIL 处理（发布必须
         * 自洽可移植，静默降级成引用系统装位即违背本规则）。 */
        failures += DeployQtRuntime(publishDir);

        if (failures == 0)
        {
            Console.WriteLine($"Publish completed -> {publishDir}");
            return 0;
        }
        Console.WriteLine($"Publish finished with {failures} failure(s).");
        return 1;
    }

    // ==== helpers ====

    /// <summary>mode 归一（大小写不敏感）；非法值返回 null（调用方报错）。</summary>
    static string? NormalizeMode(string raw)
    {
        return raw?.Trim().ToLowerInvariant() switch
        {
            "exe" => "exe",
            "slb" => "slb",
            "both" or "" => "both",
            _ => null,
        };
    }

    /// <summary>产物命名：export.moduleName &gt; project.name &gt; sp 文件名。</summary>
    static string ResolveModuleName()
    {
        var cfg = ProjectManager.config;
        string name = cfg?.Export?.ModuleName ?? string.Empty;
        if (string.IsNullOrWhiteSpace(name))
        {
            name = cfg?.Project?.Name ?? string.Empty;
        }
        if (string.IsNullOrWhiteSpace(name))
        {
            name = Path.GetFileNameWithoutExtension(ProjectManager.projectPath);
        }
        return name;
    }

    /// <summary>定位 C VM exe 模板：发布包布局（&lt;app dir&gt;\bin\csimple_lang.exe，
    /// PackCvmRuntime 携带）优先，dev 树（build\{config}\bin，配置不中回落
    /// 另一配置）次之。</summary>
    static string? LocateCvmExe(string? repoRoot, string config)
    {
        string packaged = Path.Combine(AppContext.BaseDirectory, "bin", "csimple_lang.exe");
        if (File.Exists(packaged))
        {
            return packaged;
        }
        if (repoRoot == null)
        {
            return null;
        }

        var candidates = string.Equals(config, "Release", StringComparison.OrdinalIgnoreCase)
            ? new[] { "Release", "Debug" }
            : new[] { "Debug", "Release" };
        foreach (var cfg in candidates)
        {
            string exe = Path.GetFullPath(Path.Combine(repoRoot, "csimple_lang", "build", cfg, "bin", "csimple_lang.exe"));
            if (File.Exists(exe))
            {
                return exe;
            }
        }
        return null;
    }

    /// <summary>定位 C VM Linux 二进制模板（2026-11-27 双平台 exe 定稿）：
    /// dev 树 build\{config}Linux\bin\csimple_lang（WSL clang 构建，配置不中
    /// 回落另一配置树，与 LocateCvmExe 同款回退）。发布包布局不携带 Linux
    /// 宿主位（win 包/linux 包各自独立），故只查 dev 树。</summary>
    static string? LocateCvmLinuxExe(string? repoRoot, string config)
    {
        if (repoRoot == null)
        {
            return null;
        }

        var candidates = string.Equals(config, "Release", StringComparison.OrdinalIgnoreCase)
            ? new[] { "ReleaseLinux", "DebugLinux" }
            : new[] { "DebugLinux", "ReleaseLinux" };
        foreach (var cfg in candidates)
        {
            string exe = Path.GetFullPath(Path.Combine(repoRoot, "csimple_lang", "build", cfg, "bin", "csimple_lang"));
            if (File.Exists(exe))
            {
                return exe;
            }
        }
        return null;
    }

    /// <summary>定位 macOS C VM 模板：宿主包布局 bin/csimple_lang 优先，
    /// 随后查本机 CMake Release/Debug 树和 SlangAllInOne/package/mac-* 包。</summary>
    static string? LocateCvmMacExe(string? repoRoot, string config)
    {
        string packaged = Path.Combine(AppContext.BaseDirectory, "bin", "csimple_lang");
        if (File.Exists(packaged))
        {
            return packaged;
        }
        if (repoRoot == null)
        {
            return null;
        }

        var buildConfigs = string.Equals(config, "Release", StringComparison.OrdinalIgnoreCase)
            ? new[] { "Release", "ReleaseMac", "Debug", "DebugMac" }
            : new[] { "Debug", "DebugMac", "Release", "ReleaseMac" };
        foreach (var cfg in buildConfigs)
        {
            string exe = Path.GetFullPath(Path.Combine(
                repoRoot, "csimple_lang", "build", cfg, "bin", "csimple_lang"));
            if (File.Exists(exe))
            {
                return exe;
            }
        }

        var packageConfigs = string.Equals(config, "Release", StringComparison.OrdinalIgnoreCase)
            ? new[] { "mac-release", "mac-debug" }
            : new[] { "mac-debug", "mac-release" };
        foreach (var pkg in packageConfigs)
        {
            string exe = Path.GetFullPath(Path.Combine(
                repoRoot, "SlangAllInOne", "package", pkg, "bin", "csimple_lang"));
            if (File.Exists(exe))
            {
                return exe;
            }
        }
        return null;
    }

    /// <summary>生成 macOS 无扩展名可执行应用。Mach-O 追加 payload 后原有
    /// 链接签名会失效；用 --no-strict 重新 ad-hoc 签名，codesign 可能把签名
    /// 放在 payload trailer 之后，C 端会在尾部窗口反向查找 trailer。</summary>
    static int PublishMacApp(string? repoRoot, string cvmConfig, string moduleName,
        string moduleSlbPath, string publishDir)
    {
        string? cvmMac = LocateCvmMacExe(repoRoot, cvmConfig);
        if (cvmMac == null)
        {
            Console.WriteLine("[FAIL] macOS C VM binary not found (csimple_lang/build/Release/bin/csimple_lang or SlangAllInOne/package/mac-release/bin/csimple_lang).");
            Console.WriteLine("       Build it first: cmake -S csimple_lang -B csimple_lang/build/Release -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_COMPILER=clang && ninja -C csimple_lang/build/Release");
            return 1;
        }

        string appPath = Path.Combine(publishDir, moduleName);
        File.Copy(cvmMac, appPath, overwrite: true);
        if (!OperatingSystem.IsWindows())
        {
            File.SetUnixFileMode(appPath,
                UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute |
                UnixFileMode.GroupRead | UnixFileMode.GroupExecute |
                UnixFileMode.OtherRead | UnixFileMode.OtherExecute);
        }

        RemoveMacSignature(appPath);
        AppendPayload(appPath, File.ReadAllBytes(moduleSlbPath));
        bool signed = TryAdHocSignMacApp(appPath);
        Console.WriteLine(signed
            ? $"[OK]  mac:   {moduleName}  (template: {Path.GetRelativePath(repoRoot ?? AppContext.BaseDirectory, cvmMac)}, payload attached, ad-hoc signed)"
            : $"[WARN] mac:   {moduleName}  (payload attached; ad-hoc codesign failed, using template signature)");
        return 0;
    }

    static void RemoveMacSignature(string appPath)
    {
        try
        {
            RunCodesign(["--remove-signature", appPath]);
        }
        catch
        {
            // 模板本来未签名时可忽略；后续签名失败会给出警告。
        }
    }

    static bool TryAdHocSignMacApp(string appPath)
    {
        try
        {
            /* payload 位于 Mach-O 正常文件结构之外，普通严格签名会拒绝；
             * --no-strict 仍生成可由本机内核加载的 ad-hoc 签名。 */
            int exitCode = RunCodesign([
                "--force", "--sign", "-", "--timestamp=none", "--no-strict", appPath
            ]);
            return exitCode == 0;
        }
        catch (Exception ex)
        {
            Console.WriteLine($"[WARN] codesign: {ex.Message}");
            return false;
        }
    }

    static int RunCodesign(IEnumerable<string> arguments)
    {
        var psi = new ProcessStartInfo("/usr/bin/codesign")
        {
            UseShellExecute = false,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
        };
        foreach (string argument in arguments)
        {
            psi.ArgumentList.Add(argument);
        }

        using var process = Process.Start(psi);
        if (process == null)
        {
            return -1;
        }
        string error = process.StandardError.ReadToEnd();
        process.StandardOutput.ReadToEnd();
        process.WaitForExit();
        if (process.ExitCode != 0 && !string.IsNullOrWhiteSpace(error))
        {
            Console.WriteLine($"[WARN] codesign: {error.Trim()}");
        }
        return process.ExitCode;
    }

    /// <summary>sqlite3.dll 来源探测链（与 C 侧 sl_preload_associated_dlls
    /// 探测序镜像，2026-10-30）：① VM exe 同目录（dev 树 post-build 副本位）
    /// ② <pkg>\lib\&lt;平台&gt;\（发布包布局：exe 在 bin\，lib\ 在包根）
    /// ③ <pkg>\lib\ 平铺兼容位。</summary>
    static string? FindSqlite3Dll(string cvmExe)
    {
        string? binDir = Path.GetDirectoryName(cvmExe);
        if (binDir == null)
        {
            return null;
        }
        string plat = HostPlatformDir();
        string[] candidates =
        {
            Path.Combine(binDir, "sqlite3.dll"),
            Path.Combine(binDir, "..", "lib", plat, "sqlite3.dll"),
            Path.Combine(binDir, "..", "lib", "sqlite3.dll"),
        };
        return candidates.FirstOrDefault(File.Exists);
    }

    /// <summary>载荷附着：csimple_lang 副本 + SLB 字节 + u64 小端长度 +
    /// "SLVMAPP1" magic（与 C 侧 cli_app_payload.c 的 trailer 解析逐字节镜像）。</summary>
    static void AttachPayload(string templateExe, string destExe, byte[] slbBytes)
    {
        File.Copy(templateExe, destExe, overwrite: true);
        if (!OperatingSystem.IsWindows())
        {
            File.SetUnixFileMode(destExe,
                UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute |
                UnixFileMode.GroupRead | UnixFileMode.GroupExecute |
                UnixFileMode.OtherRead | UnixFileMode.OtherExecute);
        }
        AppendPayload(destExe, slbBytes);
    }

    /// <summary>向已就绪的可执行文件尾部追加 SLB trailer。macOS 追加后需用
    /// codesign --no-strict 重签；签名可能位于 trailer 之后，由 C 端回扫定位。</summary>
    static void AppendPayload(string appExe, byte[] slbBytes)
    {
        using var output = new FileStream(appExe, FileMode.Append, FileAccess.Write);
        output.Write(slbBytes, 0, slbBytes.Length);
        output.Write(BitConverter.GetBytes((ulong)slbBytes.Length), 0, 8);
        output.Write(AppPayloadMagic, 0, AppPayloadMagic.Length);
    }

    /// <summary>publish gui:true：把应用 exe 的 PE Subsystem 字段从
    /// Console(IMAGE_SUBSYSTEM_WINDOWS_CUI=3) 补丁为 Windows(GUI=2)——发布时
    /// 一次写入，C VM 模板不动。入口 RVA 不变：Windows 加载器只跳
    /// AddressOfEntryPoint（_mainCRTStartup→main），子系统字段只决定进程创建
    /// 时是否自动分配控制台——双击/启动即无 cmd 窗口。C 侧 app 模式配套见
    /// cli_app_payload.c（无控制台跳过收尾 pause；从终端启动 AttachConsole
    /// 挂回父控制台看日志）。非 3（已 GUI / 异常值）不动。</summary>
    static void PatchSubsystemWindows(string exePath)
    {
        using var fs = new FileStream(exePath, FileMode.Open, FileAccess.ReadWrite);
        using var br = new BinaryReader(fs);
        /* DOS header e_lfanew @0x3C -> PE 头；Subsystem @PE+0x5C（u16 LE） */
        fs.Seek(0x3C, SeekOrigin.Begin);
        int peOff = br.ReadInt32();
        if (peOff <= 0 || peOff + 0x5C + 2 > fs.Length)
        {
            return;
        }
        fs.Seek(peOff + 0x5C, SeekOrigin.Begin);
        if (br.ReadUInt16() != 3)
        {
            return;
        }
        fs.Seek(peOff + 0x5C, SeekOrigin.Begin); /* ReadUInt16 已前移 2 字节，写回前重定位 */
        fs.WriteByte(2);
    }

    /// <summary>拷官方标准库到 &lt;publish&gt;\lib\（slb 平铺）+ 原生库到
    /// lib\&lt;平台&gt;\（2026-10-22 平台细分）。模块产物来源链：
    /// ① 包布局 &lt;app dir&gt;\lib\&lt;n&gt;.module.slb（官方库直查目录）
    /// ② dev 树 SlangAllInOne\out\export\&lt;n&gt;\&lt;n&gt;.module.slb。
    /// libs 空 = Core/Std/Math 全量；含 Math 附带 math_lib.dll（平台位）。
    /// 返回失败计数（缺产物告警不中断——工程可能不引用该库）。</summary>
    static int CopyLibs(string? repoRoot, string publishDir, List<string> libs)
    {
        var names = (libs != null && libs.Count > 0)
            ? libs.Where(n => !string.IsNullOrWhiteSpace(n)).Select(n => n.Trim()).ToArray()
            : new[] { "Core", "Std", "Math" };

        string destLib = Path.Combine(publishDir, "lib");
        int missing = 0;

        foreach (var name in names)
        {
            string? src = FindModuleArtifact(repoRoot, name);
            if (src == null)
            {
                Console.WriteLine($"[WARN] lib: module '{name}' not found (skipped; build/pack it if the app references it)");
                missing++;
                continue;
            }

            Directory.CreateDirectory(destLib);
            File.Copy(src, Path.Combine(destLib, name + ".slb"), overwrite: true);
            Console.WriteLine($"[OK]  lib:  {name}.slb");

            if (string.Equals(name, "Math", StringComparison.OrdinalIgnoreCase))
            {
                string? mathDll = FindMathNativeDll(repoRoot);
                if (mathDll != null)
                {
                    string destPlat = Path.Combine(destLib, HostPlatformDir());
                    Directory.CreateDirectory(destPlat);
                    File.Copy(mathDll, Path.Combine(destPlat, "math_lib.dll"), overwrite: true);
                    Console.WriteLine($"[OK]  lib:  {HostPlatformDir()}\\math_lib.dll");
                }
                else
                {
                    Console.WriteLine("[WARN] lib: math_lib.dll not found (needed when the app uses Math native functions)");
                }
            }
        }
        return 0;
    }

    /// <summary>宿主平台目录名（布局规则 2026-10-22 平台细分）：原生库按平台
    /// 分目录落 lib\&lt;平台&gt;\，与 C VM sl_platform_dir_name 同名约定
    /// （windows / linux / macos / android / ios）。发布命令在哪个平台宿主
    /// 上运行就落哪个平台位（跨平台产物可后续手动补位，查找链按运行平台
    /// 取对应子目录）。</summary>
    static string HostPlatformDir()
    {
        if (OperatingSystem.IsWindows()) return "windows";
        if (OperatingSystem.IsAndroid()) return "android";
        if (OperatingSystem.IsIOS() || OperatingSystem.IsMacCatalyst()) return "ios";
        if (OperatingSystem.IsMacOS()) return "macos";
        if (OperatingSystem.IsLinux()) return "linux";
        return "windows"; /* 兜底：exe 模式当前仅 Windows */
    }

    /// <summary>官方库集合：发布产物 lib\ 平铺直查（官方库直查链），无需 stage。</summary>
    static readonly HashSet<string> SystemModuleNames = new(StringComparer.OrdinalIgnoreCase)
    { "Core", "Std", "Math" };

    /// <summary>主模块原生依赖 stage（2026-11-27 纯模块实录修复：Audio publish
    /// 只剩孤 slb，拷进消费工程后 FFI 预载 sl_audio_lib.dll 全线报错）。
    /// 两类件，源 = Front 导出目录（vmDlls 产物权威位：MSBuild 编译后 Front
    /// 已拷到导出目录）：
    /// ① 导出目录原生库（*.dll/*.so/*.dylib 平铺 + 一级平台子目录，同引用
    ///    stage 扫描规则）按宿主平台落 lib\&lt;平台&gt;\——C VM FFI 查找链
    ///    pkg_dir/&lt;平台&gt;/basename 命中（webui_lib.dll 同款先例）；
    /// ② jsonc dllImports.path 指向的第三方 dll（Front 只登记不拷文件）：
    ///    先按工程目录解析（path 相对 jsonc），未命中回落导出目录（Audio 的
    ///    path="sl_audio_lib.dll" 无目录部分即 vmDlls 产物位），basename 平铺
    ///    进 lib\&lt;平台&gt;\（Distinct 防双源重拷）。
    /// module.json 不随包（2026-11-27 定稿，SimGameEngine 用户实录：主模块
    /// json 13.9MB、引用 .module.json 12.7MB+29.5MB 混进发布包）——C VM
    /// 装载 slb 优先（slir_try_load_name_variants 候选 <名>.slb 在前），
    /// json 调试副本在包内冗余且巨型；R15 纪律"json 不进发布产物"落地。
    /// 对所有 mode 生效——exe 应用自产 vmDlls 同样缺件（引用 stage 只覆盖
    /// "被引用的"模块）。扫空仅静默（纯文本工程零原生件），不阻断。</summary>
    static void StageMainModuleNatives(string? exportDir, string publishDir, string projectDir)
    {
        try
        {
            var nativeFiles = new List<string>();
            string platDir = Path.Combine(publishDir, "lib", HostPlatformDir());

            /* ② 导出目录原生库扫描。 */
            if (!string.IsNullOrEmpty(exportDir) && Directory.Exists(exportDir))
            {
                foreach (string ext in new[] { "*.dll", "*.so", "*.dylib" })
                {
                    nativeFiles.AddRange(Directory.GetFiles(exportDir, ext));
                }
                foreach (string sub in new[] { HostPlatformDir(), Path.Combine("lib", HostPlatformDir()) })
                {
                    string subDir = Path.Combine(exportDir, sub);
                    if (Directory.Exists(subDir))
                    {
                        foreach (string ext in new[] { "*.dll", "*.so", "*.dylib" })
                        {
                            nativeFiles.AddRange(Directory.GetFiles(subDir, ext));
                        }
                    }
                }
            }

            /* ③ dllImports 第三方 dll（按 path 字段解析，缺失仅 WARN）。
             * ProjectManager.config 的 jsonc 是宿主 Front 进程内已解析的
             * 权威承载（同 Step 2b Export.Executable / Step 6 references）。 */
            var dllImports = ProjectManager.config?.DllImports;
            if (dllImports != null)
            {
                foreach (var imp in dllImports)
                {
                    if (imp == null || string.IsNullOrWhiteSpace(imp.Path))
                    {
                        continue;
                    }
                    string? found =
                        ResolveFileCandidate(projectDir, imp.Path)
                        ?? (!string.IsNullOrEmpty(exportDir) ? ResolveFileCandidate(exportDir, imp.Path) : null);
                    if (found != null)
                    {
                        nativeFiles.Add(found);
                    }
                    else
                    {
                        Console.WriteLine($"[WARN] dllImports: '{imp.Path}' not found (project dir / export dir); consumer needs it next to the module");
                    }
                }
            }

            foreach (string f in nativeFiles.Distinct(StringComparer.OrdinalIgnoreCase))
            {
                Directory.CreateDirectory(platDir);
                File.Copy(f, Path.Combine(platDir, Path.GetFileName(f)), overwrite: true);
                Console.WriteLine($"[OK]  native:  lib\\{HostPlatformDir()}\\{Path.GetFileName(f)}");
            }
        }
        catch (Exception ex)
        {
            /* stage 失败不阻断主流程（C VM 装载期按查找链解析，可诊断） */
            Console.WriteLine("[WARN] main module native staging failed: " + ex.Message);
        }
    }

    /// <summary>按 baseDir 解析相对/绝对路径并校验文件存在（不存在返回 null）。</summary>
    static string? ResolveFileCandidate(string baseDir, string relPath)
    {
        try
        {
            string full = Path.GetFullPath(Path.Combine(baseDir, relPath));
            return File.Exists(full) ? full : null;
        }
        catch (Exception)
        {
            return null;
        }
    }

    /// <summary>解析主模块 moduleReferences，把非系统库引用（如 ExpendTest ->
    /// SLangServer、WebUITest -&gt; SLangWebUI）的导出 slb stage 成
    /// &lt;publish&gt;\&lt;名&gt;.slb / &lt;名&gt;.module.slb **平铺**（C VM 引用回退链
    /// slir_try_load_name_variants 新旧候选名均覆盖）——发布目录深度与开发
    /// 导出树不同，内嵌相对路径必然错位（装载期静默跳过 → 引用方全线失效）；
    /// json 调试副本不进包（2026-11-27 定稿：slb 优先装载，json 巨型冗余）；
    /// 载荷 exe 的主包目录 = exe 目录（cli_app_payload base_dir）。
    /// 导出目录解析序：标准导出树两处候选（须实含 *.slb 产物，陈旧空
    /// 目录不再静默命中）→ moduleReferences.path 字段（相对主 module.json
    /// 目录解析，Front 导出时即被引用模块导出产物的权威指针）。被引用模块
    /// 导出目录里的原生库（webui_lib.dll 等）按布局规则落 lib\&lt;平台&gt;\
    /// ——C VM 两条链均命中：FFI sl_ffi_lib_load 发布布局回退
    /// （&lt;exe&gt;\lib\&lt;平台&gt;\）与 vm_sys_ffi_static_lib_register 的
    /// pkg_dir/&lt;平台&gt;/basename。未找到仅提示不阻断。
    /// 引用清单双来源：module.json 的 moduleReferences 优先（Front 导出期
    /// 的权威指针）；json 副本不可用时（Release FrontEnd 一律按 binary 导出，
    /// 2026-11-19 json 淘汰）回落 jsonc references（Front 进程内已解析，
    /// path 相对工程目录）——SnakeGame 发布实录：json 缺失曾致本步整体
    /// 静默跳过，发布包缺全部引用模块与 FFI dll，exe 秒退。</summary>
    static void StageReferencedModules(string? moduleJsonPath, string publishDir, string? repoRoot, string projectDir)
    {
        try
        {
            string baseDir;
            var refs = new List<(string Name, string? Path)>();
            if (moduleJsonPath != null && File.Exists(moduleJsonPath))
            {
                using var doc = JsonDocument.Parse(File.ReadAllText(moduleJsonPath));
                if (!doc.RootElement.TryGetProperty("moduleReferences", out var refsEl))
                    return;
                baseDir = Path.GetDirectoryName(Path.GetFullPath(moduleJsonPath)) ?? ".";
                foreach (var r in refsEl.EnumerateArray())
                {
                    string name = r.TryGetProperty("name", out var nameEl)
                        ? (nameEl.GetString() ?? "")
                        : "";
                    /* 插件 refModule 引用（如 `../MasmX64/MasmX64.module`）导出时
                     * 只有 uuid+path、无 name——不 stage 则发布包里缺该模块，
                     * 其包装方法在运行时落到主模块里的空体桩（`@tag` 出通道
                     * 包装如 ChannelOutInt 返回 null，报表时间列全空；BenchMark
                     * 发布实测 ASM 列缺失）。按 path basename 反推模块名补齐。 */
                    string? rp = r.TryGetProperty("path", out var pathEl0) ? pathEl0.GetString() : null;
                    if (name.Length == 0)
                        name = InferReferenceNameFromPath(rp);
                    refs.Add((name, rp));
                }
            }
            else
            {
                var cfgRefs = ProjectManager.config?.References;
                if (cfgRefs == null || cfgRefs.Count == 0)
                    return;
                baseDir = projectDir;
                foreach (var r in cfgRefs)
                {
                    if (r == null)
                        continue;
                    /* 插件 refModule 引用经 Front refModule 装载后 Name 可为 null
                     * （module.json 导出形态只有 uuid+path）——先归一再推断。 */
                    string name = r.Name;
                    if (string.IsNullOrEmpty(name))
                        name = InferReferenceNameFromPath(r.Path);
                    refs.Add((name ?? "", string.IsNullOrWhiteSpace(r.Path) ? null : r.Path));
                }
                /* 编译期真实装载的引用模块名并入（2026-11-24）：插件 refModule
                 * 引用在 config.References 里 name 恒为 "slang"、path 指向插件
                 * 目录，定位不到导出产物（发布包缺件 → 包装方法落空体桩 → 出
                 * 通道 null，BenchMark Go/PHP/ASM 列全空实录）——以装载器登记
                 * 的真实模块名（CSharpMono/Golang/...）为准补齐，refPath=null
                 * 交由下方 exportRoots 按名定位 out\export\<名>。 */
                foreach (var loadedName in ProjectReferenceModuleLoader.LoadedPackageNames)
                {
                    if (string.IsNullOrWhiteSpace(loadedName)
                        || SystemModuleNames.Contains(loadedName))
                        continue;
                    bool already = false;
                    foreach (var (existing, _) in refs)
                    {
                        if (string.Equals(existing, loadedName, StringComparison.OrdinalIgnoreCase))
                        {
                            already = true;
                            break;
                        }
                    }
                    if (!already)
                        refs.Add((loadedName, null));
                }
                Console.WriteLine("[info] reference staging: module.json unavailable (release FrontEnd exports slb only); using jsonc references");
            }
            string modulesRoot = Path.GetFullPath(Path.Combine(projectDir, "modules"))
                + Path.DirectorySeparatorChar;
            foreach (var (name, refPath) in refs)
            {
                if (name.Length == 0 || SystemModuleNames.Contains(name) || repoRoot == null)
                    continue;
                /* spm 包形态引用（QTTest 实录 2026-11-02）：引用 path 指进工程
                 * modules\ 树（jsonc references "./modules/<名>" 的导出形态）
                 * 时 Step 8 已整目录携带（modules\<名>\ 保 spm 布局 + 原生 dll
                 * 平铺同位，C VM ④ 回退链与 pkg_dir FFI 预载均按该布局命中）；
                 * 此处再平铺 stage 会产生双份模块文件，且平铺位装载优先
                 * （回退链 ② basename 直查先于 ④ modules\）连带 lib\<平台>\
                 * 里从 out\export 扫来的原生库（vmDlls 回填的 STUB）盖过
                 * modules\ 里的权威拷贝——发布包运行期行为错乱（QTTest 无窗
                 * 口实录）。跳过，交 Step 8 唯一携带。 */
                if (!string.IsNullOrWhiteSpace(refPath))
                {
                    try
                    {
                        string full = Path.GetFullPath(Path.Combine(baseDir, refPath));
                        if (full.StartsWith(modulesRoot, StringComparison.OrdinalIgnoreCase))
                        {
                            Console.WriteLine($"[OK]  reference: {name} (spm package form; carried by modules\\ copy)");
                            continue;
                        }
                    }
                    catch (Exception) { /* 路径解析异常走常规平铺 stage */ }
                }
                string[] exportRoots =
                {
                    Path.Combine(repoRoot, "SlangAllInOne", "out", "export", name),
                    Path.Combine(repoRoot, "SlangAllInOne", "SLangCore", "out", "export", name),
                };
                /* 候选目录须实含 slb 产物：out\export\ 下的陈旧空壳目录（仅剩
                 * Logs\ 残留）命中即静默零拷贝，是发布缺件事故根源。判据取
                 * *.slb（.module.slb 同被通配命中；2026-11-25 命名简化后纯
                 * 模块导出树可只有 <名>.slb 无中缀形态）。 */
                string? srcDir = exportRoots.FirstOrDefault(d =>
                    Directory.Exists(d) && Directory.GetFiles(d, "*.slb").Length > 0);
                /* 库家族导出位（2026-10-30 WebUITest 发布实录）：SLang\* 库工程
                 * 的权威产物在 Lib\**\export\<名>\（如 SLangWebUI 的
                 * Lib\SLang\WebUI\export\SLangWebUI\，webui_lib.dll 与产物同位）
                 * ——out\export 同名陈旧空壳被上方过滤器拒绝后，引用 path 字段
                 * 回退会命中工程 modules\ 里的**裸拷贝**（只有 slb、无原生库），
                 * 导致发布缺 webui_lib.dll、应用运行期 FFI 装载全线失败
                 * （newWindow 句柄 0 实录）。递归找名为 <名> 且实含产物的目录，
                 * 排在 path 回退之前（优先含原生库的权威导出树）。 */
                if (srcDir == null)
                {
                    try
                    {
                        string libRoot = Path.Combine(repoRoot, "SlangAllInOne", "SLangCore", "Lib");
                        if (Directory.Exists(libRoot))
                        {
                            srcDir = Directory.EnumerateDirectories(libRoot, name,
                                    SearchOption.AllDirectories)
                                .FirstOrDefault(d => Directory.GetFiles(d, "*.slb").Length > 0);
                        }
                    }
                    catch (IOException) { }
                    catch (UnauthorizedAccessException) { }
                }
                /* 回退：引用 path 字段指向的权威导出树（module.json 形态相对
                 * 主 module.json 目录、恒指模块文件；jsonc 回落形态相对工程
                 * 目录，可能直指导出目录本身——两形态都解析）。 */
                if (srcDir == null && !string.IsNullOrWhiteSpace(refPath))
                {
                    string full = Path.GetFullPath(Path.Combine(baseDir, refPath));
                    string? d = Directory.Exists(full) ? full : Path.GetDirectoryName(full);
                    if (d != null && Directory.Exists(d)
                        && (Directory.GetFiles(d, "*.slb").Length > 0
                            || Directory.GetFiles(d, "*.module.*").Length > 0))
                    {
                        srcDir = d;
                    }
                }
                if (srcDir == null)
                {
                    Console.WriteLine($"[WARN] reference: module '{name}' export artifacts not found, skipped (the app needs it if it is referenced)");
                    continue;
                }
                /* 平铺 stage：主包目录直下 <名>.slb / <名>.module.slb（通配
                 * *.slb 一网打尽两形态）——对齐 C VM 引用回退链 basename
                 * 直查候选名（slir_try_load_name_variants：Core.slb /
                 * Core.json / Core.module.slb / Core.module.json，slb 在前）。
                 * json 调试副本不进包：slb 优先装载下 json 冗余且巨型
                 * （SimGameEngine 实录 .module.json 12.7MB+29.5MB）。 */
                bool any = false;
                foreach (string f in Directory.GetFiles(srcDir, "*.slb"))
                {
                    File.Copy(f, Path.Combine(publishDir, Path.GetFileName(f)), overwrite: true);
                    any = true;
                }
                /* 原生库 stage（布局规则平台细分）：webui_lib.dll 等按宿主平台
                 * 落 lib\<平台>\，C VM FFI 查找链（sl_ffi_lib_load 发布布局
                 * 回退）按 basename 命中。扫描面 = srcDir 平铺 + 一级平台子
                 * 目录（windows\|linux\|macos\ 与 lib\<平台>\——部分导出布局把
                 * 原生库放子目录）。 */
                string platDir = Path.Combine(publishDir, "lib", HostPlatformDir());
                var nativeFiles = new List<string>();
                foreach (string ext in new[] { "*.dll", "*.so", "*.dylib" })
                {
                    nativeFiles.AddRange(Directory.GetFiles(srcDir, ext));
                }
                foreach (string sub in new[] { HostPlatformDir(), Path.Combine("lib", HostPlatformDir()) })
                {
                    string subDir = Path.Combine(srcDir, sub);
                    if (Directory.Exists(subDir))
                    {
                        foreach (string ext in new[] { "*.dll", "*.so", "*.dylib" })
                        {
                            nativeFiles.AddRange(Directory.GetFiles(subDir, ext));
                        }
                    }
                }
                foreach (string f in nativeFiles.Distinct(StringComparer.OrdinalIgnoreCase))
                {
                    Directory.CreateDirectory(platDir);
                    File.Copy(f, Path.Combine(platDir, Path.GetFileName(f)), overwrite: true);
                    Console.WriteLine($"[OK]  reference: lib\\{HostPlatformDir()}\\{Path.GetFileName(f)}");
                }
                string refPlugins = Path.Combine(srcDir, "plugin");
                if (Directory.Exists(refPlugins))
                    CopyDirectory(refPlugins, Path.Combine(publishDir, "plugin"));
                if (any)
                    Console.WriteLine($"[OK]  reference: {name} slb staged flat into publish (json debug copy excluded)");
                else
                    Console.WriteLine($"[WARN] reference: module '{name}' has no *.slb artifacts in {srcDir}");
            }
        }
        catch (Exception ex)
        {
            /* stage 失败不阻断主流程（C VM 装载期按回退链解析，可诊断） */
            Console.WriteLine("[WARN] reference staging failed: " + ex.Message);
        }
    }

    /// <summary>未命名引用（插件 refModule：module.json 只导出 uuid+path）
    /// 按 path basename 反推模块名：`../MasmX64/MasmX64.module` → `MasmX64`。</summary>
    static string InferReferenceNameFromPath(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw))
            return "";
        string file = raw.Replace('\\', '/').TrimEnd('/');
        int slash = file.LastIndexOf('/');
        string baseName = slash >= 0 ? file[(slash + 1)..] : file;
        if (baseName.EndsWith(".module", StringComparison.OrdinalIgnoreCase))
            baseName = baseName[..^".module".Length];
        else
        {
            int dot = baseName.LastIndexOf('.');
            if (dot > 0)
                baseName = baseName[..dot];
        }
        return baseName;
    }

    /// <summary>字符串直给 lib 插件的 cvm 运行位 stage（Step 7b）。遍历工程
    /// jsonc plugins 段，对 lib 用字符串直给（LibSpec == null，dev 期原位
    /// 装载、Front 不拷贝导出）的插件：解析插件根目录（镜像 Front
    /// PluginManager.ResolvePluginDir 三级链）→ 拷 package\&lt;平台&gt;\ 整树 →
    /// publish\plugin\&lt;id&gt;\&lt;平台&gt;\（剥 package\ 层，csproj PackPlugins
    /// 同形）→ 剔除 frontendNative.lib（frontend 部分，仅 Front 编译期用）。
    /// lib 对象插件 / disabled / 路径解析失败均跳过（对象插件已随 Step 7
    /// 导出随包；失败仅 [WARN]，运行期 C VM 回退链未命中会有明确诊断）。</summary>
    static void StageStringLibPlugins(string projectDir, string publishDir)
    {
        var plugins = ProjectManager.config?.Plugins;
        if (plugins == null || plugins.Count == 0)
        {
            return;
        }
        foreach (var p in plugins)
        {
            if (p == null || !p.Enabled || string.IsNullOrWhiteSpace(p.Id) || p.LibSpec != null)
            {
                continue;
            }
            string? pluginDir = ResolvePluginDir(p.Path, projectDir);
            if (pluginDir == null)
            {
                Console.WriteLine($"[WARN] plugin: '{p.Id}' dir not found (path={p.Path}); string-lib plugin needs it staged for standalone exe");
                continue;
            }
            string plat = HostPlatformDir();
            /* cvm 运行位：package\<平台>\（2026-10-25 插件包标准位），空则
             * 回退发布包平铺位 <插件根>\<平台>\。 */
            string srcPlat = Path.Combine(pluginDir, "package", plat);
            if (!Directory.Exists(srcPlat))
            {
                srcPlat = Path.Combine(pluginDir, plat);
                if (!Directory.Exists(srcPlat))
                {
                    Console.WriteLine($"[WARN] plugin: '{p.Id}' has no {plat} runtime dir under {pluginDir} (run the plugin's build script first)");
                    continue;
                }
            }
            string destId = Path.Combine(publishDir, "plugin", p.Id);
            CopyDirectory(srcPlat, Path.Combine(destId, plat));

            /* frontendNative.lib 不进发布包（frontend 部分：Front 编译期
             * @tag 路由承载，C VM 运行期只加载 entry.lib 不加载它）。 */
            string? feLib = ReadFrontendNativeLib(pluginDir);
            if (!string.IsNullOrWhiteSpace(feLib))
            {
                string fe = Path.Combine(destId, plat, feLib);
                if (File.Exists(fe))
                {
                    File.Delete(fe);
                }
            }
            string manifest = Path.Combine(pluginDir, "plugin.jsonc");
            if (File.Exists(manifest))
            {
                File.Copy(manifest, Path.Combine(destId, "plugin.jsonc"), overwrite: true);
            }
            Console.WriteLine($"[OK]  plugin:  {p.Id}  (cvm: {plat}\\ staged; frontend excluded)");
        }
    }

    /// <summary>插件目录解析（镜像 Front PluginManager.ResolvePluginDir）：
    /// 绝对路径 → 相对工程 jsonc 目录 → 逐级上溯（SpecialTest 类深嵌工程
    /// path="plugin/echo" 常指仓库根）→ CWD 兜底。</summary>
    static string? ResolvePluginDir(string? path, string projectDir)
    {
        if (string.IsNullOrWhiteSpace(path))
        {
            return null;
        }
        try
        {
            if (Path.IsPathRooted(path))
            {
                return Directory.Exists(path) ? Path.GetFullPath(path) : null;
            }
            string direct = Path.GetFullPath(Path.Combine(projectDir, path));
            if (Directory.Exists(direct))
            {
                return direct;
            }
            string dir = projectDir;
            while (!string.IsNullOrEmpty(dir))
            {
                string? up = Path.GetDirectoryName(dir);
                if (string.IsNullOrEmpty(up) || up == dir)
                {
                    break;
                }
                dir = up;
                string cand = Path.GetFullPath(Path.Combine(dir, path));
                if (Directory.Exists(cand))
                {
                    return cand;
                }
            }
            string cwd = Path.GetFullPath(Path.Combine(Environment.CurrentDirectory, path));
            return Directory.Exists(cwd) ? cwd : null;
        }
        catch (Exception)
        {
            return null;
        }
    }

    /// <summary>读 plugin.jsonc 的 frontendNative.lib 文件名（jsonc 带注释，
    /// 先剥注释再 JSON 解析；解析失败返回 null——frontend 剔除是锦上添花，
    /// 不因清单读取失败中断 stage）。</summary>
    static string? ReadFrontendNativeLib(string pluginDir)
    {
        try
        {
            string manifest = Path.Combine(pluginDir, "plugin.jsonc");
            if (!File.Exists(manifest))
            {
                return null;
            }
            using var doc = JsonDocument.Parse(StripJsoncComments(File.ReadAllText(manifest)));
            if (doc.RootElement.TryGetProperty("frontendNative", out var fe)
                && fe.TryGetProperty("lib", out var libEl))
            {
                return libEl.GetString();
            }
        }
        catch (Exception)
        {
            /* 清单异常不阻断：多带一个 frontend dll 仅冗余不致错 */
        }
        return null;
    }

    /// <summary>剥 jsonc 注释（// 与 /* */，字符串字面量内不剥——状态机
    /// 实现，plugin.jsonc 无需处理转义之外的特殊形态）。</summary>
    static string StripJsoncComments(string text)
    {
        var sb = new StringBuilder(text.Length);
        bool inString = false, escaped = false;
        for (int i = 0; i < text.Length; i++)
        {
            char c = text[i];
            if (inString)
            {
                sb.Append(c);
                if (escaped)
                {
                    escaped = false;
                }
                else if (c == '\\')
                {
                    escaped = true;
                }
                else if (c == '"')
                {
                    inString = false;
                }
                continue;
            }
            if (c == '"')
            {
                inString = true;
                sb.Append(c);
                continue;
            }
            if (c == '/' && i + 1 < text.Length && text[i + 1] == '/')
            {
                while (i < text.Length && text[i] != '\n')
                {
                    i++;
                }
                if (i < text.Length)
                {
                    sb.Append('\n');
                }
                continue;
            }
            if (c == '/' && i + 1 < text.Length && text[i + 1] == '*')
            {
                i += 2;
                while (i + 1 < text.Length && !(text[i] == '*' && text[i + 1] == '/'))
                {
                    if (text[i] == '\n')
                    {
                        sb.Append('\n'); /* 保留行号便于错误定位 */
                    }
                    i++;
                }
                i++; /* 跳过结尾 '/' */
                continue;
            }
            sb.Append(c);
        }
        return sb.ToString();
    }

    /// <summary>单模块 slb 产物来源链（包布局优先 → dev out\export）。</summary>
    static string? FindModuleArtifact(string? repoRoot, string name)
    {
        foreach (var suffix in new[] { ".slb", ".module.slb" })
        {
            string packaged = Path.Combine(AppContext.BaseDirectory, "lib", name + suffix);
            if (File.Exists(packaged))
            {
                return packaged;
            }
            if (repoRoot != null)
            {
                string dev = Path.GetFullPath(Path.Combine(repoRoot, "SlangAllInOne", "out", "export", name, name + suffix));
                if (File.Exists(dev))
                {
                    return dev;
                }
            }
        }
        return null;
    }

    /// <summary>Math 原生库来源链（包布局 lib\windows\ 平台位（布局标准
    /// 2026-10-25）优先 → 平铺 lib\ 兼容位 → dev out\export\Math\）。</summary>
    static string? FindMathNativeDll(string? repoRoot)
    {
        string packaged = Path.Combine(AppContext.BaseDirectory, "lib", HostPlatformDir(), "math_lib.dll");
        if (File.Exists(packaged))
        {
            return packaged;
        }
        packaged = Path.Combine(AppContext.BaseDirectory, "lib", "math_lib.dll");
        if (File.Exists(packaged))
        {
            return packaged;
        }
        if (repoRoot != null)
        {
            string dev = Path.GetFullPath(Path.Combine(repoRoot, "SlangAllInOne", "out", "export", "Math", "math_lib.dll"));
            if (File.Exists(dev))
            {
                return dev;
            }
        }
        return null;
    }

    /// <summary>Qt SDK 根解析：jsonc 显式 qt6Dir 优先（存在性校验）；空则
    /// 探测 C:\Qt\*&lt;ver&gt;\msvc*_64（bin\Qt6Core.dll 实在才命中）。
    /// 未命中返回 null（调用方按 qtRuntime 语义报 FAIL/WARN）。</summary>
    static string? ResolveQt6Dir(string configured)
    {
        if (!string.IsNullOrWhiteSpace(configured))
        {
            return Directory.Exists(Path.Combine(configured, "bin"))
                && File.Exists(Path.Combine(configured, "bin", "Qt6Core.dll"))
                ? Path.GetFullPath(configured)
                : null;
        }
        string qtRoot = "C:\\Qt";
        if (!Directory.Exists(qtRoot))
        {
            return null;
        }
        foreach (string sdk in Directory.EnumerateDirectories(qtRoot, "msvc*_64", SearchOption.AllDirectories)
                     .OrderByDescending(p => p, StringComparer.OrdinalIgnoreCase))
        {
            if (File.Exists(Path.Combine(sdk, "bin", "Qt6Core.dll")))
            {
                return sdk;
            }
        }
        return null;
    }

    /// <summary>Step 8b：Qt 运行库部署（jsonc "qtRuntime" 段）。enabled=false
    /// 直接跳过（缺省行为不变）；enabled=true 时按 modules/plugins/
    /// extraBinDlls 把 Qt SDK 件复制到 &lt;publish&gt;\&lt;targetDir&gt;\（缺省
    /// modules\SLangQT\ = slang_qt.dll 同位槽），Core/Gui/Widgets 三件套强制
    /// 补齐（slang_qt.dll 硬依赖），并写 &lt;publish&gt;\qt.conf（Plugins 重定向 +
    /// 抑制编译期 SDK 前缀，运行彻底不依赖系统装位）。缺件 = FAIL（发布版
    /// 必须自带运行库，见方法头注释）。返回失败计数。</summary>
    static int DeployQtRuntime(string publishDir)
    {
        var qt = ProjectManager.config?.QtRuntime;
        if (qt == null || !qt.Enabled)
        {
            return 0;
        }

        string? sdk = ResolveQt6Dir(qt.Qt6Dir);
        if (sdk == null)
        {
            Console.WriteLine($"[FAIL] qtRuntime: Qt SDK not found (qt6Dir='{qt.Qt6Dir}'; probed C:\\Qt\\*\\msvc*_64 with bin\\Qt6Core.dll)");
            Console.WriteLine("       a release build must carry its own Qt runtime - fix qtRuntime.qt6Dir or install the SDK");
            return 1;
        }

        string suffix = qt.DebugRuntime ? "d" : "";
        string relTarget = (qt.TargetDir.Length == 0 ? "modules/SLangQT" : qt.TargetDir)
            .Replace('/', Path.DirectorySeparatorChar);
        string targetDir = Path.IsPathRooted(relTarget)
            ? relTarget
            : Path.GetFullPath(Path.Combine(publishDir, relTarget));
        Directory.CreateDirectory(targetDir);

        Console.WriteLine($"[OK]  qtRuntime: sdk {sdk} -> {Path.GetRelativePath(publishDir, targetDir)}" +
                          (qt.DebugRuntime ? " (debug runtime)" : ""));

        int failures = 0;

        /* 模块 dll：Core/Gui/Widgets 强制（slang_qt.dll 硬依赖），其余按配置。 */
        var modules = new List<string>(qt.Modules.Where(m => !string.IsNullOrWhiteSpace(m)));
        foreach (string must in new[] { "Core", "Gui", "Widgets" })
        {
            if (!modules.Any(m => string.Equals(m.Trim(), must, StringComparison.OrdinalIgnoreCase)))
            {
                modules.Add(must);
            }
        }
        foreach (string mod in modules)
        {
            string name = $"Qt6{mod.Trim()}{suffix}.dll";
            string src = Path.Combine(sdk, "bin", name);
            if (!File.Exists(src))
            {
                Console.WriteLine($"[FAIL] qtRuntime: Qt module dll missing: {src}");
                failures++;
                continue;
            }
            File.Copy(src, Path.Combine(targetDir, name), overwrite: true);
            Console.WriteLine($"[OK]  qtRuntime: {name}");
        }

        /* 插件分类：分类名 → 插件名列表，落 plugins\<分类>\<插件>.dll。
         * 插件名不带 .dll 时按发布运行库形态补后缀（qwindows → qwindows[d].dll）。 */
        foreach (var kv in qt.Plugins)
        {
            string cat = kv.Key.Trim();
            if (cat.Length == 0)
            {
                continue;
            }
            foreach (string plug in kv.Value.Where(p => !string.IsNullOrWhiteSpace(p)))
            {
                string baseName = plug.Trim();
                string fileName = baseName.EndsWith(".dll", StringComparison.OrdinalIgnoreCase)
                    ? baseName
                    : baseName + suffix + ".dll";
                string src = Path.Combine(sdk, "plugins", cat, fileName);
                if (!File.Exists(src))
                {
                    Console.WriteLine($"[FAIL] qtRuntime: plugin dll missing: {src}");
                    failures++;
                    continue;
                }
                string destCat = Path.Combine(targetDir, "plugins", cat);
                Directory.CreateDirectory(destCat);
                File.Copy(src, Path.Combine(destCat, fileName), overwrite: true);
                Console.WriteLine($"[OK]  qtRuntime: plugins\\{cat}\\{fileName}");
            }
        }

        /* 额外 bin dll（opengl32sw.dll 等非 Qt6 命名件）。 */
        foreach (string extra in qt.ExtraBinDlls.Where(e => !string.IsNullOrWhiteSpace(e)))
        {
            string src = Path.Combine(sdk, "bin", extra.Trim());
            if (!File.Exists(src))
            {
                Console.WriteLine($"[FAIL] qtRuntime: extra bin dll missing: {src}");
                failures++;
                continue;
            }
            File.Copy(src, Path.Combine(targetDir, extra.Trim()), overwrite: true);
            Console.WriteLine($"[OK]  qtRuntime: {extra.Trim()}");
        }

        /* qt.conf（exe 同位 = publish 根）：Plugins 指向部署槽位的 plugins\，
         * 同时抑制 Qt6Core 编译期烘焙的 SDK 前缀（未抑制时 SDK 在机即被
         * libraryPaths 命中，发布包悄悄引用系统装位）。相对路径以 qt.conf
         * 所在目录解析。 */
        try
        {
            string pluginsRel = Path.GetFullPath(Path.Combine(targetDir, "plugins"));
            string pluginsEntry = Path.GetRelativePath(publishDir, pluginsRel).Replace('\\', '/');
            File.WriteAllText(Path.Combine(publishDir, "qt.conf"),
                "[Paths]\r\nPlugins = " + pluginsEntry + "\r\n");
            Console.WriteLine($"[OK]  qtRuntime: qt.conf (Plugins = {pluginsEntry})");
        }
        catch (Exception ex)
        {
            Console.WriteLine("[FAIL] qtRuntime: qt.conf write failed: " + ex.Message);
            failures++;
        }

        return failures;
    }

    static void CopyDirectory(string srcDir, string destDir)
    {
        Directory.CreateDirectory(destDir);
        foreach (var file in Directory.EnumerateFiles(srcDir))
        {
            File.Copy(file, Path.Combine(destDir, Path.GetFileName(file)), overwrite: true);
        }
        foreach (var dir in Directory.EnumerateDirectories(srcDir))
        {
            CopyDirectory(dir, Path.Combine(destDir, Path.GetFileName(dir)));
        }
    }
}
