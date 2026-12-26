# L2J Mobius High Five Control Center - Windows PowerShell 5.1
$ErrorActionPreference = 'Stop'
$Root = 'D:\TT2AYWScjg'
$LaunchDir = Join-Path $Root 'launcher'
$LogDir = Join-Path $LaunchDir 'logs'
$Java = Join-Path $Root 'jdk-25.0.4\bin\java.exe'
$Sync = Join-Path $LaunchDir 'Sync-L2Updates.ps1'
$Client = Join-Path $Root 'client\System_tw\L2.exe'
$MySqlExe = Join-Path $Root 'NapMysqlTool\\mysql-8.0.39-winx64\\bin\\mysqld.exe'
$MySqlIni = Join-Path $Root 'NapMysqlTool\\mysql-8.0.39-winx64\\my.ini'
$MySqlPort = 3306
$script:MySQL = $null
$script:LS = $null
$script:GS = $null
$script:ManualLS = $false
$script:ManualGS = $false
$script:LSRestart = $null
$script:GSRestart = $null
$script:Closing = $false
New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

function Log([string]$Message) {
    $line = '[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $Message
    Add-Content -LiteralPath (Join-Path $LogDir 'control-center.log') -Value $line -Encoding UTF8
    if ($script:LogBox -and -not $script:LogBox.IsDisposed) {
        if ($script:LogBox.InvokeRequired) {
            $null = $script:LogBox.BeginInvoke([Action]{ $script:LogBox.AppendText($line + [Environment]::NewLine) })
        } else { $script:LogBox.AppendText($line + [Environment]::NewLine) }
    }
}
function Get-External([string]$JarName) {
    @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -match '^javaw?\.exe$' -and $_.CommandLine -like ('*' + $JarName + '*')
    })
}
function Start-Server([string]$Kind) {
    $jarName = if ($Kind -eq 'LS') { 'LoginServer.jar' } else { 'GameServer.jar' }
    $existing = Get-External $jarName
    if ($existing.Count -gt 0) { throw "$Kind 已經在執行（PID=$($existing[0].ProcessId)），避免重複啟動。" }
    if (-not (Test-Path -LiteralPath $Java)) { throw "找不到 Java：$Java" }

    if ($Kind -eq 'LS') {
        $work = Join-Path $Root 'login'
        $cfg = Join-Path $work 'java.cfg'
        $jar = '..\libs\LoginServer.jar'
        $logFile = Join-Path $LogDir 'loginserver-console.log'
    } else {
        $work = Join-Path $Root 'game'
        $cfg = Join-Path $work 'java.cfg'
        $jar = '..\libs\GameServer.jar'
        $logFile = Join-Path $LogDir 'gameserver-console.log'
    }
    if (-not (Test-Path -LiteralPath $cfg)) { throw "找不到參數檔：$cfg" }
    $javaArgs = @((Get-Content -LiteralPath $cfg -Raw).Trim() -split '\s+' | Where-Object { $_ })
    if ($Kind -eq 'GS') { $javaArgs += @('-Dbind.address=127.0.0.1','-Djava.net.preferIPv4Stack=true') }
    $javaArgs += @('-jar',$jar)
    $quoted = foreach ($arg in $javaArgs) {
        if ($arg -match '\s') { '"' + ($arg -replace '"','\"') + '"' } else { $arg }
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Java
    $psi.Arguments = $quoted -join ' '
    $psi.WorkingDirectory = $work
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    # PowerShell 5.1 的 .NET 非同步輸出事件回呼可能在沒有 Runspace 的背景執行緒執行，
    # 觸發 ScriptBlock.GetContextFromTLS 並使整個控制中心崩潰。
    # LS/GS 自己會寫入 login\log 與 game\log，因此不在此掛 PowerShell 輸出事件。
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $false
    $psi.RedirectStandardError = $false
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    if (-not $p.Start()) { throw "$Kind 啟動失敗。" }
    Log "$Kind 已啟動，PID=$($p.Id)。伺服器詳細輸出請查看 $work\log。"
    return $p
}
function Test-MySQLReady {
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $async = $client.BeginConnect('127.0.0.1',$MySqlPort,$null,$null)
        if (-not $async.AsyncWaitHandle.WaitOne(500)) { return $false }
        $client.EndConnect($async)
        return $true
    } catch { return $false }
    finally { $client.Close() }
}
function Start-MySQLService {
    if (Test-MySQLReady) {
        Log "MySQL 已在連接埠 $MySqlPort 回應；沿用現有資料庫程序。"
        return
    }
    if (-not (Test-Path -LiteralPath $MySqlExe)) { throw "找不到 MySQL 主程式：$MySqlExe" }
    if (-not (Test-Path -LiteralPath $MySqlIni)) { throw "找不到 MySQL 設定檔：$MySqlIni" }
    $external = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -ieq 'mysqld.exe' -and $_.CommandLine -like '*mysql-8.0.39-winx64*'
    })
    if ($external.Count -gt 0) {
        Log '偵測到 MySQL 程序，等待資料庫就緒...'
    } else {
        $logFile = Join-Path $LogDir 'mysql-console.log'
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $MySqlExe
        $psi.Arguments = '--defaults-file="' + $MySqlIni + '" --console'
        $psi.WorkingDirectory = Split-Path -Parent $MySqlExe
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        # 不使用 PowerShell 非同步輸出事件，避免背景執行緒呼叫 ScriptBlock 時造成 PS 5.1 崩潰。
        $psi.RedirectStandardOutput = $false
        $psi.RedirectStandardError = $false
        $p = New-Object System.Diagnostics.Process
        $p.StartInfo = $psi
        if (-not $p.Start()) { throw 'MySQL 啟動程序失敗。' }
        $script:MySQL = $p
        Log "已啟動隨附 MySQL 8.0.39，PID=$($p.Id)。"
    }
    $deadline = (Get-Date).AddSeconds(60)
    do {
        Start-Sleep -Milliseconds 1000
        if ($script:MySQL -and $script:MySQL.HasExited) {
            throw "MySQL 啟動後立即結束，ExitCode=$($script:MySQL.ExitCode)。請查看 launcher\\logs\\mysql-console.log。"
        }
        if (Test-MySQLReady) {
            Log "MySQL 8.0.39 已就緒（連接埠 $MySqlPort）。"
            return
        }
    } while ((Get-Date) -lt $deadline)
    throw '等待 MySQL 8.0.39 就緒逾時（60 秒）。請查看 launcher\\logs\\mysql-console.log；未啟動 LS／GS。'
}
function Start-LS {
    $script:ManualLS = $false
    if (Test-ServerRunning 'LS') {
        $external = Get-External 'LoginServer.jar' | Select-Object -First 1
        $pidText = if ($external) { $external.ProcessId } else { '連接埠已被占用' }
        Log "LS 已在運作（$pidText），略過啟動，避免 9016／2106 重複綁定。"
        $script:LSRestart = $null
        return $null
    }
    $script:LS = Start-Server 'LS'
    $script:LSRestart = $null
    return $script:LS
}
function Start-GS {
    $script:ManualGS = $false
    if (Test-ServerRunning 'GS') {
        $external = Get-External 'GameServer.jar' | Select-Object -First 1
        $pidText = if ($external) { $external.ProcessId } else { '連接埠已被占用' }
        Log "GS 已在運作（$pidText），略過啟動，避免 7777 重複綁定。"
        $script:GSRestart = $null
        return $null
    }
    $script:GS = Start-Server 'GS'
    $script:GSRestart = $null
    return $script:GS
}
function Stop-One([string]$Kind) {
    $p = if ($Kind -eq 'GS') { $script:GS } else { $script:LS }
    if ($Kind -eq 'GS') { $script:ManualGS = $true } else { $script:ManualLS = $true }
    if (-not $p) {
        $jarName = if ($Kind -eq 'GS') { 'GameServer.jar' } else { 'LoginServer.jar' }
        if ((Get-External $jarName).Count -gt 0) {
            Log "$Kind 是由其他啟動器啟動；不會強制終止外部程序。"
            return $false
        }
        Log "$Kind 目前沒有執行。"
        return $true
    }
    if ($p.HasExited) { Log "$Kind 已經停止。"; return $true }
    try {
        Log "傳送 shutdown 給 $Kind，等待最多 45 秒..."
        $p.StandardInput.WriteLine('shutdown')
        $p.StandardInput.Flush()
        if ($p.WaitForExit(45000)) {
            Log "$Kind 已結束，ExitCode=$($p.ExitCode)。"
            return $true
        }
        Log "$Kind 未確認正常停止；為保護資料，不會強制終止。"
        return $false
    } catch {
        Log "$Kind 停止失敗：$($_.Exception.Message)。沒有強制終止。"
        return $false
    }
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'L2J Mobius - 伺服器控制中心'
$form.Size = New-Object System.Drawing.Size(720,520)
$form.MinimumSize = New-Object System.Drawing.Size(720,520)
$form.StartPosition = 'CenterScreen'
$form.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',10)
$form.BackColor = [System.Drawing.Color]::FromArgb(245,247,250)

$heading = New-Object System.Windows.Forms.Label
$heading.Text = 'LINEAGE II  |  HIGH FIVE'
$heading.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',17,[System.Drawing.FontStyle]::Bold)
$heading.Location = New-Object System.Drawing.Point(22,18)
$heading.Size = New-Object System.Drawing.Size(650,36)
$form.Controls.Add($heading)

$script:Status = New-Object System.Windows.Forms.Label
$script:Status.Location = New-Object System.Drawing.Point(25,75)
$script:Status.Size = New-Object System.Drawing.Size(650,30)
$script:Status.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',11,[System.Drawing.FontStyle]::Bold)
$form.Controls.Add($script:Status)

$specs = @(
    @{Text='同步更新';Name='sync';X=25},
    @{Text='啟動伺服器';Name='start';X=185},
    @{Text='安全停止';Name='stop';X=345},
    @{Text='啟動遊戲';Name='client';X=505}
)
foreach ($spec in $specs) {
    $button = New-Object System.Windows.Forms.Button
    $button.Text = $spec.Text
    $button.Name = $spec.Name
    $button.Location = New-Object System.Drawing.Point($spec.X,125)
    $button.Size = New-Object System.Drawing.Size(150,48)
    $button.FlatStyle = 'Flat'
    $button.BackColor = [System.Drawing.Color]::White
    $button.Add_Click({
        param($sender,$eventArgs)
        switch ($sender.Name) {
            'sync' {
                if (($script:LS -and -not $script:LS.HasExited) -or ($script:GS -and -not $script:GS.HasExited) -or
                    (Get-External 'LoginServer.jar').Count -gt 0 -or (Get-External 'GameServer.jar').Count -gt 0) {
                    [System.Windows.Forms.MessageBox]::Show('請先停止 LS／GS，再執行更新。','安全檢查') | Out-Null
                    return
                }
                if (-not (Test-Path -LiteralPath $Sync)) {
                    [System.Windows.Forms.MessageBox]::Show("找不到更新程式：$Sync",'錯誤') | Out-Null
                    return
                }
                Log '開始 GitHub 安全同步...'
                $out = Join-Path $LogDir 'sync-last.log'
                $err = Join-Path $LogDir 'sync-error.log'
                $argsLine = '-NoProfile -ExecutionPolicy Bypass -File "' + $Sync + '"'
                $child = Start-Process -FilePath 'powershell.exe' -ArgumentList $argsLine -Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError $err
                if (Test-Path $out) { Get-Content $out | ForEach-Object { Log $_ } }
                if (Test-Path $err) { Get-Content $err | ForEach-Object { Log ('[錯誤] ' + $_) } }
                if ($child.ExitCode -eq 0) { [System.Windows.Forms.MessageBox]::Show('同步程序已完成，請查看紀錄。','同步更新') | Out-Null }
                else { [System.Windows.Forms.MessageBox]::Show("同步未完成，錯誤代碼 $($child.ExitCode)。請查看 launcher\logs。",'同步更新') | Out-Null }
            }
            'start' {
                try {
                    Start-MySQLService
                    Start-Sleep -Seconds 2
                    Start-LS
                    Start-Sleep -Seconds 3
                    Start-GS
                } catch {
                    Log "啟動失敗：$($_.Exception.Message)"
                    [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'啟動失敗') | Out-Null
                }
            }
            'stop' {
                $gsOk = Stop-One 'GS'
                $lsOk = Stop-One 'LS'
                if (-not ($gsOk -and $lsOk)) {
                    [System.Windows.Forms.MessageBox]::Show('至少一個伺服器未確認正常停止；沒有強制結束程序。請查看紀錄。','安全停止') | Out-Null
                }
            }
            'client' {
                if (Test-Path -LiteralPath $Client) {
                    Start-Process -FilePath $Client
                    Log '已啟動客戶端。'
                } else { [System.Windows.Forms.MessageBox]::Show("找不到客戶端：$Client",'錯誤') | Out-Null }
            }
        }
    })
    $form.Controls.Add($button)
}

$script:LogBox = New-Object System.Windows.Forms.TextBox
$script:LogBox.Location = New-Object System.Drawing.Point(25,195)
$script:LogBox.Size = New-Object System.Drawing.Size(650,250)
$script:LogBox.Multiline = $true
$script:LogBox.ScrollBars = 'Vertical'
$script:LogBox.ReadOnly = $true
$script:LogBox.Font = New-Object System.Drawing.Font('Consolas',9)
$form.Controls.Add($script:LogBox)

$footer = New-Object System.Windows.Forms.Label
$footer.Text = 'D:\TT2AYWScjg  |  設定檔、JAR、資料庫不納入 Git 同步'
$footer.Location = New-Object System.Drawing.Point(25,455)
$footer.Size = New-Object System.Drawing.Size(650,22)
$form.Controls.Add($footer)

function Test-ServerRunning([string]$Kind) {
    $jarName = if ($Kind -eq 'LS') { 'LoginServer.jar' } else { 'GameServer.jar' }
    # 優先檢查本控制中心追蹤的程序物件，避免 CIM 命令列辨識差異造成誤判。
    $tracked = if ($Kind -eq 'LS') { $script:LS } else { $script:GS }
    if ($tracked) {
        try { if (-not $tracked.HasExited) { return $true } } catch {}
    }
    # 控制中心重新開啟後，再以 Java 命令列辨識既有伺服器程序。
    if ((Get-External $jarName).Count -gt 0) { return $true }
    # 最後以伺服器連接埠作為備援；此伺服器 GS 亦使用 8888 監聽。
    $ports = if ($Kind -eq 'LS') { @(2106,9016) } else { @(7777,8888) }
    try {
        $listening = @(Get-NetTCPConnection -State Listen -ErrorAction Stop |
            Where-Object { $ports -contains $_.LocalPort })
        return ($listening.Count -gt 0)
    } catch {
        return $false
    }
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 2000
$timer.Add_Tick({
    try {
        $lsRun = Test-ServerRunning 'LS'
        $gsRun = Test-ServerRunning 'GS'
        $mysqlRun = Test-MySQLReady
        $script:Status.Text = 'MySQL: ' + $(if($mysqlRun){'運作中'}else{'停止'}) + '    LS: ' + $(if($lsRun){'運作中'}else{'停止'}) + '    GS: ' + $(if($gsRun){'運作中'}else{'停止'})
        if (-not $script:Closing) {
            if ($script:LS -and $script:LS.HasExited -and $script:LS.ExitCode -ne 0 -and -not $script:ManualLS -and -not $script:LSRestart) {
                Log 'LS 非正常結束，10 秒後依原腳本規則重啟。'
                $script:LSRestart = (Get-Date).AddSeconds(10)
            }
            if ($script:LSRestart -and (Get-Date) -ge $script:LSRestart) {
                $script:LSRestart = $null
                try { Start-LS } catch { Log "LS 重啟失敗：$($_.Exception.Message)" }
            }
            if ($script:GS -and $script:GS.HasExited -and $script:GS.ExitCode -eq 2 -and -not $script:ManualGS -and -not $script:GSRestart) {
                Log 'GS 結束代碼為 2，依原批次檔規則重啟。'
                $script:GSRestart = (Get-Date).AddSeconds(1)
            }
            if ($script:GSRestart -and (Get-Date) -ge $script:GSRestart) {
                $script:GSRestart = $null
                try { Start-GS } catch { Log "GS 重啟失敗：$($_.Exception.Message)" }
            }
        }
    } catch {
        Log "狀態檢查發生錯誤：$($_.Exception.Message)"
    }
})
$timer.Start()
Log '控制中心已開啟。首次測試前請先確認伺服器目前已停止。'
$form.Add_FormClosing({
    $script:Closing = $true
    $timer.Stop()
    if (($script:LS -and -not $script:LS.HasExited) -or ($script:GS -and -not $script:GS.HasExited)) {
        $answer = [System.Windows.Forms.MessageBox]::Show('LS／GS 仍在執行。關閉控制中心不會關閉伺服器。確定離開？','確認離開',[System.Windows.Forms.MessageBoxButtons]::YesNo)
        if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) {
            $_.Cancel = $true
            $script:Closing = $false
            $timer.Start()
        }
    }
})
[void]$form.ShowDialog()
