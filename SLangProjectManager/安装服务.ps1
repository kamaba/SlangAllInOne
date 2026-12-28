# SLang 工程管理 · 注册 Windows 服务（开机自启、崩溃随 SCM 管理）
# 用法：右键"使用 PowerShell 运行"或 powershell -File 安装服务.ps1（无管理员权限会自动弹 UAC）
$ErrorActionPreference = "Stop"
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path

# 自动提权
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "需要管理员权限，正在弹出 UAC 确认…"
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit
}

$exe = Join-Path $dir "slpm-server.exe"
if (-not (Test-Path $exe)) {
    Write-Host "未找到 slpm-server.exe，先编译…"
    & (Join-Path $dir "构建slpm服务器.ps1")
    if (-not (Test-Path $exe)) { Write-Host "编译失败，中止安装"; Read-Host "按回车关闭"; exit 1 }
}

# 先卸载旧服务（升级场景）
sc.exe stop SLangPMService 2>$null | Out-Null
sc.exe delete SLangPMService 2>$null | Out-Null
Start-Sleep 1

# 杀掉残留控制台实例（避免 7788 端口被占导致服务绑定失败）
Get-Process slpm-server -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep 1

Write-Host "注册服务 SLangPMService（开机自动启动）…"
sc.exe create SLangPMService binPath= "`"$exe`" --service" start= delayed-auto DisplayName= "SLang 工程管理命令服务"
if ($LASTEXITCODE -ne 0) { Write-Host "sc create 失败"; Read-Host "按回车关闭"; exit 1 }
sc.exe description SLangPMService "SLang 工程管理本地命令服务：监听 127.0.0.1:7788，执行 slang/spm 命令并回传结果日志"

Write-Host "启动服务…"
sc.exe start SLangPMService
Start-Sleep 2

# 验证
Get-Service SLangPMService | Format-List Name, Status, StartType
try {
    $h = Invoke-RestMethod "http://127.0.0.1:7788/health" -TimeoutSec 3
    Write-Host "服务已就绪：slang = $($h.slangPath)"
    Write-Host "日志文件：$dir\slpm-server.log（超 1MB 自动归零）"
    Write-Host "以后开机自动运行，页面无需任何操作。"
} catch {
    Write-Host "服务已注册但健康检查失败，请查看：$dir\slpm-server.log"
}
Read-Host "按回车关闭"
