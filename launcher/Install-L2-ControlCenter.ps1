# Install L2J Control Center into D:\TT2AYWScjg\launcher
$ErrorActionPreference = 'Stop'
$source = Join-Path $PSScriptRoot 'launcher'
$target = 'D:\TT2AYWScjg\launcher'
if (-not (Test-Path -LiteralPath (Join-Path $source 'L2-ControlCenter.ps1'))) {
    throw "找不到安裝來源：$source。請從 GitHub 專案根目錄執行本安裝程式。"
}
New-Item -ItemType Directory -Path $target -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $source 'L2-ControlCenter.ps1') -Destination $target -Force
Copy-Item -LiteralPath (Join-Path $source 'Sync-L2Updates.ps1') -Destination $target -Force
Copy-Item -LiteralPath (Join-Path $source 'Start-L2-ControlCenter.vbs') -Destination $target -Force
New-Item -ItemType Directory -Path (Join-Path $target 'logs') -Force | Out-Null
$desktop = [Environment]::GetFolderPath('Desktop')
$shortcutPath = Join-Path $desktop 'L2J 伺服器控制中心.lnk'
$ws = New-Object -ComObject WScript.Shell
$link = $ws.CreateShortcut($shortcutPath)
$link.TargetPath = Join-Path $target 'Start-L2-ControlCenter.vbs'
$link.WorkingDirectory = $target
$link.Description = 'L2J Mobius High Five 伺服器控制中心'
$link.Save()
Write-Host "安裝完成：$shortcutPath" -ForegroundColor Green
Write-Host '本次只安裝控制中心檔案，不會啟動或停止伺服器。'
