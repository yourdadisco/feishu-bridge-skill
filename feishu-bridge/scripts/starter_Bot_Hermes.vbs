Set WshShell = CreateObject("WScript.Shell")
' 2 = Minimized window (has console, preserves encoding)
WshShell.Run "powershell -ExecutionPolicy Bypass -File ""C:\feishu-bridge\runner_Bot_Hermes.ps1""", 2, False