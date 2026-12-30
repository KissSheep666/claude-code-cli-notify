' ccfocus:// URL-protocol launcher: run focus.ps1 (same folder) completely hidden.
' Usage: wscript.exe //nologo focus.vbs "ccfocus://focus?hwnd=123456"
Option Explicit
Dim u, fso, dir, cmd
If WScript.Arguments.Count = 0 Then WScript.Quit
u = WScript.Arguments(0)
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & dir & "\focus.ps1"" """ & u & """"
CreateObject("WScript.Shell").Run cmd, 0, False
