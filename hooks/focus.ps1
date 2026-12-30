# ccfocus protocol handler: focus the terminal window whose HWND is in the URI.
# Invoked by clicking a toast: ccfocus://focus?hwnd=123456
param([string]$Uri)

$ErrorActionPreference = 'SilentlyContinue'
function Log([string]$m) {
    try {
        $p = Join-Path $env:TEMP 'cc-focus-log.txt'
        if ((Test-Path -LiteralPath $p) -and ((Get-Item -LiteralPath $p).Length -gt 131072)) {
            $tail = Get-Content -LiteralPath $p -Tail 200 -Encoding UTF8 -ErrorAction SilentlyContinue
            [IO.File]::WriteAllLines($p, [string[]]$tail, (New-Object System.Text.UTF8Encoding($false)))
        }
        Add-Content -Path $p -Value ((Get-Date).ToString('HH:mm:ss.fff') + ' ' + $m) -Encoding UTF8
    } catch {}
}
Log ("invoke uri=" + $Uri)
$hwnd = [IntPtr]::Zero
$m = [regex]::Match([string]$Uri, 'hwnd=(\d+)')
if ($m.Success) {
    try { $hwnd = [IntPtr][long]$m.Groups[1].Value } catch {}
}

if ($hwnd -ne [IntPtr]::Zero) {
    Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class CcFocusWin {
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool f);
    [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    [DllImport("user32.dll")] public static extern bool SwitchToThisWindow(IntPtr h, bool altTab);
    [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
    public static void Focus(IntPtr h) {
        if (h == IntPtr.Zero || !IsWindow(h)) return;
        if (IsIconic(h)) ShowWindow(h, 9); // SW_RESTORE only when minimized; never un-snap a snapped window
        // Alt key press unlocks the foreground lock for the calling process.
        keybd_event(0x12, 0, 0, UIntPtr.Zero);
        try {
            // briefly toggle topmost so the window comes above others
            SetWindowPos(h, new IntPtr(-1), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0040); // TOPMOST
            SetWindowPos(h, new IntPtr(-2), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0040); // NOTOPMOST
            uint fgp; uint fgt = GetWindowThreadProcessId(GetForegroundWindow(), out fgp);
            uint cur = GetCurrentThreadId();
            AttachThreadInput(cur, fgt, true);
            BringWindowToTop(h);
            SetForegroundWindow(h);
            AttachThreadInput(cur, fgt, false);
        } catch { SetForegroundWindow(h); }
        keybd_event(0x12, 0, 2, UIntPtr.Zero);
        if (GetForegroundWindow() != h) SwitchToThisWindow(h, true);
    }
}
"@
    Log ("target=" + $hwnd + " isWindow=" + [CcFocusWin]::IsWindow($hwnd) + " fgBefore=" + [CcFocusWin]::GetForegroundWindow())
    [CcFocusWin]::Focus($hwnd)
    Log ("fgAfter=" + [CcFocusWin]::GetForegroundWindow())
}
exit 0
