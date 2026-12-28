# SLang 工程管理 · CLI 桥接启动器（Windows 自带 PowerShell，无需安装任何东西）
# 用法：右键"使用 PowerShell 运行"，或 powershell -File 启动CLI桥接.ps1
$ErrorActionPreference = "Stop"
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path

# 已在运行则直接退出
try {
    $r = Invoke-RestMethod "http://127.0.0.1:7788/health" -TimeoutSec 1
    if ($r.ok) { Write-Host "CLI 桥接已在运行：slang = $($r.slangPath)"; Read-Host "按回车关闭"; exit 0 }
} catch {}

Write-Host "正在启动 CLI 桥接（Windows 自带 PowerShell，无需安装）…"
Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dir\cli-bridge.ps1`"" -WorkingDirectory $dir
Start-Sleep 2
try {
    $r = Invoke-RestMethod "http://127.0.0.1:7788/health" -TimeoutSec 3
    Write-Host "CLI 桥接已启动"
    Write-Host "  slang = $($r.slangPath)"
    Write-Host "  spm   = $($r.spmPath)"
    Write-Host "现在回到浏览器页面，顶部 CLI 徽章会自动变为在线。"
} catch {
    Write-Host "启动失败，请手动执行：powershell -NoProfile -ExecutionPolicy Bypass -File $dir\cli-bridge.ps1"
    Write-Host "常见原因：端口 7788 被占用，或执行策略限制。"
}
Read-Host "按回车关闭"
