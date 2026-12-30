# Toast worker: show a Windows toast (WinRT) for a finished Claude Code turn.
# Title includes the session window name (aiTitle from transcript) so multiple
# Claude Code windows can be told apart. Clicking the toast activates the
# "ccfocus" protocol, which brings that window to the front (focus.ps1).
param([string]$JsonFile)

$ErrorActionPreference = 'SilentlyContinue'
$toastLog = Join-Path $env:TEMP 'cc-toast-log.txt'
function LogToast([string]$m) {
    try {
        if ((Test-Path -LiteralPath $toastLog) -and ((Get-Item -LiteralPath $toastLog).Length -gt 131072)) {
            $tail = Get-Content -LiteralPath $toastLog -Tail 200 -Encoding UTF8 -ErrorAction SilentlyContinue
            [IO.File]::WriteAllLines($toastLog, [string[]]$tail, (New-Object System.Text.UTF8Encoding($false)))
        }
        Add-Content -Path $toastLog -Encoding UTF8 -Value ((Get-Date).ToString('HH:mm:ss.fff') + ' ' + $m)
    } catch {}
}

$raw = ''
try { $raw = [IO.File]::ReadAllText($JsonFile, [Text.Encoding]::UTF8) } catch {}
try { Remove-Item -LiteralPath $JsonFile -Force } catch {}

$j = $null
if ($raw) { try { $j = $raw | ConvertFrom-Json } catch {} }

$cwd = ''; $tp = ''; $lastMsg = ''; $ntype = ''
if ($j) {
    if ($j.cwd) { $cwd = [string]$j.cwd }
    if ($j.transcript_path) { $tp = [string]$j.transcript_path }
    if ($j.last_assistant_message) { $lastMsg = [string]$j.last_assistant_message }
    elseif ($j.message) { $lastMsg = [string]$j.message }   # Notification hook payload
    if ($j.notification_type) { $ntype = [string]$j.notification_type }
}

# session title from transcript: a user /rename wins (custom-title), else the auto ai-title
$title = ''
if ($tp -and (Test-Path -LiteralPath $tp)) {
    try {
        $tail = Get-Content -LiteralPath $tp -Tail 800 -Encoding UTF8 -ErrorAction SilentlyContinue
        $aiTitle = ''; $customTitle = ''
        for ($i = $tail.Count - 1; $i -ge 0; $i--) {
            $line = $tail[$i]
            if ($line -notmatch '"ai-title"' -and $line -notmatch '"custom-title"') { continue }
            try {
                $o = $line | ConvertFrom-Json
                if (-not $customTitle -and $o.customTitle) { $customTitle = [string]$o.customTitle }
                if (-not $aiTitle -and $o.aiTitle) { $aiTitle = [string]$o.aiTitle }
                if ($aiTitle -and $customTitle) { break }
            } catch {}
        }
        if ($customTitle) { $title = $customTitle } else { $title = $aiTitle }
    } catch {}
}
$dirName = ''
if ($cwd) { try { $dirName = Split-Path -Leaf ([string]$cwd).TrimEnd('\','/') } catch {} }
if (-not $title) { $title = $dirName }
if (-not $title) { $title = 'Claude Code' }

$text = 'Task finished'
if ($lastMsg) {
    $m = ($lastMsg -replace '\s+', ' ').Trim()
    if ($m.Length -gt 120) { $m = $m.Substring(0, 120) + '...' }
    if ($m) { $text = $m }
}
if ($ntype -eq 'permission_prompt') { $text = '等待授权 - ' + $text }
elseif ($ntype -eq 'idle_prompt') { $text = '等待输入 - ' + $text }

# --- locate the terminal window: match a visible top-level window whose title
# contains the session aiTitle (Claude Code sets the terminal title from it) ---
Add-Type @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class CcWin {
    public delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc p, IntPtr l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder sb, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder sb, int n);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool f);
    [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
    public static List<string> VisibleTitles() {
        var r = new List<string>();
        EnumWindows((h, l) => {
            if (IsWindowVisible(h)) {
                var sb = new StringBuilder(512); GetWindowText(h, sb, 512);
                var t = sb.ToString().Trim();
                if (t.Length > 0) {
                    var cb = new StringBuilder(256); GetClassName(h, cb, 256);
                    r.Add(h.ToString() + "\u0001" + cb.ToString() + "\u0001" + t);
                }
            }
            return true;
        }, IntPtr.Zero);
        return r;
    }
    public static void Focus(IntPtr h) {
        if (h == IntPtr.Zero || !IsWindow(h)) return;
        if (IsIconic(h)) ShowWindow(h, 9);
        try {
            uint fgPid; uint fgTid = GetWindowThreadProcessId(GetForegroundWindow(), out fgPid);
            uint cur = GetCurrentThreadId();
            AttachThreadInput(cur, fgTid, true);
            BringWindowToTop(h); SetForegroundWindow(h);
            AttachThreadInput(cur, fgTid, false);
        } catch { SetForegroundWindow(h); }
    }
}
"@

$script:hwnd = [IntPtr]::Zero
$needle = ''
if ($title) {
    $needle = ($title -replace '\s+', ' ').Trim()
    if ($needle.Length -gt 24) { $needle = $needle.Substring(0, 24) }
}
# Prefer terminal windows (Windows Terminal, conhost, mintty) over any other window whose
# title happens to contain the same text (editor docs, browser tabs, ...).
$termClasses = @('CASCADIA_HOSTING_WINDOW_CLASS', 'ConsoleWindowClass', 'mintty')
function Find-Hwnd([string]$ndl, [bool]$termOnly) {
    try {
        foreach ($row in [CcWin]::VisibleTitles()) {
            $parts = $row -split [string][char]1, 3
            if ($parts.Count -lt 3) { continue }
            if ($termOnly -and ($termClasses -notcontains $parts[1])) { continue }
            if ($parts[2].Contains($ndl)) { return [IntPtr][long]$parts[0] }
        }
    } catch {}
    return [IntPtr]::Zero
}
if ($needle) {
    $script:hwnd = Find-Hwnd $needle $true
    if ($script:hwnd -eq [IntPtr]::Zero) { $script:hwnd = Find-Hwnd $needle $false }
    if ($script:hwnd -eq [IntPtr]::Zero) {
        # fallback: shorter needle
        $short = $needle.Substring(0, [Math]::Min(8, $needle.Length))
        $script:hwnd = Find-Hwnd $short $true
        if ($script:hwnd -eq [IntPtr]::Zero) { $script:hwnd = Find-Hwnd $short $false }
    }
}



# fallback: walk the parent process chain and pick the first visible main window
if ($script:hwnd -eq [IntPtr]::Zero) {
    try {
        $cur = $PID
        for ($i = 0; $i -lt 12; $i++) {
            $proc = Get-Process -Id $cur -ErrorAction SilentlyContinue
            if ($proc -and $proc.MainWindowHandle -ne [IntPtr]::Zero) { $script:hwnd = $proc.MainWindowHandle; break }
            $wp = Get-CimInstance Win32_Process -Filter ("ProcessId=" + $cur) -ErrorAction SilentlyContinue
            if (-not $wp) { break }
            $cur = [int]$wp.ParentProcessId
            if ($cur -le 0 -or $cur -eq $PID) { break }
        }
    } catch {}
}
LogToast ('title=' + $title + ' hwnd=' + $script:hwnd)

# --- show WinRT toast; clicking launches ccfocus://focus?hwnd=... ---
function XmlEscape([string]$s) {
    if ($null -eq $s) { return '' }
    return $s.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('"', '&quot;').Replace("'", '&apos;')
}

$toastTitle = 'Claude Code - ' + $title
$launch = 'ccfocus://focus?hwnd=' + $script:hwnd.ToString()

$xmlText = @"
<toast activationType="protocol" launch="$(XmlEscape $launch)">
  <visual>
    <binding template="ToastGeneric">
      <text>$(XmlEscape $toastTitle)</text>
      <text>$(XmlEscape $text)</text>
    </binding>
  </visual>
</toast>
"@

try {
    [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
    [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null
    $doc = New-Object Windows.Data.Xml.Dom.XmlDocument
    $doc.LoadXml($xmlText)
    $toast = New-Object Windows.UI.Notifications.ToastNotification $doc
    $appId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
    [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId).Show($toast)
    LogToast ('  winrt ok launch=' + $launch)
} catch {
    LogToast ('  winrt FAILED: ' + $_.Exception.Message)
    # fallback: legacy balloon (no click-to-focus)
    try {
        Add-Type -AssemblyName System.Windows.Forms
        Add-Type -AssemblyName System.Drawing
        $ni = New-Object System.Windows.Forms.NotifyIcon
        $ni.Icon = [System.Drawing.SystemIcons]::Information
        $ni.BalloonTipTitle = $toastTitle
        $ni.BalloonTipText = $text
        $ni.Visible = $true
        $ni.ShowBalloonTip(5000)
        Start-Sleep -Seconds 5
        $ni.Dispose()
    } catch {}
}
exit 0
