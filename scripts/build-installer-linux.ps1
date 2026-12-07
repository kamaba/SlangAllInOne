# build-installer-linux.ps1 - Build the SLang Linux installer (.deb) from
# package\linux-release.
#
# Pipeline (P9 Linux installer plan, mirrors build-installer.ps1):
#   1. preflight the payload (linux must-list; never ship a broken package)
#   2. WSL checks (dpkg-deb available; the .deb can only be assembled there)
#   3. installer\linux\build-deb.sh inside WSL: stage payload + DEBIAN
#      control files on WSL-native /tmp (DrvFs perms read 0777 and dpkg-deb
#      rejects such control dirs), strip plugin package.zip + vsix by default
#      (-IncludePluginZip keeps them), dpkg-deb --build -Zxz
#   4. report output path / size / SHA256
#
# The deb installs to /opt/slang and registers:
#   - /usr/local/bin/slang symlink (PATH, instant, all users)
#   - /etc/profile.d/slang.sh (SLANG_HOME + PATH fallback for login shells)
#
# Usage (workspace root):
#   powershell -NoProfile -ExecutionPolicy Bypass -File SlangAllInOne\scripts\build-installer-linux.ps1
#   ... -Version 0.0.76            # default: read from SlangAllInOne.csproj <Version>
#   ... -IncludePluginZip           # keep plugin package.zip inside the deb
#
# Output convention: SlangAllInOne\package\dist (next to the Windows installer
# exe and the release zip/tar.gz archives; /package is gitignored).
param(
    [string]$Version = '',
    [string]$PayloadDir = '',
    [string]$OutDir = '',
    [switch]$IncludePluginZip
)

. (Join-Path $PSScriptRoot 'common.ps1')

function Write-Step([string]$Text) { Write-Host ''; Write-Host ('=== ' + $Text + ' ===') -ForegroundColor Cyan }
function Write-Ok([string]$Text)   { Write-Host ('  ' + $Text) -ForegroundColor Green }
function Warn([string]$Text)       { Write-Host ('  ' + $Text) -ForegroundColor Yellow }
function Fail([string]$Text)       { Write-Host ('FAIL: ' + $Text) -ForegroundColor Red; exit 1 }

# ---------- defaults ----------
$ProjFile  = Join-Path $AllInOneDir 'SlangAllInOne.csproj'
$BuildSh   = Join-Path $AllInOneDir 'installer\linux\build-deb.sh'
if (-not $PayloadDir) { $PayloadDir = Join-Path $AllInOneDir 'package\linux-release' }
if (-not $OutDir)    { $OutDir     = Join-Path $AllInOneDir 'package\dist' }

if (-not $Version) {
    if (Test-Path $ProjFile) {
        $m = [regex]::Match((Get-Content $ProjFile -Raw), '<Version>([^<]+)</Version>')
        if ($m.Success) { $Version = $m.Groups[1].Value.Trim() }
    }
    if (-not $Version) { Fail 'no -Version given and SlangAllInOne.csproj has no <Version> anchor' }
}

Write-Step "SLang Linux installer build  (version $Version)"
if (-not (Test-Path $BuildSh))     { Fail "build script not found: $BuildSh" }
if (-not (Test-Path $PayloadDir))  { Fail "payload dir not found: $PayloadDir (run refresh-linux-release.ps1 first)" }

# ---------- preflight: linux payload must-list ----------
$must = @(
    'slang',
    'bin\libcsimple_lang_dll.so',
    'lib\linux\libsqlite3.so.0',
    'lib\Core.module.slb', 'lib\Std.module.slb', 'lib\Math.module.slb',
    'md\INDEX.md'
)
$missing = @()
foreach ($m in $must) { if (-not (Test-Path (Join-Path $PayloadDir $m))) { $missing += $m } }
if ($missing.Count -gt 0) {
    Fail ("payload incomplete, missing:`n    " + ($missing -join "`n    "))
}
$payloadFiles = @(Get-ChildItem $PayloadDir -Recurse -File)
Write-Ok ('payload must-list OK (' + $payloadFiles.Count + ' files, ' + [math]::Round(($payloadFiles | Measure-Object Length -Sum).Sum / 1MB, 1) + ' MB)')

# ---------- WSL preflight + distro pick ----------
# 🔥 WSL1 tar lesson (2026-12-07, verified): GNU tar 1.35 on the WSL1 distro
# hits ENOSYS on statx ("Cannot stat: Function not implemented") for EVERY
# file, so dpkg-deb packaging dies there (the payload build itself is fine -
# only tar is broken). Probe distros: the default first, then every installed
# distro; the first one with a WORKING tar + dpkg-deb + /mnt/d access wins.
function Test-Distro([string]$Distro) {
    if ($Distro) {
        wsl -d $Distro bash -c 'tar -cf /dev/null /etc/hostname >/dev/null 2>&1 && command -v dpkg-deb >/dev/null 2>&1 && [ -d /mnt/d ]' | Out-Null
    } else {
        wsl bash -c 'tar -cf /dev/null /etc/hostname >/dev/null 2>&1 && command -v dpkg-deb >/dev/null 2>&1 && [ -d /mnt/d ]' | Out-Null
    }
    return ($LASTEXITCODE -eq 0)
}

if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) { Fail 'wsl.exe not found - the .deb is assembled inside WSL (see RELEASE.md)' }
$WslDistro = ''
if (Test-Distro '') {
    Write-Ok 'WSL default distro: tar + dpkg-deb OK'
} else {
    # wsl -l -q output is UTF-16-ish when piped - strip NULs before splitting.
    $raw = ((wsl.exe -l -q 2>$null) -join "`n") -replace "`0", ''
    $names = @($raw -split '[\r\n]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '^\*' })
    foreach ($n in $names) {
        if (Test-Distro $n) { $WslDistro = $n; break }
    }
    if (-not $WslDistro) { Fail 'no WSL distro has a working tar + dpkg-deb (the default WSL1 distro tar is broken - install a WSL2 Debian-family distro)' }
    Write-Ok ("WSL distro pick: $WslDistro (default distro tar broken - WSL1 statx ENOSYS)")
}

# ---------- build ----------
Write-Step 'Compile .deb (build-deb.sh inside WSL)'
$null = New-Item -ItemType Directory -Force -Path $OutDir
$outDeb = Join-Path $OutDir ("slang_setup_${Version}_linux-x64.deb")
if (Test-Path $outDeb) { Remove-Item $outDeb -Force -Confirm:$false }

$wslPayload = ConvertTo-WslPath $PayloadDir
$wslOut     = ConvertTo-WslPath $outDeb
$wslScript  = ConvertTo-WslPath $BuildSh
$keepFlag   = ''
if ($IncludePluginZip) { $keepFlag = 'keep-zips' }
$wslArgs = @()
if ($WslDistro) { $wslArgs += @('-d', $WslDistro) }
$wslArgs += @('bash', $wslScript, $wslPayload, $Version, $wslOut, $keepFlag)
wsl @wslArgs | Out-Host
if ($LASTEXITCODE -ne 0) { Fail "build-deb.sh failed (exit $LASTEXITCODE)" }

if (-not (Test-Path $outDeb)) { Fail "build reported success but output not found: $outDeb" }
$sizeMB = [math]::Round((Get-Item $outDeb).Length / 1MB, 1)
$sha    = (Get-FileHash $outDeb -Algorithm SHA256).Hash
Write-Step 'Installer ready'
Write-Ok ("deb    : $outDeb")
Write-Ok ("size   : $sizeMB MB")
Write-Ok ("sha256 : $sha")
Write-Ok ("install: wsl dpkg -i <deb>   (then /usr/local/bin/slang + SLANG_HOME via /etc/profile.d)")
exit 0
