# claude-code-cli-notify

[English](README.md) | 简体中文

给 [Claude Code](https://claude.com/claude-code) 的 Windows 原生气泡通知，点击即可跳转到对应终端窗口。

当 Claude Code 会话完成一轮对话，或正在等你授权 / 等输入时，会弹出一条 Windows 原生通知：标题显示**是哪个会话**（会话标题），正文显示最后一条回复的开头。点击通知会把该会话对应的终端窗口切到前台，**并且不改动窗口在屏幕上的位置**：贴靠、最大化、悬浮状态的窗口都保持原样（位置和大小不变）。

不需要额外依赖，只用 Windows 自带的东西：Windows PowerShell 5.1 + 内置 WinRT Toast API。不依赖 Node/npm，也不需要管理员权限。

## 功能

- 两个 hook 事件触发原生 Windows 通知：
  - `Stop` — 一轮对话结束
  - `Notification` — Claude 正在等授权（正文前缀 `等待授权 - ...`）或等输入（`等待输入 - ...`）
- 通知标题：`Claude Code - <会话标题>`（优先用 `/rename` 设置的自定义标题 `customTitle`，没有则用自动生成的 `aiTitle`，都从 transcript 里读），多个窗口容易区分
- 通知正文：最后一条回复的前 120 个字；中文等非 ASCII 文本按 UTF-8 解码，不乱码
- 通过 `ccfocus://` 协议实现点击聚焦：
  - 在可见顶层窗口里找标题包含会话名的窗口，优先匹配终端窗口（`CASCADIA_HOSTING_WINDOW_CLASS`、`ConsoleWindowClass`、`mintty`）
  - 找不到时用 8 字前缀再找一次，最后回退到父进程链
  - 只有最小化的窗口才会 `IsIconic` + `SW_RESTORE` 还原；其他情况只置前，不改大小、不取消贴靠
  - 通过 `wscript` 隐藏启动，不会闪黑框
- hook 不阻塞：hook 本身只把 stdin JSON 存成临时文件、拉起隐藏 worker 后立即退出

## 工作流程

```
Stop / Notification hook（Claude Code）
        |  stdin JSON，UTF-8
        v
stop-notify.ps1        把 %TEMP%\cc-stop-<guid>.json 落盘，拉起隐藏 worker，退出 0
        v
toast-worker.ps1
  |- 从 transcript 读最后一条 "custom-title" 记录（没改过名则用 "ai-title"） -> 会话标题
  |- 按窗口标题找终端 HWND（EnumWindows + GetWindowText/GetClassName）
  |- 显示 WinRT toast，点击后 launch = ccfocus://focus?hwnd=<HWND>
        v  （用户点击通知）
ccfocus://  ->  wscript focus.vbs  ->  隐藏的 powershell focus.ps1
  |- 仅当 IsIconic(h) 时 ShowWindow(h, SW_RESTORE)，其余不动窗口状态
  |- AttachThreadInput + SetForegroundWindow（+ 短暂 TOPMOST 解前台锁）
  |- 兜底：SwitchToThisWindow
```

## 环境要求

- Windows 10 / 11
- Windows PowerShell 5.1（Windows 自带）
- 支持 hooks 的 Claude Code
- 推荐 Windows Terminal（其他终端也可以，只要窗口标题里含会话标题）

## 安装

```powershell
git clone https://github.com/KissSheep666/claude-code-cli-notify.git
cd claude-code-cli-notify
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

然后重启 Claude Code（或新开一个窗口）让新 hook 生效。

`install.ps1` 做的事：

1. 把 `hooks\*` 复制到 `%USERPROFILE%\.claude\hooks`
2. 在 `HKCU\Software\Classes\ccfocus` 注册 `ccfocus://` 协议（当前用户，无需管理员）
3. 把 `Stop` 和 `Notification` hook 写入 `%USERPROFILE%\.claude\settings.json`（会备份为 `settings.json.bak-notify`；加 `-NoSettings` 可跳过）

### 手动安装

1. 把 `hooks\` 下四个文件复制到 `%USERPROFILE%\.claude\hooks\`
2. 注册协议：

   ```
   HKCU\Software\Classes\ccfocus                (Default) = "URL:Claude Code Focus"
                                                URL Protocol = ""
   HKCU\Software\Classes\ccfocus\shell\open\command
                                                (Default) = wscript.exe //nologo "C:/Users/<you>/.claude/hooks/focus.vbs" "%1"
   ```

3. 把下面内容合并进 `%USERPROFILE%\.claude\settings.json`：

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

## 卸载

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\uninstall.ps1
```

删除 `ccfocus://` 协议键、settings 里指向 `stop-notify.ps1` 的 hook 条目，以及复制过去的四个文件。

## 文件说明

| 文件 | 作用 |
| --- | --- |
| `hooks/stop-notify.ps1` | Stop / Notification hook 入口：按 UTF-8 读 stdin 存盘，拉起 worker |
| `hooks/toast-worker.ps1` | 解析会话标题 + 终端 HWND，显示 WinRT toast |
| `hooks/focus.ps1` | `ccfocus://` 处理：把给定 HWND 切到前台 |
| `hooks/focus.vbs` | `focus.ps1` 的隐藏启动器（协议注册用） |
| `install.ps1` / `uninstall.ps1` | 安装 / 卸载 |

## 常见问题

- 日志：`%TEMP%\cc-toast-log.txt`（`title=... hwnd=...`、`winrt ok launch=...`）和 `%TEMP%\cc-focus-log.txt`（`invoke uri=...`、`target=... fgBefore/fgAfter`）。文件超过 128 KB 时自动截到最近 200 行。
- 通知里 `hwnd=0` 时通知照常弹，但点了没反应：窗口标题里没匹配到会话名，确认一下终端窗口标题。
- `/clear`、`/compact` 之后也会触发 `Stop`，所以也可能弹一条。
- 同一个 Windows Terminal 窗口里开多个 tab，或多个终端窗口时：目前只按窗口标题匹配。如果会话在另一个窗口的非活动 tab 里，窗口标题不是它的标题，就会匹配失败（tab 级聚焦是后续可做的改进）。
- 如果终端以管理员身份运行，通知点击拉起的进程是 medium integrity，UIPI 可能拦住它控制窗口。
- 专注助手 / 勿扰模式会把通知收进通知中心，和其他应用一样。

## 许可

MIT — 见 [LICENSE](LICENSE)。
