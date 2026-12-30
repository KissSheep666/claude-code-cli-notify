# Stop hook (fast part): save stdin JSON to a temp file and spawn the toast worker.
# Keeps the hook non-blocking. stdin is read as raw UTF-8 bytes: [Console]::In would
# decode with the console code page and garble non-ASCII (Chinese) text.
$ErrorActionPreference = 'SilentlyContinue'
$bytes = @()
try {
    $stdin = [Console]::OpenStandardInput()
    $ms = New-Object System.IO.MemoryStream
    $stdin.CopyTo($ms)
    $bytes = $ms.ToArray()
    $ms.Dispose()
} catch {}
$raw = [System.Text.Encoding]::UTF8.GetString($bytes)
if ($raw.Length -gt 0 -and $raw[0] -eq [char]0xFEFF) { $raw = $raw.Substring(1) }
$tmp = Join-Path $env:TEMP ("cc-stop-" + [guid]::NewGuid().ToString("N") + ".json")
$utf8 = New-Object System.Text.UTF8Encoding($false)
[IO.File]::WriteAllText($tmp, $raw, $utf8)
$worker = Join-Path $PSScriptRoot 'toast-worker.ps1'
Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $worker, $tmp)
exit 0
