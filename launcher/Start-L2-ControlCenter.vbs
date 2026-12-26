Set shell = CreateObject("WScript.Shell")
root = "D:\TT2AYWScjg\launcher"
script = root & "\L2-ControlCenter.ps1"
cmd = "powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & script & """"
shell.Run cmd, 0, False
