# claude-code-cli-notify

English | [简体中文](README.zh-CN.md)

Windows toast notifications for [Claude Code](https://claude.com/claude-code) with click-to-focus.

When a Claude Code session finishes a turn, or is waiting for your permission / input, you get a native Windows toast that shows **which session** it is (its title) and the start of the last message. Clicking the toast **brings that session's terminal window to the front** — without changing where the window sits on screen (snapped, maximized and floating windows keep their exact position and size).

Zero dependencies beyond Windows itself: Windows PowerShell 5.1 and the built-in WinRT toast API. No Node, no npm, no admin rights.

## Features

- Native Windows toast on two hook events:
  - `Stop` — Claude finished its turn
  - `Notification` — Claude is waiting for permission (`等待授权 - ...`) or for input (`等待输入 - ...`)
- Toast title: `Claude Code - <session title>` — the custom title set with `/rename` (`customTitle`) if there is one, otherwise the auto-generated `aiTitle`, both read from the session transcript — so several open windows are easy to tell apart
- Toast body: the first ~120 characters of the last assistant message; non-ASCII text (Chinese etc.) is decoded as UTF-8, no mojibake
- Click-to-focus through a `ccfocus://` URL protocol:
  - looks for a visible top-level window whose title contains the session title, preferring real terminal windows (`CASCADIA_HOSTING_WINDOW_CLASS`, `ConsoleWindowClass`, `mintty`)
  - falls back to an 8-char title prefix, then to the parent process chain
  - restores only minimized windows (`IsIconic` + `SW_RESTORE`); anything else is only raised, never resized or un-snapped
  - launched hidden via `wscript`, so no console window flashes up
- Hooks are non-blocking: the hook only saves the stdin JSON to a temp file and spawns a hidden worker

## How it works

```
Stop / Notification hook (Claude Code)
        |  stdin JSON, UTF-8
        v
stop-notify.ps1        saves %TEMP%\cc-stop-<guid>.json, spawns a hidden worker, exits 0
        v
toast-worker.ps1
  |- reads the last "custom-title" record from the transcript (or "ai-title" if never renamed) -> session title
  |- finds the terminal HWND by window title (EnumWindows + GetWindowText/GetClassName)
  |- shows a WinRT toast whose launch URI is  ccfocus://focus?hwnd=<HWND>
        v  (user clicks the toast)
ccfocus://  ->  wscript focus.vbs  ->  hidden powershell focus.ps1
  |- IsIconic(h) ? ShowWindow(h, SW_RESTORE) : nothing
  |- AttachThreadInput + SetForegroundWindow (+ brief TOPMOST pulse to unlock the foreground lock)
  |- fallback: SwitchToThisWindow
```

## Requirements

- Windows 10 / 11
- Windows PowerShell 5.1 (built into Windows)
- Claude Code with hooks support
- Recommended: Windows Terminal (other terminals work as long as their window title contains the session title)

## Install

```powershell
git clone https://github.com/KissSheep666/claude-code-cli-notify.git
cd claude-code-cli-notify
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

Then restart Claude Code (or just open a new window) so the new hooks are picked up.

What `install.ps1` does:

1. Copies `hooks\*` into `%USERPROFILE%\.claude\hooks`
2. Registers the `ccfocus://` protocol under `HKCU\Software\Classes\ccfocus` (current user only, no admin)
3. Adds `Stop` and `Notification` hook entries to `%USERPROFILE%\.claude\settings.json` (keeps a backup at `settings.json.bak-notify`; pass `-NoSettings` to skip)

### Manual install

If you prefer to wire it up by hand:

1. Copy the four files in `hooks\` to `%USERPROFILE%\.claude\hooks\`
2. Register the protocol:

   ```
   HKCU\Software\Classes\ccfocus                (Default) = "URL:Claude Code Focus"
                                                URL Protocol = ""
   HKCU\Software\Classes\ccfocus\shell\open\command
                                                (Default) = wscript.exe //nologo "C:/Users/<you>/.claude/hooks/focus.vbs" "%1"
   ```

3. Merge these into `%USERPROFILE%\.claude\settings.json`:

   ```json
   {
     "hooks": {
       "Stop": [
         { "hooks": [ { "type": "command", "command": "powershell -NoProfile -ExecutionPolicy Bypass -File \"C:/Users/<you>/.claude/hooks/stop-notify.ps1\"", "timeout": 30 } ] }
       ],
       "Notification": [
         { "hooks": [ { "type": "command", "command": "powershell -NoProfile -ExecutionPolicy Bypass -File \"C:/Users/<you>/.claude/hooks/stop-notify.ps1\"", "timeout": 30 } ] }
       ]
     }
   }
   ```

## Uninstall

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\uninstall.ps1
```

Removes the `ccfocus://` protocol key, the hook entries pointing at `stop-notify.ps1`, and the four copied files.

## Files

| File | Purpose |
| --- | --- |
| `hooks/stop-notify.ps1` | Stop / Notification hook body: reads stdin as UTF-8 bytes, saves it, spawns the worker |
| `hooks/toast-worker.ps1` | Resolves the session title + terminal HWND, shows the WinRT toast |
| `hooks/focus.ps1` | `ccfocus://` handler: brings the given HWND to the foreground |
| `hooks/focus.vbs` | Hidden launcher for `focus.ps1` (used by the protocol registration) |
| `install.ps1` / `uninstall.ps1` | Setup and cleanup |

## Troubleshooting

- Logs: `%TEMP%\cc-toast-log.txt` (`title=... hwnd=...`, `winrt ok launch=...`) and `%TEMP%\cc-focus-log.txt` (`invoke uri=...`, `target=... fgBefore/fgAfter`). Both are trimmed to their last 200 lines once they exceed 128 KB.
- A toast that shows `hwnd=0` still appears, but clicking it does nothing: the terminal window title did not contain the session title. Check the window title.
- `Stop` also fires after `/clear` and `/compact`, so those may produce a toast too.
- Multiple tabs in one Windows Terminal window / several terminal windows: matching is by window title only. If the session sits in an inactive tab of another window, its title is not the window title and the match fails. (A tab-level implementation is a possible future improvement.)
- If Windows Terminal runs elevated ("Run as administrator"), a process started from a toast click runs at medium integrity and UIPI may block it from controlling the window.
- Focus Assist / Do Not Disturb hides toasts into the notification center like any other app.

## License

MIT — see [LICENSE](LICENSE).
