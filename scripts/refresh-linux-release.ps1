# refresh-linux-release.ps1 - One-stop script for the LINUX release: fresh
# publish of package\linux-release (slang + modules + docs), plugin sync,
# verification, then the .deb installer build.
#
# Steps (P9 Linux installer plan, mirrors refresh-win32-release.ps1):
#   1. kill slang processes (loop-burn the IDE LSP restart quota; the linux
#      build auto-adds a win32-release rebuild for lib\+md\ and needs the
#      files unlocked - otherwise WipeReleasePackage dies with MSB3231)
#   2. build-packages.ps1 -Packages linux-release: WSL cmake C VM .so +
#      dotnet publish AOT host; lib\ + md\ come from the same-config win32
#      package (auto-added, rebuilt in the same run => same module batch).
#      Layout per RELEASE.md: slang + bin\libcsimple_lang_dll.so +
#      lib\*.slb + lib\linux\libsqlite3.so.0 + md\.
#      NOTE: no spm.exe and no MLIR tools on linux (csproj PackSpm /
#      PackMlirTools are Windows-host gated), and plugins only ship when a
#      dev-tree plugin actually has linux platform content - today none do
#      (the sync step below probes for package\linux\ and is a no-op until
#      one exists).
#   3. plugin sync: mirror every dev-tree plugin that HAS linux\ content into
#      package\linux-release\plugin\<id>\ (same transform as the Windows
#      variant: strip package\ layer, plugin.jsonc at root, *.slb deposited
#      into slang\, linker junk excluded).
#   4. linux must-list verification + size report
#   5. installer: build-installer-linux.ps1 (skip with -SkipInstaller)
#
# Usage (workspace root):
#   powershell -NoProfile -ExecutionPolicy Bypass -File SlangAllInOne\scripts\refresh-linux-release.ps1
#   ... -Version 0.0.76        # installer version (default: csproj <Version>)
#   ... -SkipInstaller          # stop after the package refresh
#   ... -SkipPublish            # only re-sync plugins over the existing package
#   ... -IncludePluginZip       # passthrough: keep plugin package.zip in deb
#   ... -Plugins a,b            # restrict the sync to specific plugin ids
param(
    [string]$Version = '',
    [switch]$SkipPublish,
    [switch]$SkipInstaller,
    [switch]$IncludePluginZip,
    [string]$Plugins = ''
)

. (Join-Path $PSScriptRoot 'common.ps1')

function Write-Step([string]$Text) { Write-Host ''; Write-Host ('=== ' + $Text + ' ===') -ForegroundColor Cyan }
function Write-Ok([string]$Text)   { Write-Host ('  ' + $Text) -ForegroundColor Green }
function Warn([string]$Text)       { Write-Host ('  ' + $Text) -ForegroundColor Yellow }
function Fail([string]$Text)       { Write-Host ('FAIL: ' + $Text) -ForegroundColor Red; exit 1 }

$PkgDir     = Join-Path $AllInOneDir 'package\linux-release'
$PluginRoot = Join-Path $RepoRoot 'plugin'

# ---------- step 1: kill locking processes (burn LSP restart quota) ----------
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

# ---------- step 2: fresh publish ----------
if (-not $SkipPublish) {
    Write-Step 'Fresh publish -> package\linux-release (build-packages.ps1: WSL C VM .so + AOT host; auto-adds win32-release for lib\+md\)'
    powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'build-packages.ps1') -Packages linux-release | Out-Host
    if ($LASTEXITCODE -ne 0) { Fail ("build-packages.ps1 failed (exit $LASTEXITCODE)") }
    Write-Ok 'publish OK (slang / bin\libcsimple_lang_dll.so / lib\ modules / md\)'
} else {
    if (-not (Test-Path (Join-Path $PkgDir 'slang'))) { Fail '-SkipPublish but package\linux-release\slang does not exist - run without -SkipPublish first' }
    Warn '-SkipPublish: slang/bin\ kept as-is; modules NOT recompiled this run'
}

# ---------- step 3: sync plugins (linux flavor) ----------
Write-Step 'Sync plugins (dev-tree package\linux\ -> package\linux-release\plugin\<id>)'
$wanted = @()
if ($Plugins) { $wanted = @($Plugins -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }

$linuxPluginDirs = @(Get-ChildItem $PluginRoot -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'package\linux') })
if ($wanted.Count -gt 0) { $linuxPluginDirs = @($linuxPluginDirs | Where-Object { $wanted -contains $_.Name }) }

if ($linuxPluginDirs.Count -eq 0) {
    Write-Ok '0 plugins have linux platform content today (probe = plugin\<id>\package\linux\; csproj PackPlugins ships none on linux) - nothing to sync'
} else {
    $rcJunk = @('/XF', '*.pdb', '*.exp', '*.lib', '*.obj', '*.ilk', '/XD', 'phpsrc', 'pysrc')
    $synced = @()
    foreach ($p in $linuxPluginDirs) {
        $id   = $p.Name
        $src  = Join-Path $p.FullName 'package'
        $dst  = Join-Path $PkgDir ('plugin\' + $id)
        if (@(Get-ChildItem (Join-Path $src 'linux') -Recurse -File -ErrorAction SilentlyContinue).Count -eq 0) { continue }
        $null = New-Item -ItemType Directory -Force -Path $dst
        robocopy $src $dst /MIR /R:1 /W:1 /NFL /NDL /NP @rcJunk | Out-Null
        if ($LASTEXITCODE -ge 8) { Fail "robocopy failed for plugin $id (exit $LASTEXITCODE)" }
        $jsonc = Join-Path $p.FullName 'plugin.jsonc'
        if (Test-Path $jsonc) { Copy-Item $jsonc (Join-Path $dst 'plugin.jsonc') -Force }
        else { Warn ("$id has no plugin.jsonc") }
        $slbs = @(Get-ChildItem $src -File -Filter *.slb)
        if ($slbs.Count -gt 0) {
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $dst 'slang')
            $slbs | ForEach-Object { Copy-Item $_.FullName (Join-Path $dst ('slang\' + $_.Name)) -Force }
        }
        $synced += $id
    }
    Write-Ok ('plugins synced: ' + $synced.Count + ' -> ' + ($synced -join ', '))
}

# ---------- step 4: module verification + must-list ----------
Write-Step 'Verify modules + layout'
foreach ($m in @('Core', 'Std', 'Math')) {
    $slb2 = Join-Path $PkgDir ("lib\$m.module.slb")
    if (-not (Test-Path $slb2)) { Fail ("module missing: lib\$m.module.slb") }
    Write-Ok ("module $m : " + (Get-Item $slb2).LastWriteTime.ToString('yyyy-MM-dd HH:mm') + ' (' + [math]::Round((Get-Item $slb2).Length/1KB) + ' KB)')
}
$must = @('slang', 'bin\libcsimple_lang_dll.so', 'lib\linux\libsqlite3.so.0',
          'lib\Core.module.slb', 'lib\Std.module.slb', 'lib\Math.module.slb', 'md\INDEX.md')
$missing = @()
foreach ($m in $must) { if (-not (Test-Path (Join-Path $PkgDir $m))) { $missing += $m } }
if ($missing.Count -gt 0) { Fail ("package incomplete, missing:`n    " + ($missing -join "`n    ")) }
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

# ---------- step 5: installer ----------
if ($SkipInstaller) {
    Write-Step 'Installer SKIPPED (-SkipInstaller)'
    Write-Ok 'package refreshed; build later with: SlangAllInOne\scripts\build-installer-linux.ps1'
    exit 0
}
Write-Step 'Build installer (build-installer-linux.ps1)'
$instArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'build-installer-linux.ps1'))
if ($Version)          { $instArgs += @('-Version', $Version) }
if ($IncludePluginZip)  { $instArgs += '-IncludePluginZip' }
powershell @instArgs | Out-Host
exit $LASTEXITCODE
