# SLang 工程管理 · slpm-server 编译脚本（VS cl 工具链）
# 用法：powershell -File 构建slpm服务器.ps1
$ErrorActionPreference = "Stop"
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path

# 定位最新 VS 安装
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vs) { Write-Host "未找到 Visual Studio VC 工具链"; exit 1 }
$vcvars = Join-Path $vs "VC\Auxiliary\Build\vcvars64.bat"
if (-not (Test-Path $vcvars)) { Write-Host "未找到 vcvars64.bat：$vcvars"; exit 1 }

Write-Host "编译 slpm_server.c（C99 / /utf-8 / O2 / W4）…"
cmd /c "`"$vcvars`" >nul 2>&1 && cl /nologo /utf-8 /O2 /W4 /D_CRT_SECURE_NO_WARNINGS `"$dir\slpm_server.c`" /Fe:`"$dir\slpm-server.exe`" /Fo:`"$dir\slpm_server.obj`" /link ws2_32.lib advapi32.lib" | Select-Object -Last 12

if (Test-Path "$dir\slpm-server.exe") {
    Remove-Item "$dir\slpm_server.obj" -ErrorAction SilentlyContinue
    Write-Host "编译完成：$dir\slpm-server.exe"
    Write-Host "双击 slpm-server.exe 即可启动监听（控制台窗口即执行日志）。"
} else {
    Write-Host "编译失败，请检查上方 cl 输出。"
    exit 1
}
