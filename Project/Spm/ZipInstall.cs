using System.IO.Compression;
using System.Text.Json;

namespace Spm;

/// <summary>
/// zip 安装器：下载 → 临时目录解压 → 布局探测归一 → 装进目标目录；
/// 包与插件共用（探测规则不同）。
///
/// 包布局探测（归一为 modules\&lt;名&gt;\）：
///   ① 单一顶层目录 → 该目录即包目录（包名 = 目录名）；
///   ② 根含 *.module.slb|json → 根即包内容（包名 = 产物名剥后缀）；
///   ③ 多目录时找 &lt;目录&gt;\&lt;目录名&gt;.module.slb|json 命中者；
///   ④ 兜底：期望包名 / zip 文件名。
/// 插件布局探测（归一为 plugin\&lt;id&gt;\）：
///   ① 任意层级找 plugin.jsonc 所在目录（插件权威清单 = 插件根）；
///   ② 兜底：单一顶层目录 / 期望 id / zip 文件名。
///
/// 本地清单：包安装成功后写 &lt;目标&gt;\spm.json（name/version/source/
/// installedAt），供 spm outdated 与服务器版本对比；已存在时保留不覆盖
/// （重装前 remove 会整目录删除）。
/// </summary>
internal static class ZipInstall
{
    public sealed class InstallResult
    {
        public string Name = "";
        public string DestDir = "";
        /// <summary>true = 目标已存在（未重装，仅提示）。</summary>
        public bool AlreadyInstalled;
    }

    /// <summary>下载 zip 并按包布局归一装进 modulesDir；version 记入本地清单。</summary>
    public static InstallResult? InstallPackageZip(string url, string modulesDir, string? expectedName, string version, string source)
    {
        byte[] zipBytes;
        try
        {
            zipBytes = RegistryClient.Download(url);
        }
        catch (Exception ex)
        {
            Console.WriteLine($"[FAIL] 下载失败: {ex.Message}");
            return null;
        }
        return InstallPackageZip(zipBytes, modulesDir, expectedName, version, source);
    }

    /// <summary>已下载的 zip 字节按包布局归一装进 modulesDir（spm sync 用，免二次下载）。
    /// md5 / zipPath 随本地清单 spm.json 记录（2026-11-12：本地 zip 装包与
    /// sync 装包统一记 md5，供 spm install 重复安装时比对 zip 是否已更新）。</summary>
    public static InstallResult? InstallPackageZip(byte[] zipBytes, string modulesDir, string? expectedName, string version, string source, bool replaceExisting = false, string md5 = "", string zipPath = "")
    {
        return InstallCore(zipBytes, dir => DetectPackageLayout(dir, expectedName, ""),
            ValidatePackageLayout, layout =>
        {
            string dest = Path.Combine(modulesDir, layout.Name);
            bool placed = Place(layout, modulesDir, dest, replaceExisting);
            if (placed)
            {
                WriteLocalManifest(dest, layout.Name, version, source, replaceExisting, md5, zipPath);
            }
            return new InstallResult { Name = layout.Name, DestDir = dest, AlreadyInstalled = !placed };
        });
    }

    /// <summary>下载 zip 并按插件布局归一装进 pluginsDir（&lt;lang&gt;\plugin\&lt;id&gt;\）。</summary>
    public static InstallResult? InstallPluginZip(string url, string pluginsDir, string expectedId)
    {
        byte[] zipBytes;
        try
        {
            zipBytes = RegistryClient.Download(url);
        }
        catch (Exception ex)
        {
            Console.WriteLine($"[FAIL] 下载失败: {ex.Message}");
            return null;
        }
        return InstallPluginZip(zipBytes, pluginsDir, expectedId);
    }

    /// <summary>已下载的 zip 字节按插件布局归一装进 pluginsDir（spm sync 用，免二次下载）。</summary>
    public static InstallResult? InstallPluginZip(byte[] zipBytes, string pluginsDir, string expectedId, bool replaceExisting = false)
    {
        return InstallCore(zipBytes, dir => DetectPluginLayout(dir, expectedId, ""),
            ValidatePluginLayout, layout =>
        {
            string dest = Path.Combine(pluginsDir, layout.Name);
            bool placed = Place(layout, pluginsDir, dest, replaceExisting);
            return new InstallResult { Name = layout.Name, DestDir = dest, AlreadyInstalled = !placed };
        });
    }

    // ==== 核心 ====

    sealed class Layout
    {
        public string Name = "";
        public string SrcDir = "";
    }

    /// <summary>
    /// 解压 zip 字节 → 探测 → 布局预检 → place 回调（移动/拷贝必须在 temp 生命周期内
    /// 完成——finally 清理 tempRoot，故不能把 SrcDir 带出本函数再用）。
    /// validate 返回 null = 通过；返回字符串 = 预检失败原因（拒绝安装）。
    /// </summary>
    static InstallResult? InstallCore(byte[] zipBytes, Func<string, Layout> detect, Func<Layout, string?> validate, Func<Layout, InstallResult> place)
    {
        string tempRoot = Path.Combine(Path.GetTempPath(), "slang-spm-" + Guid.NewGuid().ToString("N"));
        string tempZip = tempRoot + ".zip";
        try
        {
            File.WriteAllBytes(tempZip, zipBytes);
            ZipFile.ExtractToDirectory(tempZip, tempRoot, overwriteFiles: true);
            var layout = detect(tempRoot);
            if (!IsValidName(layout.Name))
            {
                Console.WriteLine($"[FAIL] 推断的包名无效: \"{layout.Name}\"（zip 布局异常；包目录/产物名应为 ^[A-Za-z_][A-Za-z0-9_]*$）");
                return null;
            }
            var problem = validate(layout);
            if (problem != null)
            {
                Console.WriteLine($"[FAIL] 布局预检不通过: {problem}");
                return null;
            }
            return place(layout);
        }
        catch (Exception ex)
        {
            Console.WriteLine($"[FAIL] 安装失败: {ex.Message}");
            return null;
        }
        finally
        {
            try { Directory.Delete(tempRoot, true); } catch { }
            try { File.Delete(tempZip); } catch { }
        }
    }

    /// <summary>
    /// 落位：目标已存在 → false（仅提示；replaceExisting=true 时先删旧目录再落，
    /// 删除失败视为安装失败）；否则移动/拷贝 → true。
    /// </summary>
    static bool Place(Layout layout, string parentDir, string dest, bool replaceExisting = false)
    {
        if (Directory.Exists(dest))
        {
            if (!replaceExisting)
            {
                Console.WriteLine($"[OK]  {layout.Name} 已安装: {dest}（如需重装请先 spm remove）");
                return false;
            }
            try
            {
                Directory.Delete(dest, recursive: true);
            }
            catch (Exception ex)
            {
                Console.WriteLine($"[FAIL] 无法替换已安装目录 {dest}: {ex.Message}（文件被占用？）");
                return false;
            }
        }
        Directory.CreateDirectory(parentDir);
        TryMoveOrCopy(layout.SrcDir, dest);
        return true;
    }

    // ==== 布局探测 ====

    static Layout DetectPackageLayout(string extractRoot, string? expectedName, string url)
    {
        var dirs = Directory.GetDirectories(extractRoot);
        var files = Directory.GetFiles(extractRoot);

        // ① 单一顶层目录 → 该目录即包目录
        if (dirs.Length == 1 && files.Length == 0)
        {
            return new Layout { Name = Path.GetFileName(dirs[0]), SrcDir = dirs[0] };
        }

        // ①' 期望名根直查（2026-11-12 优先级最高）：根含 <期望名>.module.slb|json
        // → 根即该包内容。多模块混排 zip（发布形态 SLangRender.zip 根部同时躺
        // SLangImage.module.slb）按文件序取首个会拿错包名，期望名直查规避。
        if (!string.IsNullOrWhiteSpace(expectedName)
            && (File.Exists(Path.Combine(extractRoot, expectedName + ".module.slb"))
                || File.Exists(Path.Combine(extractRoot, expectedName + ".module.json"))))
        {
            return new Layout { Name = expectedName, SrcDir = extractRoot };
        }

        // ② 根含模块产物 → 根即包内容
        var mod = files.FirstOrDefault(f => f.EndsWith(".module.slb", StringComparison.OrdinalIgnoreCase))
                  ?? files.FirstOrDefault(f => f.EndsWith(".module.json", StringComparison.OrdinalIgnoreCase));
        if (mod != null)
        {
            return new Layout { Name = ModuleNameFromFile(Path.GetFileName(mod)), SrcDir = extractRoot };
        }

        // ③ 多目录：<期望名>\<期望名>.module.slb|json 优先，再扫任一命中者
        if (!string.IsNullOrWhiteSpace(expectedName))
        {
            var d = Path.Combine(extractRoot, expectedName);
            if (Directory.Exists(d)
                && (File.Exists(Path.Combine(d, expectedName + ".module.slb"))
                    || File.Exists(Path.Combine(d, expectedName + ".module.json"))))
            {
                return new Layout { Name = expectedName, SrcDir = d };
            }
        }
        foreach (var d in dirs)
        {
            var dn = Path.GetFileName(d);
            if (File.Exists(Path.Combine(d, dn + ".module.slb"))
                || File.Exists(Path.Combine(d, dn + ".module.json")))
            {
                return new Layout { Name = dn, SrcDir = d };
            }
        }

        // ④ 兜底：期望包名 / zip 文件名
        return new Layout { Name = expectedName ?? ZipNameFromUrl(url), SrcDir = extractRoot };
    }

    static Layout DetectPluginLayout(string extractRoot, string expectedId, string url)
    {
        // ① 任意层级找 plugin.jsonc（限三层深度防误扫）：其所在目录 = 插件根
        var manifest = FindPluginManifest(extractRoot, depth: 0);
        if (manifest != null)
        {
            var root = Path.GetDirectoryName(manifest)!;
            // 清单里的 plugin.id 权威；读不到用目录名/期望 id
            var id = ReadPluginId(manifest);
            var name = !string.IsNullOrWhiteSpace(id) ? id : Path.GetFileName(root);
            if (string.IsNullOrWhiteSpace(name))
            {
                name = expectedId;
            }
            return new Layout { Name = name, SrcDir = root };
        }

        // ② 兜底：单一顶层目录 / 期望 id / zip 文件名
        var dirs = Directory.GetDirectories(extractRoot);
        if (dirs.Length == 1 && Directory.GetFiles(extractRoot).Length == 0)
        {
            var dn = Path.GetFileName(dirs[0]);
            return new Layout { Name = dn.Length > 0 ? dn : expectedId, SrcDir = dirs[0] };
        }
        return new Layout { Name = expectedId, SrcDir = extractRoot };
    }

    static string? FindPluginManifest(string dir, int depth)
    {
        if (depth > 3)
        {
            return null;
        }
        var manifest = Path.Combine(dir, "plugin.jsonc");
        if (File.Exists(manifest))
        {
            return manifest;
        }
        foreach (var sub in Directory.GetDirectories(dir))
        {
            var hit = FindPluginManifest(sub, depth + 1);
            if (hit != null)
            {
                return hit;
            }
        }
        return null;
    }

    /// <summary>plugin.jsonc 的 plugin.id（容错；解析失败返回 null）。</summary>
    public static string? ReadPluginId(string manifestPath)
    {
        try
        {
            using var doc = JsonDocument.Parse(File.ReadAllText(manifestPath), SpmContext.JsonDocOptions);
            if (doc.RootElement.TryGetProperty("plugin", out var p)
                && p.ValueKind == JsonValueKind.Object
                && p.TryGetProperty("id", out var id)
                && id.ValueKind == JsonValueKind.String)
            {
                var v = id.GetString();
                return string.IsNullOrWhiteSpace(v) ? null : v.Trim();
            }
        }
        catch { }
        return null;
    }

    // ==== 布局预检（2026-11-29：把"装上了但宿主不识别"的坏 zip 拦在安装期） ====

    /// <summary>
    /// 插件布局预检：plugin.jsonc 必含（权威清单）；slang\ 存在时其 .slb 必须
    /// 双名 &lt;Module&gt;.module.slb（裸名 .slb 老宿主不装载，是历史上最常见的
    /// "安装成功却 import 失败"根因）。返回 null = 通过。
    /// </summary>
    static string? ValidatePluginLayout(Layout layout)
    {
        if (!File.Exists(Path.Combine(layout.SrcDir, "plugin.jsonc")))
        {
            return "缺少 plugin.jsonc（插件清单是宿主识别的权威入口；请检查 zip 是否打错目录层级）";
        }
        var slangDir = Path.Combine(layout.SrcDir, "slang");
        if (Directory.Exists(slangDir))
        {
            var slbs = Directory.GetFiles(slangDir, "*.slb");
            if (slbs.Length == 0)
            {
                return "slang\\ 目录下没有任何 .slb 产物（refModule 镜像缺失，宿主无法解析引用）";
            }
            if (!slbs.Any(f => f.EndsWith(".module.slb", StringComparison.OrdinalIgnoreCase)))
            {
                return "slang\\ 下的 .slb 必须双名 <Module>.module.slb（裸名 .slb 宿主不装载）: "
                    + string.Join(", ", slbs.Select(Path.GetFileName));
            }
        }
        return null;
    }

    /// <summary>
    /// 包布局预检：SrcDir 根级模块产物（*.slb / *.module.json，非递归）剥后缀后
    /// 模块名必须唯一（多模块平铺混装会让落位错乱——spm 只把探测命中的目录
    /// 当作整包）。兼容两种历史命名：裸名 <名>.slb 与规范 <名>.module.slb；
    /// 嵌套 modules\<名>\ 是依赖镜像（如 SLangRender 携带 SLangImage），不算混装。
    /// 返回 null = 通过。
    /// </summary>
    static string? ValidatePackageLayout(Layout layout)
    {
        var modules = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var f in Directory.GetFiles(layout.SrcDir))
        {
            var mod = ModuleNameOf(Path.GetFileName(f));
            if (mod != null)
            {
                modules.Add(mod);
            }
        }
        if (modules.Count == 0)
        {
            return "包目录下没有根级 *.slb|*.module.json 产物（空包或上传了错误文件？）";
        }
        if (modules.Count > 1)
        {
            return $"包 zip 必须单模块，根级发现 {modules.Count} 个混装: {string.Join(", ", modules)}（请逐模块单独打包上传）";
        }
        return null;
    }

    /// <summary>根级产物文件名 → 模块名（裸名 X.slb / 规范 X.module.slb / X.module.json）；
    /// 其他文件返回 null（lib 子目录、spm.json、README 等忽略）。</summary>
    static string? ModuleNameOf(string fileName)
    {
        if (fileName.EndsWith(".module.slb", StringComparison.OrdinalIgnoreCase)
            || fileName.EndsWith(".module.json", StringComparison.OrdinalIgnoreCase))
        {
            return fileName.Substring(0, fileName.LastIndexOf(".module.", StringComparison.OrdinalIgnoreCase));
        }
        if (fileName.EndsWith(".slb", StringComparison.OrdinalIgnoreCase))
        {
            return fileName.Substring(0, fileName.Length - ".slb".Length);
        }
        return null;
    }

    // ==== 本地清单（版本记录）====

    public sealed class LocalManifest
    {
        public string Name { get; set; } = "";
        public string Version { get; set; } = "";
        public string Source { get; set; } = "";
        public string InstalledAt { get; set; } = "";
        /// <summary>来源 zip 的 md5（本地 zip 装包 / sync 装包记录；旧清单无此字段为 null）。</summary>
        public string? Md5 { get; set; }
        /// <summary>来源 zip 路径（本地 zip 装包记录）。</summary>
        public string? Zip { get; set; }
    }

    /// <summary>读包目录的本地清单；无清单返回 null（版本视为未知）。</summary>
    public static LocalManifest? ReadLocalManifest(string packageDir)
    {
        try
        {
            var path = Path.Combine(packageDir, "spm.json");
            if (File.Exists(path))
            {
                return JsonSerializer.Deserialize<LocalManifest>(File.ReadAllText(path));
            }
        }
        catch { }
        return null;
    }

    static void WriteLocalManifest(string packageDir, string name, string version, string source, bool overwrite = false, string md5 = "", string zipPath = "")
    {
        try
        {
            var path = Path.Combine(packageDir, "spm.json");
            if (File.Exists(path) && !overwrite)
            {
                return; // 保留既有清单（重装语义 = 先 remove）
            }
            var manifest = new LocalManifest
            {
                Name = name,
                Version = version,
                Source = source,
                InstalledAt = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss"),
                Md5 = md5,
                Zip = zipPath,
            };
            File.WriteAllText(path, JsonSerializer.Serialize(manifest, new JsonSerializerOptions { WriteIndented = true }));
        }
        catch
        {
            // 清单写失败不阻断安装（outdated 显示 unknown 版本）
        }
    }

    // ==== 通用 ====

    /// <summary>字节数组 md5（32 位小写十六进制）。spm sync / 本地 zip 装包共用。</summary>
    public static string Md5Bytes(byte[] bytes)
        => Convert.ToHexString(System.Security.Cryptography.MD5.HashData(bytes)).ToLowerInvariant();

    /// <summary>文件 md5（32 位小写十六进制）；读取失败抛出由调用方处理。</summary>
    public static string Md5File(string path)
    {
        using var s = File.OpenRead(path);
        return Convert.ToHexString(System.Security.Cryptography.MD5.HashData(s)).ToLowerInvariant();
    }

    /// <summary>移动目录；跨卷 IO 失败时回落 拷贝+删源。</summary>
    public static void TryMoveOrCopy(string srcDir, string destDir)
    {
        try
        {
            Directory.Move(srcDir, destDir);
        }
        catch (IOException)
        {
            CopyDirectory(srcDir, destDir);
            try { Directory.Delete(srcDir, true); } catch { }
        }
    }

    public static void CopyDirectory(string srcDir, string destDir)
    {
        Directory.CreateDirectory(destDir);
        foreach (var f in Directory.GetFiles(srcDir))
        {
            File.Copy(f, Path.Combine(destDir, Path.GetFileName(f)), overwrite: true);
        }
        foreach (var d in Directory.GetDirectories(srcDir))
        {
            CopyDirectory(d, Path.Combine(destDir, Path.GetFileName(d)));
        }
    }

    /// <summary>产物文件名 → 模块名（Foo.module.slb / Foo.module.json → Foo）。</summary>
    static string ModuleNameFromFile(string fileName)
    {
        var name = fileName;
        if (name.EndsWith(".module.json", StringComparison.OrdinalIgnoreCase))
            name = name.Substring(0, name.Length - ".module.json".Length);
        else if (name.EndsWith(".module.slb", StringComparison.OrdinalIgnoreCase))
            name = name.Substring(0, name.Length - ".module.slb".Length);
        return name;
    }

    /// <summary>URL 尾段剥 .zip 作为兜底包名。</summary>
    static string ZipNameFromUrl(string url)
    {
        try
        {
            var name = url.Split('?', '#')[0].TrimEnd('/').Split('/')[^1];
            if (name.EndsWith(".zip", StringComparison.OrdinalIgnoreCase))
            {
                name = name.Substring(0, name.Length - 4);
            }
            return name.Length > 0 ? name : "package";
        }
        catch
        {
            return "package";
        }
    }

    public static bool IsValidName(string name)
    {
        if (string.IsNullOrEmpty(name))
            return false;
        if (!char.IsAsciiLetter(name[0]) && name[0] != '_')
            return false;
        for (int i = 1; i < name.Length; i++)
        {
            char c = name[i];
            if (!char.IsAsciiLetterOrDigit(c) && c != '_')
                return false;
        }
        return true;
    }
}
