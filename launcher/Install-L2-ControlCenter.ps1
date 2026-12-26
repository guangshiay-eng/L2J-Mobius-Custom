# Install L2J Control Center into D:\\TT2AYWScjg\\launcher
$ErrorActionPreference = 'Stop'
$source = $PSScriptRoot
$target = 'D:\\TT2AYWScjg\\launcher'

if (-not (Test-Path -LiteralPath (Join-Path $source 'L2-ControlCenter.ps1'))) {
    throw "Installer source is incomplete: $source"
}
if (-not (Test-Path -LiteralPath (Join-Path $source 'Sync-L2Updates.ps1'))) {
    throw "Missing Sync-L2Updates.ps1 in: $source"
}
if (-not (Test-Path -LiteralPath (Join-Path $source 'Start-L2-ControlCenter.vbs'))) {
    throw "Missing Start-L2-ControlCenter.vbs in: $source"
}

New-Item -ItemType Directory -Path $target -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $source 'L2-ControlCenter.ps1') -Destination $target -Force
Copy-Item -LiteralPath (Join-Path $source 'Sync-L2Updates.ps1') -Destination $target -Force
Copy-Item -LiteralPath (Join-Path $source 'Start-L2-ControlCenter.vbs') -Destination $target -Force
New-Item -ItemType Directory -Path (Join-Path $target 'logs') -Force | Out-Null

$desktop = [Environment]::GetFolderPath('Desktop')
$shortcutPath = Join-Path $desktop 'L2J Control Center.lnk'
$ws = New-Object -ComObject WScript.Shell
$link = $ws.CreateShortcut($shortcutPath)
$link.TargetPath = Join-Path $target 'Start-L2-ControlCenter.vbs'
$link.WorkingDirectory = $target
$link.Description = 'L2J Mobius High Five Control Center'
$link.Save()

Write-Host "Installation complete: $shortcutPath" -ForegroundColor Green
Write-Host 'Only launcher files were installed. The server was not started or stopped.'
