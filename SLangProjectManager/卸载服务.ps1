# SLang 工程管理 · 卸载 Windows 服务
# 用法：powershell -File 卸载服务.ps1（无管理员权限会自动弹 UAC）
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit
}

sc.exe stop SLangPMService 2>$null | Out-Null
Start-Sleep 1
sc.exe delete SLangPMService
Start-Sleep 1
Get-Service SLangPMService -ErrorAction SilentlyContinue
if (-not (Get-Service SLangPMService -ErrorAction SilentlyContinue)) {
    Write-Host "服务已卸载。如需继续本地使用，双击 slpm-server.exe 即可。"
} else {
    Write-Host "服务仍存在，可能需重启后再试。"
}
Read-Host "按回车关闭"
