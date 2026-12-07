# build-installer.ps1 - Build the SLang Windows installer exe from package\win32-release.
#
# Pipeline (P8 Windows installer plan in doc\plans\, approved 2026-12-07):
#   1. preflight the payload (must-list; a broken package must never be shipped)
#   2. stage a PURIFIED copy of win32-release into dist\_installer-stage:
#        - plugin\*\package.zip removed by default (spm registry distribution
#          zips, ~137 MB dead weight at runtime; -IncludePluginZip keeps them)
#        - vsix\ removed (VSCode extension is its own release asset)
#      A physical copy beats Inno Excludes wildcard semantics: the content of
#      the staged dir is exactly what the installer packs - verifiable on disk.
#   3. detect ISCC.exe (Inno Setup 6 compiler) and compile slang-setup.iss
#   4. report output path / size / SHA256 (release-slang.ps1 output style)
#
# Usage (workspace root):
#   powershell -NoProfile -ExecutionPolicy Bypass -File SlangAllInOne\scripts\build-installer.ps1
#   ... -Version 0.0.76            # default: read from SlangAllInOne.csproj <Version>
#   ... -IncludePluginZip           # keep plugin package.zip inside the installer
#   ... -KeepStage                  # keep package\dist\_installer-stage after success
#
# Prerequisite: Inno Setup 6 (one-time, build machine):
#   winget install JRSoftware.InnoSetup
# Output convention: SlangAllInOne\package\dist (same place release-slang.ps1
# drops its zip/tar.gz archives; /package is gitignored - no repo pollution).
param(
    [string]$Version = '',
    [string]$PayloadDir = '',
    [string]$OutDir = '',
    [switch]$IncludePluginZip,
    [switch]$KeepStage
)

. (Join-Path $PSScriptRoot 'common.ps1')

function Write-Step([string]$Text) { Write-Host ''; Write-Host ('=== ' + $Text + ' ===') -ForegroundColor Cyan }
function Write-Ok([string]$Text)   { Write-Host ('  ' + $Text) -ForegroundColor Green }
function Warn([string]$Text)       { Write-Host ('  ' + $Text) -ForegroundColor Yellow }
function Fail([string]$Text)       { Write-Host ('FAIL: ' + $Text) -ForegroundColor Red; exit 1 }

# ---------- defaults ----------
$ProjFile  = Join-Path $AllInOneDir 'SlangAllInOne.csproj'
$IssPath   = Join-Path $AllInOneDir 'installer\win32\slang-setup.iss'
if (-not $PayloadDir) { $PayloadDir = Join-Path $AllInOneDir 'package\win32-release' }
if (-not $OutDir)    { $OutDir     = Join-Path $AllInOneDir 'package\dist' }
$StageDir  = Join-Path $OutDir '_installer-stage'

if (-not $Version) {
    if (Test-Path $ProjFile) {
        $m = [regex]::Match((Get-Content $ProjFile -Raw), '<Version>([^<]+)</Version>')
        if ($m.Success) { $Version = $m.Groups[1].Value.Trim() }
    }
    if (-not $Version) { Fail 'no -Version given and SlangAllInOne.csproj has no <Version> anchor' }
}

Write-Step "SLang installer build  (version $Version)"
if (-not (Test-Path $IssPath))   { Fail "installer script not found: $IssPath" }
if (-not (Test-Path $PayloadDir)) { Fail "payload dir not found: $PayloadDir (run refresh-win32-release.ps1 first)" }

# ---------- preflight: payload must-list ----------
# Same philosophy as build-packages.ps1: refuse to compile a broken package.
$must = @(
    'slang.exe', 'spm.exe',
    'bin\csimple_lang.exe', 'bin\csimple_lang_dll.dll',
    'bin\llc.exe', 'bin\mlir-opt.exe', 'bin\mlir-translate.exe',
    'lib\windows\sqlite3.dll', 'lib\windows\math_lib.dll',
    'lib\Core.module.slb', 'lib\Std.module.slb', 'lib\Math.module.slb',
    'md\INDEX.md',
    'plugin\csharp_mono\plugin.jsonc',   'plugin\csharp_mono\windows\cvm_csharp_mono.dll',
    'plugin\java_hotspot\plugin.jsonc',   'plugin\java_hotspot\windows\cvm_java_hotspot.dll',
    'plugin\php_embed\plugin.jsonc',      'plugin\php_embed\windows\cvm_php_embed.dll',
    'plugin\python_cpython\windows\cvm_python_cpython.dll',
    'plugin\python_cpython\slang\PythonCpython.module.slb',
    'plugin\echo\plugin.jsonc',           'plugin\echo\windows\cvm_echo.dll'
)
$missing = @()
foreach ($m in $must) { if (-not (Test-Path (Join-Path $PayloadDir $m))) { $missing += $m } }
if ($missing.Count -gt 0) {
    Fail ("payload incomplete, missing:`n    " + ($missing -join "`n    "))
}
Write-Ok ('payload must-list OK (' + (Get-ChildItem $PayloadDir -Recurse -File).Count + ' files)')

# ---------- stage purified copy ----------
Write-Step 'Stage purified payload'
$null = New-Item -ItemType Directory -Force -Path $OutDir
if (Test-Path $StageDir) { Remove-Item $StageDir -Recurse -Force -Confirm:$false }

$rcArgs = @($PayloadDir, $StageDir, '/MIR', '/R:1', '/W:1', '/NFL', '/NDL', '/NP', '/XD', 'vsix')
if (-not $IncludePluginZip) { $rcArgs += @('/XF', 'package.zip') }
robocopy @rcArgs | Out-Null
$rc = $LASTEXITCODE
if ($rc -ge 8) { Fail "robocopy staging failed (exit $rc)" }
if ($IncludePluginZip) {
    Warn 'plugin package.zip files are INCLUDED in the installer (-IncludePluginZip)'
} else {
    Write-Ok ('stripped ' + @(Get-ChildItem "$PayloadDir\plugin" -Recurse -Filter package.zip -ErrorAction SilentlyContinue).Count + ' plugin spm zips + vsix\ from the staged payload')
}
$stageMB = [math]::Round(((Get-ChildItem $StageDir -Recurse -File | Measure-Object Length -Sum).Sum) / 1MB, 1)
Write-Ok ("stage: $StageDir ($stageMB MB)")

# ---------- detect Inno Setup compiler ----------
$iscc = $null
$cmd = Get-Command iscc.exe -ErrorAction SilentlyContinue
if ($cmd) { $iscc = $cmd.Source }
if (-not $iscc) {
    foreach ($key in @(
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Inno Setup 6_is1',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Inno Setup 6_is1',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Inno Setup 6_is1'
    )) {
        $p = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
        if ($p -and $p.InstallLocation) {
            $cand = Join-Path $p.InstallLocation 'ISCC.exe'
            if (Test-Path $cand) { $iscc = $cand; break }
        }
    }
}
if (-not $iscc) {
    foreach ($cand in @("${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe")) {
        if (Test-Path $cand) { $iscc = $cand; break }
    }
}
if (-not $iscc) {
    $hint = @'
Inno Setup 6 not found (ISCC.exe).
Install it once on this machine:
    winget install JRSoftware.InnoSetup
then re-run this script.
'@
    Fail $hint
}
Write-Ok "Inno Setup compiler: $iscc"

# ---------- compile ----------
Write-Step 'Compile installer (LZMA2/max solid - this can take several minutes)'
$baseName = "slang_setup_${Version}_win-x64"
$null = New-Item -ItemType Directory -Force -Path $OutDir
& $iscc "/DMyVersion=$Version" "/DPayloadRoot=$StageDir" "/DOutDir=$OutDir" "/DBaseName=$baseName" $IssPath | Out-Host
if ($LASTEXITCODE -ne 0) { Fail "ISCC failed (exit $LASTEXITCODE)" }

$outExe = Join-Path $OutDir ($baseName + '.exe')
if (-not (Test-Path $outExe)) { Fail "ISCC reported success but output not found: $outExe" }

$sizeMB = [math]::Round((Get-Item $outExe).Length / 1MB, 1)
$sha    = (Get-FileHash $outExe -Algorithm SHA256).Hash
Write-Step 'Installer ready'
Write-Ok ("exe    : $outExe")
Write-Ok ("size   : $sizeMB MB")
Write-Ok ("sha256 : $sha")
Write-Ok ("source : $PayloadDir (v$Version, plugins/modules/md as staged)")

if (-not $KeepStage) {
    Remove-Item $StageDir -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue
    Write-Ok 'stage cleaned (-KeepStage to retain)'
}
exit 0
