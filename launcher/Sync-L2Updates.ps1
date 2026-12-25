# L2J Safe Sync - downloads approved game data from the private GitHub repository.
# Does not change server configs, database files, JARs, libraries, or player data.
$ErrorActionPreference = 'Stop'

$RepoUrl = 'https://github.com/guangshiay-eng/L2J-Mobius-Custom.git'
$Branch = 'main'
$ServerRoot = 'D:\TT2AYWScjg'
$CacheRoot = Join-Path $env:LOCALAPPDATA 'L2J-Launcher\repository'
$BackupRoot = Join-Path $ServerRoot ('backup\github-sync\' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
$AppliedChanges = New-Object System.Collections.Generic.List[object]
$AllowedRoots = @(
    'game\data\html',
    'game\data\spawns',
    'game\data\stats',
    'game\data\buylists',
    'game\data\multisell',
    'game\data\scripts'
)

function Write-Step([string]$Message) {
    Write-Host ('[' + (Get-Date -Format 'HH:mm:ss') + '] ' + $Message) -ForegroundColor Cyan
}

try {
    if (-not (Test-Path -LiteralPath $ServerRoot -PathType Container)) {
        throw "找不到伺服器目錄：$ServerRoot"
    }
    $git = Get-Command git.exe -ErrorAction SilentlyContinue
    if (-not $git) { throw '找不到 Git for Windows，請先安裝 Git。' }

    # Do not modify files while either server is running.
    $serverProcesses = Get-CimInstance Win32_Process -ErrorAction Stop |
        Where-Object {
            $_.Name -match '^javaw?\.exe$' -and
            $_.CommandLine -match '(?i)(LoginServer|GameServer)'
        }
    if ($serverProcesses) {
        throw '偵測到 LS 或 GS 正在執行。請先正常關閉伺服器，再按同步更新。'
    }

    if (Test-Path -LiteralPath $CacheRoot) {
        if (-not (Test-Path -LiteralPath (Join-Path $CacheRoot '.git'))) {
            throw "更新快取目錄存在但不是 Git 儲存庫：$CacheRoot"
        }
        $status = & git -C $CacheRoot status --porcelain
        if ($LASTEXITCODE -ne 0) { throw '無法檢查更新快取。' }
        if ($status) { throw '更新快取有未提交變更，為避免覆蓋先停止。' }
        Write-Step '檢查 GitHub 更新...'
        & git -C $CacheRoot fetch --prune origin $Branch
        if ($LASTEXITCODE -ne 0) { throw '無法連線私人 GitHub。請確認網路及 GitHub 登入授權。' }
        & git -C $CacheRoot checkout $Branch
        if ($LASTEXITCODE -ne 0) { throw '切換更新分支失敗。' }
        & git -C $CacheRoot reset --hard ("origin/" + $Branch)
        if ($LASTEXITCODE -ne 0) { throw '更新快取失敗。' }
    }
    else {
        Write-Step '首次連線私人 GitHub（可能會要求瀏覽器登入）...'
        New-Item -ItemType Directory -Path (Split-Path $CacheRoot -Parent) -Force | Out-Null
        & git clone --depth 1 --branch $Branch $RepoUrl $CacheRoot
        if ($LASTEXITCODE -ne 0) { throw '無法複製私人儲存庫。請確認 GitHub 登入授權。' }
    }

    $sourceHead = (& git -C $CacheRoot rev-parse HEAD).Trim()
    if ($LASTEXITCODE -ne 0 -or -not $sourceHead) { throw '無法取得 GitHub 版本識別碼。' }

    $changes = New-Object System.Collections.Generic.List[object]
    foreach ($relativeRoot in $AllowedRoots) {
        $sourceRoot = Join-Path $CacheRoot $relativeRoot
        $targetRoot = Join-Path $ServerRoot $relativeRoot
        if (-not (Test-Path -LiteralPath $sourceRoot -PathType Container)) { continue }

        Get-ChildItem -LiteralPath $sourceRoot -File -Recurse | ForEach-Object {
            $relative = $_.FullName.Substring($CacheRoot.Length).TrimStart('\')
            $target = Join-Path $ServerRoot $relative
            $same = $false
            if (Test-Path -LiteralPath $target -PathType Leaf) {
                $same = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash -eq
                        (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
            }
            if (-not $same) {
                $changes.Add([pscustomobject]@{
                    Source = $_.FullName
                    Target = $target
                    Relative = $relative
                })
            }
        }
    }

    if ($changes.Count -eq 0) {
        Write-Host '已是最新版本，沒有需要同步的檔案。' -ForegroundColor Green
        Write-Host "GitHub 版本：$sourceHead"
        exit 0
    }

    Write-Step ("檢查完成：有 {0} 個檔案需要新增或更新。" -f $changes.Count)
    Write-Step '先備份所有將被覆蓋的本機檔案...'
    foreach ($change in $changes) {
        if (Test-Path -LiteralPath $change.Target -PathType Leaf) {
            $backupFile = Join-Path $BackupRoot $change.Relative
            New-Item -ItemType Directory -Path (Split-Path $backupFile -Parent) -Force | Out-Null
            Copy-Item -LiteralPath $change.Target -Destination $backupFile -Force
        }
    }

    Write-Step '備份完成，開始同步核准的遊戲資料...'
    foreach ($change in $changes) {
        $existedBefore = Test-Path -LiteralPath $change.Target -PathType Leaf
        $AppliedChanges.Add([pscustomobject]@{
            Target = $change.Target
            ExistedBefore = $existedBefore
            Backup = if ($existedBefore) { Join-Path $BackupRoot $change.Relative } else { $null }
        })
        New-Item -ItemType Directory -Path (Split-Path $change.Target -Parent) -Force | Out-Null
        Copy-Item -LiteralPath $change.Source -Destination $change.Target -Force
    }

    $manifest = [pscustomobject]@{
        timestamp = (Get-Date).ToString('o')
        github_commit = $sourceHead
        files_updated = $changes.Count
        backup_directory = $BackupRoot
        allowed_roots = $AllowedRoots
    }
    New-Item -ItemType Directory -Path $BackupRoot -Force | Out-Null
    $manifest | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $BackupRoot 'sync-manifest.json') -Encoding UTF8

    Write-Host ''
    Write-Host '同步完成。' -ForegroundColor Green
    Write-Host ("更新檔案：{0}" -f $changes.Count)
    Write-Host ("備份位置：{0}" -f $BackupRoot)
    Write-Host ("GitHub 版本：{0}" -f $sourceHead)
    Write-Host '注意：本工具不會刪除本機多出的檔案，也不會更新設定、JAR、資料庫或玩家資料。'
}
catch {
    # Roll back any partially applied files if a copy or manifest write fails.
    $rollbackItems = @($AppliedChanges)
    for ($i = $rollbackItems.Count - 1; $i -ge 0; $i--) {
        $item = $rollbackItems[$i]
        try {
            if ($item.ExistedBefore -and $item.Backup -and (Test-Path -LiteralPath $item.Backup -PathType Leaf)) {
                Copy-Item -LiteralPath $item.Backup -Destination $item.Target -Force
            }
            elseif (-not $item.ExistedBefore -and (Test-Path -LiteralPath $item.Target -PathType Leaf)) {
                Remove-Item -LiteralPath $item.Target -Force
            }
        } catch {
            Write-Host ("回復檔案失敗，請從備份手動還原：{0}" -f $item.Target) -ForegroundColor Yellow
        }
    }
    Write-Host ''
    Write-Host ('同步已停止：' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}
