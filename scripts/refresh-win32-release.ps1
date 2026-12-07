# refresh-win32-release.ps1 - One-stop script: fresh-publish the win32-release
# package, sync ALL dev-tree plugins + verify modules, then build the installer.
#
# What each step does (P8 Windows installer plan in doc\plans\):
#   1. kill slang.exe / spm.exe / csimple_lang.exe (IDE LSP locks the AOT build)
#   2. dotnet publish -c Release via build-packages.ps1 -Packages win32-release:
#        wipes package\win32-release, rebuilds the AOT host + hardened C VM,
#        RECOMPILES the stdlib modules (Core/Std/Math -> lib\, same batch as the
#        packaged VM), stages md\ docs and spm.exe  (dotnet publish already
#        stages the 5 "legacy" plugins via csproj PackPlugins)
#   3. plugin sync: mirror EVERY dev-tree plugin with a built package\ dir into
#        package\win32-release\plugin\<id>\ (strip the package\ layer, same
#        layout PackPlugins produces). This adds the plugins that PackPlugins
#        does not know yet (masm_x64 / golang / typescript_nodev8 /
#        javascript_quickjs / cplus_clang) and refreshes the other 5 to their
#        latest built artifacts.
#   4. module verification (lib\ slb batch report) + expanded must-list
#   5. installer: build-installer.ps1 (skip with -SkipInstaller)
#
# Usage (workspace root):
#   powershell -NoProfile -ExecutionPolicy Bypass -File SlangAllInOne\scripts\refresh-win32-release.ps1
#   ... -Version 0.0.76        # installer version (default: csproj <Version>)
#   ... -SkipInstaller          # stop after the package refresh
#   ... -SkipPublish            # do NOT re-publish slang; only re-sync plugins
#                               # (for when only plugin\package\ artifacts changed)
#   ... -RebuildPlugins         # rebuild every plugin first (build-*.ps1, slow)
#   ... -IncludePluginZip       # passthrough: keep plugin package.zip in installer
#   ... -Plugins a,b            # restrict the sync to specific plugin ids
param(
    [string]$Version = '',
    [switch]$SkipPublish,
    [switch]$SkipInstaller,
    [switch]$RebuildPlugins,
    [switch]$IncludePluginZip,
    [string]$Plugins = ''
)

. (Join-Path $PSScriptRoot 'common.ps1')

function Write-Step([string]$Text) { Write-Host ''; Write-Host ('=== ' + $Text + ' ===') -ForegroundColor Cyan }
function Write-Ok([string]$Text)   { Write-Host ('  ' + $Text) -ForegroundColor Green }
function Warn([string]$Text)       { Write-Host ('  ' + $Text) -ForegroundColor Yellow }
function Fail([string]$Text)       { Write-Host ('FAIL: ' + $Text) -ForegroundColor Red; exit 1 }

$PkgDir     = Join-Path $AllInOneDir 'package\win32-release'
$PluginRoot = Join-Path $RepoRoot 'plugin'

# ---------- step 1: kill locking processes (AOT/VM rebuild needs the files) ----------
# Loop-burn, not single-pass: the IDE LSP RESPAWNS slang.exe after each kill
# (restart quota). We must keep killing until the processes STAY dead for two
# consecutive rounds - otherwise WipeReleasePackage dies mid-publish with
# MSB3231 "Access to slang.exe denied" (verified 2026-12-07; same recipe as
# release-local.ps1 Stop-SlangProcesses). Afterwards the IDE needs a window
# reload to get its LSP back.
Write-Step 'Kill running slang processes (burn LSP restart quota)'
$quiet = 0
for ($i = 0; $i -lt 10; $i++) {
    $procs = @(Get-Process slang, spm, csimple_lang -ErrorAction SilentlyContinue)
    if ($procs.Count -eq 0) {
        $quiet++
        if ($quiet -ge 2) { break }
    } else {
        $quiet = 0
        $procs | Stop-Process -Force
        $names = (($procs | ForEach-Object { $_.ProcessName } | Select-Object -Unique) -join ',')
        Write-Ok ("killed " + $procs.Count + " process(es): $names")
    }
    Start-Sleep -Seconds 2
}
if ($quiet -lt 2) { Fail 'slang processes refuse to stay dead (LSP restart quota not exhausted) - reload the IDE window and re-run' }
Write-Ok 'all slang/spm/csimple_lang processes down and staying down'

# ---------- step 0 (optional): rebuild plugins first ----------
if ($RebuildPlugins) {
    Write-Step 'Rebuild plugins (build-*.ps1)'
    $buildMap = @{
        'csharp_mono'        = 'cvm\build-csharp-mono.ps1'
        'java_hotspot'       = 'cvm\build-java-hotspot.ps1'
        'php_embed'          = 'cvm\build-php-embed.ps1'
        'python_cpython'     = 'cvm\build-python-cpython.ps1'
        'echo'               = 'build-echo.ps1'
        'masm_x64'           = 'cvm\build-masm-x64.ps1'
        'golang'             = 'cvm\build-golang.ps1'
        'typescript_nodev8'  = 'cvm\build-typescript-nodev8.ps1'
        'javascript_quickjs' = 'cvm\build-javascript-quickjs.ps1'
        'cplus_clang'        = 'cvm\build-cplus-clang.ps1'
    }
    foreach ($id in $buildMap.Keys) {
        $script = Join-Path (Join-Path $PluginRoot $id) $buildMap[$id]
        if (-not (Test-Path $script)) { Warn ("no build script for $id (expected " + $buildMap[$id] + ") - skipped"); continue }
        Write-Host ('--- build ' + $id)
        powershell -NoProfile -ExecutionPolicy Bypass -File $script | Out-Host
        if ($LASTEXITCODE -ne 0) { Fail ("plugin build failed: $id (exit $LASTEXITCODE) - fix before shipping stale artifacts") }
        Write-Ok ("$id rebuilt")
    }
}

# ---------- step 2: fresh publish ----------
if (-not $SkipPublish) {
    Write-Step 'Fresh publish -> package\win32-release (build-packages.ps1: AOT host + C VM + module recompile + docs + spm)'
    powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'build-packages.ps1') -Packages win32-release | Out-Host
    if ($LASTEXITCODE -ne 0) { Fail ("build-packages.ps1 failed (exit $LASTEXITCODE)") }
    Write-Ok 'publish OK (slang.exe / bin\ / lib\ modules freshly recompiled / md\ / spm.exe)'
} else {
    if (-not (Test-Path (Join-Path $PkgDir 'slang.exe'))) { Fail '-SkipPublish but package\win32-release\slang.exe does not exist - run without -SkipPublish first' }
    Warn '-SkipPublish: slang.exe/bin\ kept as-is; modules NOT recompiled this run'
}

# ---------- step 3: sync ALL plugins ----------
Write-Step 'Sync plugins (dev-tree package\ -> package\win32-release\plugin\<id>)'
if (-not (Test-Path $PluginRoot)) { Fail "plugin root not found: $PluginRoot" }

$wanted = @()
if ($Plugins) { $wanted = @($Plugins -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }

$pluginDirs = @(Get-ChildItem $PluginRoot -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'package') })
if ($wanted.Count -gt 0) { $pluginDirs = @($pluginDirs | Where-Object { $wanted -contains $_.Name }) }

# Mirrors the PackPlugins junk-exclude + per-project source caches that never ship.
$rcJunk = @('/XF', '*.pdb', '*.exp', '*.lib', '*.obj', '*.ilk', '/XD', 'phpsrc', 'pysrc')

$synced = @(); $skipped = @()
foreach ($p in $pluginDirs) {
    $id   = $p.Name
    $src  = Join-Path $p.FullName 'package'
    $dst  = Join-Path $PkgDir ('plugin\' + $id)
    $srcFiles = @(Get-ChildItem $src -Recurse -File -ErrorAction SilentlyContinue)
    if ($srcFiles.Count -eq 0) { $skipped += "$id (package\ empty - run its build script)"; continue }

    $null = New-Item -ItemType Directory -Force -Path $dst
    # /MIR makes the dest an exact mirror of package\ (stale plugin files die here);
    # the refModule deposit (slang\) and plugin.jsonc are re-created right after.
    robocopy $src $dst /MIR /R:1 /W:1 /NFL /NDL /NP @rcJunk | Out-Null
    if ($LASTEXITCODE -ge 8) { Fail "robocopy failed for plugin $id (exit $LASTEXITCODE)" }

    # plugin.jsonc from the plugin root (python_cpython has none: built-in handler)
    $jsonc = Join-Path $p.FullName 'plugin.jsonc'
    if (Test-Path $jsonc) { Copy-Item $jsonc (Join-Path $dst 'plugin.jsonc') -Force }
    elseif ($id -ne 'python_cpython') { Warn ("$id has no plugin.jsonc") }

    # refModule deposit: every *.slb at package\ root -> <id>\slang\
    # (Front LoadReferences only reads <plugin root>\slang\ for @tag routing)
    $slbs = @(Get-ChildItem $src -File -Filter *.slb)
    if ($slbs.Count -gt 0) {
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $dst 'slang')
        $slbs | ForEach-Object { Copy-Item $_.FullName (Join-Path $dst ('slang\' + $_.Name)) -Force }
    }

    $winDir = Join-Path $dst 'windows'
    if (-not (Test-Path $winDir) -or (@(Get-ChildItem $winDir -Recurse -File -ErrorAction SilentlyContinue).Count -eq 0)) {
        Warn ("$id staged but windows\ is empty - runtime native dll missing?")
    }
    $synced += $id
}
foreach ($s in $skipped) { Warn ("skipped plugin: $s") }
Write-Ok ('plugins synced: ' + $synced.Count + ' -> ' + ($synced -join ', '))

# ---------- step 4: module verification + expanded must-list ----------
Write-Step 'Verify modules + layout'
foreach ($m in @('Core', 'Std', 'Math')) {
    $slb  = Join-Path $PkgDir ("lib\$m.slb")
    $slb2 = Join-Path $PkgDir ("lib\$m.module.slb")
    if (-not (Test-Path $slb2)) { Fail ("module missing: lib\$m.module.slb") }
    if (-not (Test-Path $slb))  { Warn  ("lib\$m.slb short-name alias missing") }
    Write-Ok ("module $m : " + (Get-Item $slb2).LastWriteTime.ToString('yyyy-MM-dd HH:mm') + ' (' + [math]::Round((Get-Item $slb2).Length/1KB) + ' KB)')
}
$must = @(
    'slang.exe', 'spm.exe',
    'bin\csimple_lang.exe', 'bin\csimple_lang_dll.dll',
    'bin\llc.exe', 'bin\mlir-opt.exe', 'bin\mlir-translate.exe',
    'lib\windows\sqlite3.dll', 'lib\windows\math_lib.dll',
    'md\INDEX.md',
    'plugin\csharp_mono\plugin.jsonc',   'plugin\csharp_mono\windows\cvm_csharp_mono.dll',   'plugin\csharp_mono\slang\CSharpMono.slb',
    'plugin\java_hotspot\plugin.jsonc',  'plugin\java_hotspot\windows\cvm_java_hotspot.dll','plugin\java_hotspot\slang\JavaHotspot.slb',
    'plugin\php_embed\plugin.jsonc',     'plugin\php_embed\windows\cvm_php_embed.dll',       'plugin\php_embed\slang\PhpEmbed.slb',
    'plugin\python_cpython\windows\cvm_python_cpython.dll',                                   'plugin\python_cpython\slang\PythonCpython.module.slb',
    'plugin\echo\plugin.jsonc',          'plugin\echo\windows\cvm_echo.dll'
)
$missing = @()
foreach ($m in $must) { if (-not (Test-Path (Join-Path $PkgDir $m))) { $missing += $m } }
if ($missing.Count -gt 0) { Fail ("package incomplete after sync, missing:`n    " + ($missing -join "`n    ")) }
Write-Ok 'must-list OK'

# ---------- size report ----------
$all = Get-ChildItem $PkgDir -Recurse -File
$totalMB = [math]::Round(($all | Measure-Object Length -Sum).Sum / 1MB, 1)
Write-Step "Refresh done: $PkgDir  ($($all.Count) files, $totalMB MB)"
Get-ChildItem $PkgDir -Directory | ForEach-Object {
    $s = (Get-ChildItem $_.FullName -Recurse -File | Measure-Object Length -Sum).Sum
    $f = (Get-ChildItem $_.FullName -Recurse -File).Count
    Write-Host ("  {0,-10} {1,10:N1} MB  {2,5} files" -f $_.Name, ($s/1MB), $f)
}
Get-ChildItem (Join-Path $PkgDir 'plugin') -Directory -ErrorAction SilentlyContinue | ForEach-Object {
    $s = (Get-ChildItem $_.FullName -Recurse -File | Measure-Object Length -Sum).Sum
    Write-Host ("    {0,-22} {1,8:N1} MB" -f $_.Name, ($s/1MB))
}

# ---------- step 5: installer ----------
if ($SkipInstaller) {
    Write-Step 'Installer SKIPPED (-SkipInstaller)'
    Write-Ok 'package refreshed; build later with: SlangAllInOne\scripts\build-installer.ps1'
    exit 0
}
Write-Step 'Build installer (build-installer.ps1)'
$instArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'build-installer.ps1'))
if ($Version)           { $instArgs += @('-Version', $Version) }
if ($IncludePluginZip)   { $instArgs += '-IncludePluginZip' }
powershell @instArgs | Out-Host
exit $LASTEXITCODE
