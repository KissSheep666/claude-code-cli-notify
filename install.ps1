# claude-code-cli-notify - Windows installer
#
# What it does:
#   1. Copies hooks\* into %USERPROFILE%\.claude\hooks
#   2. Registers the ccfocus:// URL protocol under HKCU (no admin rights needed)
#   3. Adds Stop + Notification hooks to %USERPROFILE%\.claude\settings.json
#      (a backup is written to settings.json.bak-notify)
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -NoSettings
#
param(
    [string]$HooksDir = (Join-Path $env:USERPROFILE '.claude\hooks'),
    [string]$SettingsFile = (Join-Path $env:USERPROFILE '.claude\settings.json'),
    [switch]$NoSettings
)
$ErrorActionPreference = 'Stop'

# 1) copy hooks
$src = Join-Path $PSScriptRoot 'hooks'
New-Item -ItemType Directory -Force -Path $HooksDir | Out-Null
Copy-Item -Path (Join-Path $src '*') -Destination $HooksDir -Force
Write-Host "Copied hooks -> $HooksDir"

# 2) register ccfocus:// (current user only)
$focusVbs = (Join-Path $HooksDir 'focus.vbs') -replace '\\', '/'
$key = 'HKCU:\Software\Classes\ccfocus'
New-Item -Path $key -Force | Out-Null
Set-Item -Path $key -Value 'URL:Claude Code Focus'
New-ItemProperty -Path $key -Name 'URL Protocol' -Value '' -PropertyType String -Force | Out-Null
$cmdKey = Join-Path $key 'shell\open\command'
New-Item -Path $cmdKey -Force | Out-Null
Set-Item -Path $cmdKey -Value ('wscript.exe //nologo "' + $focusVbs + '" "%1"')
Write-Host 'Registered protocol: ccfocus://'

# 3) merge hooks into settings.json
if ($NoSettings) {
    Write-Host 'Skipped settings.json (-NoSettings).'
} elseif (Test-Path -LiteralPath $SettingsFile) {
    Copy-Item -LiteralPath $SettingsFile -Destination ($SettingsFile + '.bak-notify') -Force
    $raw = Get-Content -LiteralPath $SettingsFile -Raw -Encoding UTF8
    $s = $raw | ConvertFrom-Json
    $hookCmd = 'powershell -NoProfile -ExecutionPolicy Bypass -File "' + ((Join-Path $HooksDir 'stop-notify.ps1') -replace '\\', '/') + '"'

    $changed = $false
    if (-not $s.PSObject.Properties.Name.Contains('hooks')) {
        $s | Add-Member -NotePropertyName hooks -NotePropertyValue (New-Object psobject)
    }
    $hooks = $s.hooks
    foreach ($ev in @('Stop', 'Notification')) {
        $exists = $false
        if ($hooks.PSObject.Properties.Name -contains $ev) {
            foreach ($g in @($hooks.$ev)) {
                foreach ($h in @($g.hooks)) {
                    if ([string]$h.command -like '*stop-notify.ps1*') { $exists = $true }
                }
            }
        }
        if ($exists) { continue }
        $entry = [pscustomobject]@{
            hooks = @([pscustomobject]@{ type = 'command'; command = $hookCmd; timeout = 30 })
        }
        if ($hooks.PSObject.Properties.Name -contains $ev) {
            $hooks.$ev = @($hooks.$ev) + @($entry)
        } else {
            $hooks | Add-Member -NotePropertyName $ev -NotePropertyValue @($entry)
        }
        $changed = $true
    }
    if ($changed) {
        $out = $s | ConvertTo-Json -Depth 100
        [IO.File]::WriteAllText($SettingsFile, $out, (New-Object System.Text.UTF8Encoding($false)))
        Write-Host "Updated hooks in $SettingsFile (backup: $SettingsFile.bak-notify)"
    } else {
        Write-Host "Hooks already present in $SettingsFile - nothing to change."
    }
} else {
    Write-Host "No settings file at $SettingsFile - add the hooks manually (see README)."
}

Write-Host ''
Write-Host 'Done. Restart Claude Code (open a new window) and finish a turn to test the toast.'
