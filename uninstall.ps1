# claude-code-cli-notify - Windows uninstaller
#
# Removes what install.ps1 added:
#   - the ccfocus:// protocol (HKCU\Software\Classes\ccfocus)
#   - the Stop / Notification hook entries that point at stop-notify.ps1
#   - the copied files in %USERPROFILE%\.claude\hooks
#
param(
    [string]$HooksDir = (Join-Path $env:USERPROFILE '.claude\hooks'),
    [string]$SettingsFile = (Join-Path $env:USERPROFILE '.claude\settings.json')
)
$ErrorActionPreference = 'SilentlyContinue'

# 1) protocol
Remove-Item -Path 'HKCU:\Software\Classes\ccfocus' -Recurse -Force
Write-Host 'Removed protocol: ccfocus://'

# 2) hook entries in settings.json
if (Test-Path -LiteralPath $SettingsFile) {
    $s = Get-Content -LiteralPath $SettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($s.PSObject.Properties.Name.Contains('hooks')) {
        foreach ($ev in @('Stop', 'Notification')) {
            if ($s.hooks.PSObject.Properties.Name -contains $ev) {
                $keep = @()
                foreach ($g in @($s.hooks.$ev)) {
                    $ours = $false
                    foreach ($h in @($g.hooks)) {
                        if ([string]$h.command -like '*stop-notify.ps1*') { $ours = $true }
                    }
                    if (-not $ours) { $keep += $g }
                }
                if ($keep.Count -eq 0) {
                    $s.hooks.PSObject.Properties.Remove($ev)
                } else {
                    $s.hooks.$ev = $keep
                }
            }
        }
        $out = $s | ConvertTo-Json -Depth 100
        [IO.File]::WriteAllText($SettingsFile, $out, (New-Object System.Text.UTF8Encoding($false)))
        Write-Host "Removed hook entries from $SettingsFile"
    }
}

# 3) copied files
foreach ($f in @('stop-notify.ps1', 'toast-worker.ps1', 'focus.ps1', 'focus.vbs')) {
    $p = Join-Path $HooksDir $f
    if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
}
Write-Host 'Removed hook files.'
