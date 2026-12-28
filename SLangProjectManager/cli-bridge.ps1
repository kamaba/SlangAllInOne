# SLang 工程管理 · 本地 CLI 桥接（PowerShell 版，Windows 自带，无需安装任何东西）
# 用法：powershell -NoProfile -ExecutionPolicy Bypass -File cli-bridge.ps1
# 或双击 启动CLI桥接.ps1
$ErrorActionPreference = "Stop"
$Port = 7788
$script:SlangPath = $null
$script:SpmPath = $null
$script:BaseDir = $PSScriptRoot
if (-not $script:BaseDir) { $script:BaseDir = Split-Path -Parent $MyInvocation.MyCommand.Path }

function Join-Quote($s) { '"' + ($s -replace '"', '\"') + '"' }

function Find-SlangDefaults {
    # 自动探测：脚本相对开发目录 + 常见部署目录
    $dirs = @()
    try { $dirs += (Resolve-Path (Join-Path $script:BaseDir "..\..\out\cli-release") -ErrorAction Stop).Path } catch {}
    $dirs += "D:\project\lang\SlangAllInOne\out\cli-release"
    $dirs += "D:\project\test\slang"
    foreach ($d in ($dirs | Select-Object -Unique)) {
        $cand = Join-Path $d "slang.exe"
        if (Test-Path $cand) {
            $script:SlangPath = $cand
            $sp = Join-Path $d "spm.exe"
            $script:SpmPath = $null
            if (Test-Path $sp) { $script:SpmPath = $sp }
            return
        }
    }
}
Find-SlangDefaults

function Send-Json($res, $obj) {
    $json = $obj | ConvertTo-Json -Compress -Depth 6
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    $res.ContentType = "application/json; charset=utf-8"
    $res.ContentLength64 = $bytes.Length
    $res.OutputStream.Write($bytes, 0, $bytes.Length)
}

# 绑定：优先 127.0.0.1，失败降级 localhost（非管理员 URL ACL 限制）
$listener = New-Object System.Net.HttpListener
$bound = $null
foreach ($prefix in @("http://127.0.0.1:$Port/", "http://localhost:$Port/")) {
    try { $listener.Prefixes.Clear(); $listener.Prefixes.Add($prefix); $listener.Start(); $bound = $prefix; break } catch {}
}
if (-not $bound) { Write-Host "[cli-bridge] 端口 $Port 绑定失败（可能被占用）；请先关闭占用进程后重试"; Read-Host "按回车关闭"; exit 1 }

Write-Host "[cli-bridge] listening $bound"
Write-Host "[cli-bridge] slang = $($script:SlangPath)"
Write-Host "[cli-bridge] spm   = $($script:SpmPath)"

while ($listener.IsListening) {
    $ctx = $listener.GetContext()
    $res = $ctx.Response
    try {
        $res.Headers.Add("Access-Control-Allow-Origin", "*")
        $res.Headers.Add("Access-Control-Allow-Methods", "GET,POST,OPTIONS")
        $res.Headers.Add("Access-Control-Allow-Headers", "Content-Type")
        if ($ctx.Request.HttpMethod -eq "OPTIONS") { $res.StatusCode = 204; $res.Close(); continue }

        $body = (New-Object System.IO.StreamReader($ctx.Request.InputStream, [System.Text.Encoding]::UTF8)).ReadToEnd()
        $json = $null
        if ($body) { try { $json = $body | ConvertFrom-Json } catch {} }
        $path = $ctx.Request.Url.AbsolutePath
        $out = $null

        switch ($path) {
            "/health" {
                $out = @{ ok = $true; bridge = "slang-pm-powershell"; slangPath = $script:SlangPath; spmPath = $script:SpmPath }
            }
            "/run" {
                $argv0 = $null
                if ($json -and $json.argv) { $argv0 = [string]$json.argv[0] }
                if ($argv0 -ne "slang" -and $argv0 -ne "spm") {
                    $out = @{ ok = $false; error = "argv[0] 必须是 slang 或 spm" }
                } elseif (-not $script:SlangPath) {
                    $out = @{ ok = $false; error = "未找到 slang.exe（请先运行 🔎 检查 CLI 探测部署目录）" }
                } else {
                    $exe = $script:SlangPath
                    if ($argv0 -eq "spm" -and $script:SpmPath) { $exe = $script:SpmPath }
                    $rest = @()
                    if ($json.argv) { foreach ($a in $json.argv) { if ([string]$a -ne $argv0) { $rest += [string]$a } } }
                    $psi = New-Object System.Diagnostics.ProcessStartInfo
                    $psi.FileName = $exe
                    $psi.Arguments = ($rest | ForEach-Object { Join-Quote $_ }) -join " "
                    $psi.WorkingDirectory = (Get-Location).Path
                    if ($json.cwd -and (Test-Path $json.cwd)) { $psi.WorkingDirectory = [string]$json.cwd }
                    $psi.UseShellExecute = $false
                    $psi.RedirectStandardOutput = $true
                    $psi.RedirectStandardError = $true
                    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
                    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
                    $psi.CreateNoWindow = $true
                    $p = [System.Diagnostics.Process]::Start($psi)
                    $t0 = Get-Date
                    $timeoutMs = 90000
                    try { $timeoutMs = [int]([double][string]$json.timeoutSec * 1000) } catch {}
                    if ($timeoutMs -le 0 -or $timeoutMs -gt 600000) { $timeoutMs = 90000 }
                    $outTask = $p.StandardOutput.ReadToEndAsync()
                    $errTask = $p.StandardError.ReadToEndAsync()
                    $exited = $p.WaitForExit($timeoutMs)
                    $timed = $false
                    if (-not $exited) {
                        $timed = $true
                        try { Start-Process taskkill -ArgumentList "/PID $($p.Id) /T /F" -WindowStyle Hidden -Wait } catch { try { $p.Kill() } catch {} }
                    }
                    $stdout = ""; $stderr = ""
                    try { $stdout = $outTask.Result } catch {}
                    try { $stderr = $errTask.Result } catch {}
                    if ($stdout.Length -gt 1048576) { $stdout = $stdout.Substring(0, 1048576) + "`n…[输出超限截断]" }
                    $dur = [int]((Get-Date) - $t0).TotalMilliseconds
                    $code = -1
                    if (-not $timed) { try { $code = $p.ExitCode } catch {} }
                    $out = @{ ok = $true; runId = "ps"; exitCode = $code; timedOut = $timed; durationMs = $dur; stdout = $stdout; stderr = $stderr }
                }
            }
            "/detect" {
                $dirs = @()
                if ($json -and $json.roots) {
                    foreach ($root in $json.roots) {
                        $r = [System.IO.Path]::GetFullPath([string]$root)
                        $dirs += $r
                        $dirs += [System.IO.Path]::GetDirectoryName($r)
                        $dirs += [System.IO.Path]::GetDirectoryName([System.IO.Path]::GetDirectoryName($r))
                    }
                }
                $dirs += (Join-Path $script:BaseDir "..\..\out\cli-release")
                $dirs += "D:\project\lang\SlangAllInOne\out\cli-release"
                $dirs += "D:\project\test\slang"
                $cands = @()
                foreach ($d in ($dirs | Select-Object -Unique)) { $cands += (Join-Path $d "slang.exe") }
                $candidates = @()
                foreach ($c in $cands) { $candidates += @{ path = $c; exists = (Test-Path $c) } }
                $found = $null
                foreach ($c in $candidates) { if ($c.exists) { $found = $c.path; break } }
                $out = @{ ok = $true; found = $found; candidates = $candidates }
            }
            "/config" {
                $sp = [string]$json.slangPath
                if ($sp -and (Test-Path $sp)) {
                    $script:SlangPath = $sp
                    $spm = Join-Path (Split-Path $sp) "spm.exe"
                    $script:SpmPath = $null
                    if (Test-Path $spm) { $script:SpmPath = $spm }
                    $out = @{ ok = $true; slangPath = $script:SlangPath; spmPath = $script:SpmPath }
                } else {
                    $out = @{ ok = $false; error = "slangPath 不存在：$sp" }
                }
            }
            "/copy" {
                $src = [string]$json.src; $dest = [string]$json.dest
                if ($src -and $dest -and (Test-Path $src)) {
                    $destDir = Split-Path $dest
                    if ($destDir -and -not (Test-Path $destDir)) { New-Item -ItemType Directory -Force -Path $destDir | Out-Null }
                    Copy-Item -LiteralPath $src -Destination $dest -Force
                    $out = @{ ok = $true }
                } else { $out = @{ ok = $false; error = "src 不存在或 dest 为空" } }
            }
            "/exists" {
                $out = @{ ok = $true; exists = (Test-Path ([string]$json.path)) }
            }
            default { $out = @{ ok = $false; error = "not found" } }
        }

        Send-Json $res $out
    } catch {
        try { Send-Json $res @{ ok = $false; error = $_.Exception.Message } } catch {}
    } finally {
        try { $res.OutputStream.Close() } catch {}
    }
}
