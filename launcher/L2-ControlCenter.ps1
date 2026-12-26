# L2J Mobius High Five - Control Center (Windows PowerShell 5.1)
$ErrorActionPreference = 'Stop'
$Root = 'D:\TT2AYWScjg'
$LauncherRoot = Join-Path $Root 'launcher'
$LogRoot = Join-Path $LauncherRoot 'logs'
$Java = Join-Path $Root 'jdk-25.0.4\bin\java.exe'
$SyncScript = Join-Path $LauncherRoot 'Sync-L2Updates.ps1'
$Client = Join-Path $Root 'client\System_tw\L2.exe'
$MySqlService = 'MySQL84'
$script:LS = $null; $script:GS = $null
$script:ManualStopLS = $false; $script:ManualStopGS = $false
$script:LSRestartAt = $null; $script:GSRestartAt = $null
$script:Closing = $false
New-Item -ItemType Directory -Path $LogRoot -Force | Out-Null
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

function Add-Log([string]$Message) {
    $line = '[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $Message
    try { Add-Content -LiteralPath (Join-Path $LogRoot 'control-center.log') -Value $line -Encoding UTF8 } catch {}
    if ($script:LogBox -and -not $script:LogBox.IsDisposed) {
        if ($script:LogBox.InvokeRequired) { $null = $script:LogBox.BeginInvoke([Action]{ $script:LogBox.AppendText($line + [Environment]::NewLine) }) }
        else { $script:LogBox.AppendText($line + [Environment]::NewLine) }
    }
}
function Read-JavaArgs([string]$File) {
    if (-not (Test-Path -LiteralPath $File)) { throw "找不到 Java 參數檔：$File" }
    $line = (Get-Content -LiteralPath $File -Raw).Trim()
    if (-not $line) { return @() }
    return @($line -split '\s+' | Where-Object { $_ })
}
function Start-ServerProcess([ValidateSet('LS','GS')][string]$Kind) {
    $needle = if ($Kind -eq 'LS') { 'LoginServer.jar' } else { 'GameServer.jar' }
    $already = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^javaw?\.exe { throw "找不到 Java 25：$Java" }
    if ($Kind -eq 'LS') {
        $work = Join-Path $Root 'login'; $cfg = Join-Path $work 'java.cfg'
        $jar = '..\libs\LoginServer.jar'; $out = Join-Path $LogRoot 'loginserver-console.log'
    } else {
        $work = Join-Path $Root 'game'; $cfg = Join-Path $work 'java.cfg'
        $jar = '..\libs\GameServer.jar'; $out = Join-Path $LogRoot 'gameserver-console.log'
    }
    $javaArgs = @(Read-JavaArgs $cfg)
    if ($Kind -eq 'GS') { $javaArgs += @('-Dbind.address=127.0.0.1','-Djava.net.preferIPv4Stack=true') }
    $javaArgs += @('-jar', $jar)
    $quoted = foreach ($a in $javaArgs) { if ($a -match '\s') { '"' + ($a -replace '"','\"') + '"' } else { $a } }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Java; $psi.Arguments = ($quoted -join ' ')
    $psi.WorkingDirectory = $work; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi; $p.EnableRaisingEvents = $true
    $outCopy = $out
    $p.add_OutputDataReceived({ param($sender,$e) if ($e.Data) { try { Add-Content -LiteralPath $outCopy -Value $e.Data -Encoding UTF8 } catch {} } })
    $p.add_ErrorDataReceived({ param($sender,$e) if ($e.Data) { try { Add-Content -LiteralPath $outCopy -Value ('[ERR] ' + $e.Data) -Encoding UTF8 } catch {} } })
    if (-not $p.Start()) { throw "$Kind 啟動失敗。" }
    $p.BeginOutputReadLine(); $p.BeginErrorReadLine()
    Add-Log "$Kind 已啟動，PID=$($p.Id)。"
    return $p
}
function Start-MySQL {
    $svc = Get-Service -Name $MySqlService -ErrorAction Stop
    if ($svc.Status -ne 'Running') {
        Start-Service -Name $MySqlService
        $svc.WaitForStatus('Running',[TimeSpan]::FromSeconds(30))
        Add-Log 'MySQL84 已啟動。'
    } else { Add-Log 'MySQL84 已在執行。' }
}
function Start-LS {
    if ($script:LS -and -not $script:LS.HasExited) { Add-Log 'LS 已在執行，略過。'; return }
    $script:ManualStopLS = $false; $script:LS = Start-ServerProcess 'LS'; $script:LSRestartAt = $null
}
function Start-GS {
    if ($script:GS -and -not $script:GS.HasExited) { Add-Log 'GS 已在執行，略過。'; return }
    $script:ManualStopGS = $false; $script:GS = Start-ServerProcess 'GS'; $script:GSRestartAt = $null
}
function Stop-One([string]$Kind) {
    if ($Kind -eq 'GS') { $script:ManualStopGS = $true } else { $script:ManualStopLS = $true }
    $p = if ($Kind -eq 'GS') { $script:GS } else { $script:LS }
    if (-not $p) {
        $needle = if ($Kind -eq 'GS') { 'GameServer.jar' } else { 'LoginServer.jar' }
        $external = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^javaw?\.exe
    try {
        Add-Log "向 $Kind 傳送 shutdown 指令，等待正常關機（最多 45 秒）..."
        $p.StandardInput.WriteLine('shutdown'); $p.StandardInput.Flush()
        if ($p.WaitForExit(45000)) { Add-Log "$Kind 已結束，ExitCode=$($p.ExitCode)。"; return $true }
        Add-Log "$Kind 尚未回應 shutdown。為保護資料，本啟動器不會強制終止程序。"
        return $false
    } catch { Add-Log "$Kind 安全停止失敗：$($_.Exception.Message)。未強制終止。"; return $false }
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'L2J Mobius - 伺服器控制中心'
$form.Size = New-Object System.Drawing.Size(720,520); $form.MinimumSize = New-Object System.Drawing.Size(720,520)
$form.StartPosition = 'CenterScreen'; $form.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',10)
$form.BackColor = [System.Drawing.Color]::FromArgb(245,247,250)
$header = New-Object System.Windows.Forms.Label
$header.Text = 'LINEAGE II  |  HIGH FIVE'
$header.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',17,[System.Drawing.FontStyle]::Bold)
$header.Location = New-Object System.Drawing.Point(22,18); $header.Size = New-Object System.Drawing.Size(650,36); $form.Controls.Add($header)
$sub = New-Object System.Windows.Forms.Label
$sub.Text = '私人 GitHub 安全更新・本機伺服器管理'
$sub.Location = New-Object System.Drawing.Point(25,57); $sub.Size = New-Object System.Drawing.Size(650,24)
$sub.ForeColor = [System.Drawing.Color]::DimGray; $form.Controls.Add($sub)
$script:StatusLabel = New-Object System.Windows.Forms.Label
$script:StatusLabel.Location = New-Object System.Drawing.Point(25,91); $script:StatusLabel.Size = New-Object System.Drawing.Size(650,28)
$script:StatusLabel.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',11,[System.Drawing.FontStyle]::Bold); $form.Controls.Add($script:StatusLabel)

$buttonSpecs = @(
    @{Text='同步更新';X=25;W=150;Name='sync'},
    @{Text='啟動伺服器';X=185;W=150;Name='start'},
    @{Text='安全停止';X=345;W=150;Name='stop'},
    @{Text='啟動遊戲';X=505;W=150;Name='client'}
)
foreach ($b in $buttonSpecs) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $b.Text; $btn.Name = $b.Name
    $btn.Location = New-Object System.Drawing.Point($b.X,135); $btn.Size = New-Object System.Drawing.Size($b.W,48)
    $btn.FlatStyle = 'Flat'; $btn.BackColor = [System.Drawing.Color]::White
    $btn.Add_Click({
        switch ($this.Name) {
            'sync' {
                if (($script:LS -and -not $script:LS.HasExited) -or ($script:GS -and -not $script:GS.HasExited)) {
                    [System.Windows.Forms.MessageBox]::Show('請先停止 LS／GS，再執行同步更新。','安全檢查') | Out-Null; return
                }
                if (-not (Test-Path -LiteralPath $SyncScript)) { [System.Windows.Forms.MessageBox]::Show("找不到更新程式：$SyncScript",'錯誤') | Out-Null; return }
                Add-Log '開始執行 GitHub 安全同步...'
                $tmpOut = Join-Path $LogRoot 'sync-last.log'; $tmpErr = Join-Path $LogRoot 'sync-error.log'
                $argLine = '-NoProfile -ExecutionPolicy Bypass -File "' + $SyncScript + '"'
                $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList $argLine -Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput $tmpOut -RedirectStandardError $tmpErr
                if (Test-Path $tmpOut) { Get-Content $tmpOut | ForEach-Object { Add-Log $_ } }
                if (Test-Path $tmpErr) { Get-Content $tmpErr | ForEach-Object { Add-Log ('[錯誤] ' + $_) } }
                if ($proc.ExitCode -eq 0) { [System.Windows.Forms.MessageBox]::Show('同步程序已完成。請查看紀錄確認更新結果。','同步更新') | Out-Null }
                else { [System.Windows.Forms.MessageBox]::Show("同步未完成，錯誤代碼：$($proc.ExitCode)" + [Environment]::NewLine + '請查看 launcher\logs\sync-error.log','同步更新') | Out-Null }
            }
            'start' {
                try { Start-MySQL; Start-Sleep -Seconds 2; Start-LS; Start-Sleep -Seconds 3; Start-GS }
                catch { Add-Log "啟動失敗：$($_.Exception.Message)"; [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'啟動失敗') | Out-Null }
            }
            'stop' {
                $gsOk = Stop-One 'GS'; $lsOk = Stop-One 'LS'
                if ($gsOk -and $lsOk) { Add-Log '停止流程完成。' }
                else { [System.Windows.Forms.MessageBox]::Show('至少一個伺服器未確認正常關機；為保護資料，沒有強制結束程序。請查看紀錄。','安全停止') | Out-Null }
            }
            'client' {
                if (Test-Path -LiteralPath $Client) { Start-Process -FilePath $Client; Add-Log '已啟動天堂二客戶端。' }
                else { [System.Windows.Forms.MessageBox]::Show("找不到客戶端：$Client",'錯誤') | Out-Null }
            }
        }
    })
    $form.Controls.Add($btn)
}
$script:LogBox = New-Object System.Windows.Forms.TextBox
$script:LogBox.Location = New-Object System.Drawing.Point(25,205); $script:LogBox.Size = New-Object System.Drawing.Size(650,245)
$script:LogBox.Multiline = $true; $script:LogBox.ScrollBars = 'Vertical'; $script:LogBox.ReadOnly = $true
$script:LogBox.Font = New-Object System.Drawing.Font('Consolas',9); $form.Controls.Add($script:LogBox)
$footer = New-Object System.Windows.Forms.Label
$footer.Text = '伺服器根目錄：D:\TT2AYWScjg    |    設定檔、JAR、資料庫不納入同步'
$footer.Location = New-Object System.Drawing.Point(25,458); $footer.Size = New-Object System.Drawing.Size(650,22)
$footer.ForeColor = [System.Drawing.Color]::DimGray; $form.Controls.Add($footer)

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 2000
$timer.Add_Tick({
    $external = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^javaw?\.exe
    $svc = Get-Service -Name $MySqlService -ErrorAction SilentlyContinue
    $mysqlRunning = $svc -and $svc.Status -eq 'Running'
    $script:StatusLabel.Text = 'MySQL: ' + $(if($mysqlRunning){'運作中'}else{'停止'}) + '    LS: ' + $(if($lsRunning){'運作中'}else{'停止'}) + '    GS: ' + $(if($gsRunning){'運作中'}else{'停止'})
    if (-not $script:Closing) {
        if ($script:LS -and $script:LS.HasExited -and $script:LS.ExitCode -ne 0 -and -not $script:ManualStopLS -and -not $script:LSRestartAt) { Add-Log 'LS 已結束，將依原工作腳本等待 10 秒後重啟。'; $script:LSRestartAt = (Get-Date).AddSeconds(10) }
        if ($script:LSRestartAt -and (Get-Date) -ge $script:LSRestartAt) { $script:LSRestartAt = $null; try { Start-LS } catch { Add-Log "LS 自動重啟失敗：$($_.Exception.Message)" } }
        if ($script:GS -and $script:GS.HasExited -and -not $script:ManualStopGS -and $script:GS.ExitCode -eq 2 -and -not $script:GSRestartAt) { Add-Log 'GS 結束代碼為 2，依原批次檔規則重新啟動。'; $script:GSRestartAt = (Get-Date).AddSeconds(1) }
        if ($script:GSRestartAt -and (Get-Date) -ge $script:GSRestartAt) { $script:GSRestartAt = $null; try { Start-GS } catch { Add-Log "GS 自動重啟失敗：$($_.Exception.Message)" } }
    }
})
$timer.Start(); Add-Log '控制中心已開啟。此版本尚待本機首次測試。'
$form.Add_FormClosing({
    $script:Closing = $true; $timer.Stop()
    if (($script:LS -and -not $script:LS.HasExited) -or ($script:GS -and -not $script:GS.HasExited)) {
        $choice = [System.Windows.Forms.MessageBox]::Show('LS／GS 仍在執行。關閉控制中心不會關閉伺服器。確定離開？','確認離開',[System.Windows.Forms.MessageBoxButtons]::YesNo)
        if ($choice -ne [System.Windows.Forms.DialogResult]::Yes) { $_.Cancel = $true; $script:Closing = $false; $timer.Start() }
    }
})
[void]$form.ShowDialog()
 -and $_.CommandLine -like ('*' + $needle + '*') }
    if ($already) { throw "$Kind 已有 Java 程序在執行（PID=$($already.ProcessId)），為避免重複啟動已停止操作。" }
    if (-not (Test-Path -LiteralPath $Java)) { throw "找不到 Java 25：$Java" }
    if ($Kind -eq 'LS') {
        $work = Join-Path $Root 'login'; $cfg = Join-Path $work 'java.cfg'
        $jar = '..\libs\LoginServer.jar'; $out = Join-Path $LogRoot 'loginserver-console.log'
    } else {
        $work = Join-Path $Root 'game'; $cfg = Join-Path $work 'java.cfg'
        $jar = '..\libs\GameServer.jar'; $out = Join-Path $LogRoot 'gameserver-console.log'
    }
    $args = @(Read-JavaArgs $cfg)
    if ($Kind -eq 'GS') { $args += @('-Dbind.address=127.0.0.1','-Djava.net.preferIPv4Stack=true') }
    $args += @('-jar', $jar)
    $quoted = foreach ($a in $args) { if ($a -match '\s') { '"' + ($a -replace '"','\"') + '"' } else { $a } }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Java; $psi.Arguments = ($quoted -join ' ')
    $psi.WorkingDirectory = $work; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi; $p.EnableRaisingEvents = $true
    $outCopy = $out
    $p.add_OutputDataReceived({ param($sender,$e) if ($e.Data) { try { Add-Content -LiteralPath $outCopy -Value $e.Data -Encoding UTF8 } catch {} } })
    $p.add_ErrorDataReceived({ param($sender,$e) if ($e.Data) { try { Add-Content -LiteralPath $outCopy -Value ('[ERR] ' + $e.Data) -Encoding UTF8 } catch {} } })
    if (-not $p.Start()) { throw "$Kind 啟動失敗。" }
    $p.BeginOutputReadLine(); $p.BeginErrorReadLine()
    Add-Log "$Kind 已啟動，PID=$($p.Id)。"
    return $p
}
function Start-MySQL {
    $svc = Get-Service -Name $MySqlService -ErrorAction Stop
    if ($svc.Status -ne 'Running') {
        Start-Service -Name $MySqlService
        $svc.WaitForStatus('Running',[TimeSpan]::FromSeconds(30))
        Add-Log 'MySQL84 已啟動。'
    } else { Add-Log 'MySQL84 已在執行。' }
}
function Start-LS {
    if ($script:LS -and -not $script:LS.HasExited) { Add-Log 'LS 已在執行，略過。'; return }
    $script:LS = Start-ServerProcess 'LS'; $script:LSRestartAt = $null
}
function Start-GS {
    if ($script:GS -and -not $script:GS.HasExited) { Add-Log 'GS 已在執行，略過。'; return }
    $script:GS = Start-ServerProcess 'GS'; $script:GSRestartAt = $null
}
function Stop-One([string]$Kind) {
    $p = if ($Kind -eq 'GS') { $script:GS } else { $script:LS }
    if (-not $p -or $p.HasExited) { Add-Log "$Kind 目前沒有執行。"; return $true }
    try {
        Add-Log "向 $Kind 傳送 shutdown 指令，等待正常關機（最多 45 秒）..."
        $p.StandardInput.WriteLine('shutdown'); $p.StandardInput.Flush()
        if ($p.WaitForExit(45000)) { Add-Log "$Kind 已結束，ExitCode=$($p.ExitCode)。"; return $true }
        Add-Log "$Kind 尚未回應 shutdown。為保護資料，本啟動器不會強制終止程序。"
        return $false
    } catch { Add-Log "$Kind 安全停止失敗：$($_.Exception.Message)。未強制終止。"; return $false }
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'L2J Mobius - 伺服器控制中心'
$form.Size = New-Object System.Drawing.Size(720,520); $form.MinimumSize = New-Object System.Drawing.Size(720,520)
$form.StartPosition = 'CenterScreen'; $form.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',10)
$form.BackColor = [System.Drawing.Color]::FromArgb(245,247,250)
$header = New-Object System.Windows.Forms.Label
$header.Text = 'LINEAGE II  |  HIGH FIVE'
$header.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',17,[System.Drawing.FontStyle]::Bold)
$header.Location = New-Object System.Drawing.Point(22,18); $header.Size = New-Object System.Drawing.Size(650,36); $form.Controls.Add($header)
$sub = New-Object System.Windows.Forms.Label
$sub.Text = '私人 GitHub 安全更新・本機伺服器管理'
$sub.Location = New-Object System.Drawing.Point(25,57); $sub.Size = New-Object System.Drawing.Size(650,24)
$sub.ForeColor = [System.Drawing.Color]::DimGray; $form.Controls.Add($sub)
$script:StatusLabel = New-Object System.Windows.Forms.Label
$script:StatusLabel.Location = New-Object System.Drawing.Point(25,91); $script:StatusLabel.Size = New-Object System.Drawing.Size(650,28)
$script:StatusLabel.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',11,[System.Drawing.FontStyle]::Bold); $form.Controls.Add($script:StatusLabel)

$buttonSpecs = @(
    @{Text='同步更新';X=25;W=150;Name='sync'},
    @{Text='啟動伺服器';X=185;W=150;Name='start'},
    @{Text='安全停止';X=345;W=150;Name='stop'},
    @{Text='啟動遊戲';X=505;W=150;Name='client'}
)
foreach ($b in $buttonSpecs) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $b.Text; $btn.Name = $b.Name
    $btn.Location = New-Object System.Drawing.Point($b.X,135); $btn.Size = New-Object System.Drawing.Size($b.W,48)
    $btn.FlatStyle = 'Flat'; $btn.BackColor = [System.Drawing.Color]::White
    $btn.Add_Click({
        switch ($this.Name) {
            'sync' {
                if (($script:LS -and -not $script:LS.HasExited) -or ($script:GS -and -not $script:GS.HasExited)) {
                    [System.Windows.Forms.MessageBox]::Show('請先停止 LS／GS，再執行同步更新。','安全檢查') | Out-Null; return
                }
                if (-not (Test-Path -LiteralPath $SyncScript)) { [System.Windows.Forms.MessageBox]::Show("找不到更新程式：$SyncScript",'錯誤') | Out-Null; return }
                Add-Log '開始執行 GitHub 安全同步...'
                $tmpOut = Join-Path $LogRoot 'sync-last.log'; $tmpErr = Join-Path $LogRoot 'sync-error.log'
                $argLine = '-NoProfile -ExecutionPolicy Bypass -File "' + $SyncScript + '"'
                $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList $argLine -Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput $tmpOut -RedirectStandardError $tmpErr
                if (Test-Path $tmpOut) { Get-Content $tmpOut | ForEach-Object { Add-Log $_ } }
                if (Test-Path $tmpErr) { Get-Content $tmpErr | ForEach-Object { Add-Log ('[錯誤] ' + $_) } }
                if ($proc.ExitCode -eq 0) { [System.Windows.Forms.MessageBox]::Show('同步程序已完成。請查看紀錄確認更新結果。','同步更新') | Out-Null }
                else { [System.Windows.Forms.MessageBox]::Show("同步未完成，錯誤代碼：$($proc.ExitCode)" + [Environment]::NewLine + '請查看 launcher\logs\sync-error.log','同步更新') | Out-Null }
            }
            'start' {
                try { Start-MySQL; Start-Sleep -Seconds 2; Start-LS; Start-Sleep -Seconds 3; Start-GS }
                catch { Add-Log "啟動失敗：$($_.Exception.Message)"; [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'啟動失敗') | Out-Null }
            }
            'stop' {
                $gsOk = Stop-One 'GS'; $lsOk = Stop-One 'LS'
                if ($gsOk -and $lsOk) { Add-Log '停止流程完成。' }
                else { [System.Windows.Forms.MessageBox]::Show('至少一個伺服器未確認正常關機；為保護資料，沒有強制結束程序。請查看紀錄。','安全停止') | Out-Null }
            }
            'client' {
                if (Test-Path -LiteralPath $Client) { Start-Process -FilePath $Client; Add-Log '已啟動天堂二客戶端。' }
                else { [System.Windows.Forms.MessageBox]::Show("找不到客戶端：$Client",'錯誤') | Out-Null }
            }
        }
    })
    $form.Controls.Add($btn)
}
$script:LogBox = New-Object System.Windows.Forms.TextBox
$script:LogBox.Location = New-Object System.Drawing.Point(25,205); $script:LogBox.Size = New-Object System.Drawing.Size(650,245)
$script:LogBox.Multiline = $true; $script:LogBox.ScrollBars = 'Vertical'; $script:LogBox.ReadOnly = $true
$script:LogBox.Font = New-Object System.Drawing.Font('Consolas',9); $form.Controls.Add($script:LogBox)
$footer = New-Object System.Windows.Forms.Label
$footer.Text = '伺服器根目錄：D:\TT2AYWScjg    |    設定檔、JAR、資料庫不納入同步'
$footer.Location = New-Object System.Drawing.Point(25,458); $footer.Size = New-Object System.Drawing.Size(650,22)
$footer.ForeColor = [System.Drawing.Color]::DimGray; $form.Controls.Add($footer)

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 2000
$timer.Add_Tick({
    $lsRunning = $script:LS -and -not $script:LS.HasExited
    $gsRunning = $script:GS -and -not $script:GS.HasExited
    $svc = Get-Service -Name $MySqlService -ErrorAction SilentlyContinue
    $mysqlRunning = $svc -and $svc.Status -eq 'Running'
    $script:StatusLabel.Text = 'MySQL: ' + $(if($mysqlRunning){'運作中'}else{'停止'}) + '    LS: ' + $(if($lsRunning){'運作中'}else{'停止'}) + '    GS: ' + $(if($gsRunning){'運作中'}else{'停止'})
    if (-not $script:Closing) {
        if ($script:LS -and $script:LS.HasExited -and -not $script:LSRestartAt) { Add-Log 'LS 已結束，將依原工作腳本等待 10 秒後重啟。'; $script:LSRestartAt = (Get-Date).AddSeconds(10) }
        if ($script:LSRestartAt -and (Get-Date) -ge $script:LSRestartAt) { $script:LSRestartAt = $null; try { Start-LS } catch { Add-Log "LS 自動重啟失敗：$($_.Exception.Message)" } }
        if ($script:GS -and $script:GS.HasExited -and $script:GS.ExitCode -eq 2 -and -not $script:GSRestartAt) { Add-Log 'GS 結束代碼為 2，依原批次檔規則重新啟動。'; $script:GSRestartAt = (Get-Date).AddSeconds(1) }
        if ($script:GSRestartAt -and (Get-Date) -ge $script:GSRestartAt) { $script:GSRestartAt = $null; try { Start-GS } catch { Add-Log "GS 自動重啟失敗：$($_.Exception.Message)" } }
    }
})
$timer.Start(); Add-Log '控制中心已開啟。此版本尚待本機首次測試。'
$form.Add_FormClosing({
    $script:Closing = $true; $timer.Stop()
    if (($script:LS -and -not $script:LS.HasExited) -or ($script:GS -and -not $script:GS.HasExited)) {
        $choice = [System.Windows.Forms.MessageBox]::Show('LS／GS 仍在執行。關閉控制中心不會關閉伺服器。確定離開？','確認離開',[System.Windows.Forms.MessageBoxButtons]::YesNo)
        if ($choice -ne [System.Windows.Forms.DialogResult]::Yes) { $_.Cancel = $true; $script:Closing = $false; $timer.Start() }
    }
})
[void]$form.ShowDialog()
 -and $_.CommandLine -like ('*' + $needle + '*') }
        if ($external) { Add-Log "$Kind 是由其他啟動器啟動的；本控制中心不會強制終止外部程序。"; return $false }
        Add-Log "$Kind 目前沒有執行。"; return $true
    }
    if ($p.HasExited) { Add-Log "$Kind 目前沒有執行。"; return $true }
    try {
        Add-Log "向 $Kind 傳送 shutdown 指令，等待正常關機（最多 45 秒）..."
        $p.StandardInput.WriteLine('shutdown'); $p.StandardInput.Flush()
        if ($p.WaitForExit(45000)) { Add-Log "$Kind 已結束，ExitCode=$($p.ExitCode)。"; return $true }
        Add-Log "$Kind 尚未回應 shutdown。為保護資料，本啟動器不會強制終止程序。"
        return $false
    } catch { Add-Log "$Kind 安全停止失敗：$($_.Exception.Message)。未強制終止。"; return $false }
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'L2J Mobius - 伺服器控制中心'
$form.Size = New-Object System.Drawing.Size(720,520); $form.MinimumSize = New-Object System.Drawing.Size(720,520)
$form.StartPosition = 'CenterScreen'; $form.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',10)
$form.BackColor = [System.Drawing.Color]::FromArgb(245,247,250)
$header = New-Object System.Windows.Forms.Label
$header.Text = 'LINEAGE II  |  HIGH FIVE'
$header.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',17,[System.Drawing.FontStyle]::Bold)
$header.Location = New-Object System.Drawing.Point(22,18); $header.Size = New-Object System.Drawing.Size(650,36); $form.Controls.Add($header)
$sub = New-Object System.Windows.Forms.Label
$sub.Text = '私人 GitHub 安全更新・本機伺服器管理'
$sub.Location = New-Object System.Drawing.Point(25,57); $sub.Size = New-Object System.Drawing.Size(650,24)
$sub.ForeColor = [System.Drawing.Color]::DimGray; $form.Controls.Add($sub)
$script:StatusLabel = New-Object System.Windows.Forms.Label
$script:StatusLabel.Location = New-Object System.Drawing.Point(25,91); $script:StatusLabel.Size = New-Object System.Drawing.Size(650,28)
$script:StatusLabel.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',11,[System.Drawing.FontStyle]::Bold); $form.Controls.Add($script:StatusLabel)

$buttonSpecs = @(
    @{Text='同步更新';X=25;W=150;Name='sync'},
    @{Text='啟動伺服器';X=185;W=150;Name='start'},
    @{Text='安全停止';X=345;W=150;Name='stop'},
    @{Text='啟動遊戲';X=505;W=150;Name='client'}
)
foreach ($b in $buttonSpecs) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $b.Text; $btn.Name = $b.Name
    $btn.Location = New-Object System.Drawing.Point($b.X,135); $btn.Size = New-Object System.Drawing.Size($b.W,48)
    $btn.FlatStyle = 'Flat'; $btn.BackColor = [System.Drawing.Color]::White
    $btn.Add_Click({
        switch ($this.Name) {
            'sync' {
                if (($script:LS -and -not $script:LS.HasExited) -or ($script:GS -and -not $script:GS.HasExited)) {
                    [System.Windows.Forms.MessageBox]::Show('請先停止 LS／GS，再執行同步更新。','安全檢查') | Out-Null; return
                }
                if (-not (Test-Path -LiteralPath $SyncScript)) { [System.Windows.Forms.MessageBox]::Show("找不到更新程式：$SyncScript",'錯誤') | Out-Null; return }
                Add-Log '開始執行 GitHub 安全同步...'
                $tmpOut = Join-Path $LogRoot 'sync-last.log'; $tmpErr = Join-Path $LogRoot 'sync-error.log'
                $argLine = '-NoProfile -ExecutionPolicy Bypass -File "' + $SyncScript + '"'
                $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList $argLine -Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput $tmpOut -RedirectStandardError $tmpErr
                if (Test-Path $tmpOut) { Get-Content $tmpOut | ForEach-Object { Add-Log $_ } }
                if (Test-Path $tmpErr) { Get-Content $tmpErr | ForEach-Object { Add-Log ('[錯誤] ' + $_) } }
                if ($proc.ExitCode -eq 0) { [System.Windows.Forms.MessageBox]::Show('同步程序已完成。請查看紀錄確認更新結果。','同步更新') | Out-Null }
                else { [System.Windows.Forms.MessageBox]::Show("同步未完成，錯誤代碼：$($proc.ExitCode)" + [Environment]::NewLine + '請查看 launcher\logs\sync-error.log','同步更新') | Out-Null }
            }
            'start' {
                try { Start-MySQL; Start-Sleep -Seconds 2; Start-LS; Start-Sleep -Seconds 3; Start-GS }
                catch { Add-Log "啟動失敗：$($_.Exception.Message)"; [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'啟動失敗') | Out-Null }
            }
            'stop' {
                $gsOk = Stop-One 'GS'; $lsOk = Stop-One 'LS'
                if ($gsOk -and $lsOk) { Add-Log '停止流程完成。' }
                else { [System.Windows.Forms.MessageBox]::Show('至少一個伺服器未確認正常關機；為保護資料，沒有強制結束程序。請查看紀錄。','安全停止') | Out-Null }
            }
            'client' {
                if (Test-Path -LiteralPath $Client) { Start-Process -FilePath $Client; Add-Log '已啟動天堂二客戶端。' }
                else { [System.Windows.Forms.MessageBox]::Show("找不到客戶端：$Client",'錯誤') | Out-Null }
            }
        }
    })
    $form.Controls.Add($btn)
}
$script:LogBox = New-Object System.Windows.Forms.TextBox
$script:LogBox.Location = New-Object System.Drawing.Point(25,205); $script:LogBox.Size = New-Object System.Drawing.Size(650,245)
$script:LogBox.Multiline = $true; $script:LogBox.ScrollBars = 'Vertical'; $script:LogBox.ReadOnly = $true
$script:LogBox.Font = New-Object System.Drawing.Font('Consolas',9); $form.Controls.Add($script:LogBox)
$footer = New-Object System.Windows.Forms.Label
$footer.Text = '伺服器根目錄：D:\TT2AYWScjg    |    設定檔、JAR、資料庫不納入同步'
$footer.Location = New-Object System.Drawing.Point(25,458); $footer.Size = New-Object System.Drawing.Size(650,22)
$footer.ForeColor = [System.Drawing.Color]::DimGray; $form.Controls.Add($footer)

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 2000
$timer.Add_Tick({
    $lsRunning = $script:LS -and -not $script:LS.HasExited
    $gsRunning = $script:GS -and -not $script:GS.HasExited
    $svc = Get-Service -Name $MySqlService -ErrorAction SilentlyContinue
    $mysqlRunning = $svc -and $svc.Status -eq 'Running'
    $script:StatusLabel.Text = 'MySQL: ' + $(if($mysqlRunning){'運作中'}else{'停止'}) + '    LS: ' + $(if($lsRunning){'運作中'}else{'停止'}) + '    GS: ' + $(if($gsRunning){'運作中'}else{'停止'})
    if (-not $script:Closing) {
        if ($script:LS -and $script:LS.HasExited -and $script:LS.ExitCode -ne 0 -and -not $script:ManualStopLS -and -not $script:LSRestartAt) { Add-Log 'LS 已結束，將依原工作腳本等待 10 秒後重啟。'; $script:LSRestartAt = (Get-Date).AddSeconds(10) }
        if ($script:LSRestartAt -and (Get-Date) -ge $script:LSRestartAt) { $script:LSRestartAt = $null; try { Start-LS } catch { Add-Log "LS 自動重啟失敗：$($_.Exception.Message)" } }
        if ($script:GS -and $script:GS.HasExited -and -not $script:ManualStopGS -and $script:GS.ExitCode -eq 2 -and -not $script:GSRestartAt) { Add-Log 'GS 結束代碼為 2，依原批次檔規則重新啟動。'; $script:GSRestartAt = (Get-Date).AddSeconds(1) }
        if ($script:GSRestartAt -and (Get-Date) -ge $script:GSRestartAt) { $script:GSRestartAt = $null; try { Start-GS } catch { Add-Log "GS 自動重啟失敗：$($_.Exception.Message)" } }
    }
})
$timer.Start(); Add-Log '控制中心已開啟。此版本尚待本機首次測試。'
$form.Add_FormClosing({
    $script:Closing = $true; $timer.Stop()
    if (($script:LS -and -not $script:LS.HasExited) -or ($script:GS -and -not $script:GS.HasExited)) {
        $choice = [System.Windows.Forms.MessageBox]::Show('LS／GS 仍在執行。關閉控制中心不會關閉伺服器。確定離開？','確認離開',[System.Windows.Forms.MessageBoxButtons]::YesNo)
        if ($choice -ne [System.Windows.Forms.DialogResult]::Yes) { $_.Cancel = $true; $script:Closing = $false; $timer.Start() }
    }
})
[void]$form.ShowDialog()
 -and $_.CommandLine -like ('*' + $needle + '*') }
    if ($already) { throw "$Kind 已有 Java 程序在執行（PID=$($already.ProcessId)），為避免重複啟動已停止操作。" }
    if (-not (Test-Path -LiteralPath $Java)) { throw "找不到 Java 25：$Java" }
    if ($Kind -eq 'LS') {
        $work = Join-Path $Root 'login'; $cfg = Join-Path $work 'java.cfg'
        $jar = '..\libs\LoginServer.jar'; $out = Join-Path $LogRoot 'loginserver-console.log'
    } else {
        $work = Join-Path $Root 'game'; $cfg = Join-Path $work 'java.cfg'
        $jar = '..\libs\GameServer.jar'; $out = Join-Path $LogRoot 'gameserver-console.log'
    }
    $args = @(Read-JavaArgs $cfg)
    if ($Kind -eq 'GS') { $args += @('-Dbind.address=127.0.0.1','-Djava.net.preferIPv4Stack=true') }
    $args += @('-jar', $jar)
    $quoted = foreach ($a in $args) { if ($a -match '\s') { '"' + ($a -replace '"','\"') + '"' } else { $a } }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Java; $psi.Arguments = ($quoted -join ' ')
    $psi.WorkingDirectory = $work; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi; $p.EnableRaisingEvents = $true
    $outCopy = $out
    $p.add_OutputDataReceived({ param($sender,$e) if ($e.Data) { try { Add-Content -LiteralPath $outCopy -Value $e.Data -Encoding UTF8 } catch {} } })
    $p.add_ErrorDataReceived({ param($sender,$e) if ($e.Data) { try { Add-Content -LiteralPath $outCopy -Value ('[ERR] ' + $e.Data) -Encoding UTF8 } catch {} } })
    if (-not $p.Start()) { throw "$Kind 啟動失敗。" }
    $p.BeginOutputReadLine(); $p.BeginErrorReadLine()
    Add-Log "$Kind 已啟動，PID=$($p.Id)。"
    return $p
}
function Start-MySQL {
    $svc = Get-Service -Name $MySqlService -ErrorAction Stop
    if ($svc.Status -ne 'Running') {
        Start-Service -Name $MySqlService
        $svc.WaitForStatus('Running',[TimeSpan]::FromSeconds(30))
        Add-Log 'MySQL84 已啟動。'
    } else { Add-Log 'MySQL84 已在執行。' }
}
function Start-LS {
    if ($script:LS -and -not $script:LS.HasExited) { Add-Log 'LS 已在執行，略過。'; return }
    $script:LS = Start-ServerProcess 'LS'; $script:LSRestartAt = $null
}
function Start-GS {
    if ($script:GS -and -not $script:GS.HasExited) { Add-Log 'GS 已在執行，略過。'; return }
    $script:GS = Start-ServerProcess 'GS'; $script:GSRestartAt = $null
}
function Stop-One([string]$Kind) {
    $p = if ($Kind -eq 'GS') { $script:GS } else { $script:LS }
    if (-not $p -or $p.HasExited) { Add-Log "$Kind 目前沒有執行。"; return $true }
    try {
        Add-Log "向 $Kind 傳送 shutdown 指令，等待正常關機（最多 45 秒）..."
        $p.StandardInput.WriteLine('shutdown'); $p.StandardInput.Flush()
        if ($p.WaitForExit(45000)) { Add-Log "$Kind 已結束，ExitCode=$($p.ExitCode)。"; return $true }
        Add-Log "$Kind 尚未回應 shutdown。為保護資料，本啟動器不會強制終止程序。"
        return $false
    } catch { Add-Log "$Kind 安全停止失敗：$($_.Exception.Message)。未強制終止。"; return $false }
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'L2J Mobius - 伺服器控制中心'
$form.Size = New-Object System.Drawing.Size(720,520); $form.MinimumSize = New-Object System.Drawing.Size(720,520)
$form.StartPosition = 'CenterScreen'; $form.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',10)
$form.BackColor = [System.Drawing.Color]::FromArgb(245,247,250)
$header = New-Object System.Windows.Forms.Label
$header.Text = 'LINEAGE II  |  HIGH FIVE'
$header.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',17,[System.Drawing.FontStyle]::Bold)
$header.Location = New-Object System.Drawing.Point(22,18); $header.Size = New-Object System.Drawing.Size(650,36); $form.Controls.Add($header)
$sub = New-Object System.Windows.Forms.Label
$sub.Text = '私人 GitHub 安全更新・本機伺服器管理'
$sub.Location = New-Object System.Drawing.Point(25,57); $sub.Size = New-Object System.Drawing.Size(650,24)
$sub.ForeColor = [System.Drawing.Color]::DimGray; $form.Controls.Add($sub)
$script:StatusLabel = New-Object System.Windows.Forms.Label
$script:StatusLabel.Location = New-Object System.Drawing.Point(25,91); $script:StatusLabel.Size = New-Object System.Drawing.Size(650,28)
$script:StatusLabel.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',11,[System.Drawing.FontStyle]::Bold); $form.Controls.Add($script:StatusLabel)

$buttonSpecs = @(
    @{Text='同步更新';X=25;W=150;Name='sync'},
    @{Text='啟動伺服器';X=185;W=150;Name='start'},
    @{Text='安全停止';X=345;W=150;Name='stop'},
    @{Text='啟動遊戲';X=505;W=150;Name='client'}
)
foreach ($b in $buttonSpecs) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $b.Text; $btn.Name = $b.Name
    $btn.Location = New-Object System.Drawing.Point($b.X,135); $btn.Size = New-Object System.Drawing.Size($b.W,48)
    $btn.FlatStyle = 'Flat'; $btn.BackColor = [System.Drawing.Color]::White
    $btn.Add_Click({
        switch ($this.Name) {
            'sync' {
                if (($script:LS -and -not $script:LS.HasExited) -or ($script:GS -and -not $script:GS.HasExited)) {
                    [System.Windows.Forms.MessageBox]::Show('請先停止 LS／GS，再執行同步更新。','安全檢查') | Out-Null; return
                }
                if (-not (Test-Path -LiteralPath $SyncScript)) { [System.Windows.Forms.MessageBox]::Show("找不到更新程式：$SyncScript",'錯誤') | Out-Null; return }
                Add-Log '開始執行 GitHub 安全同步...'
                $tmpOut = Join-Path $LogRoot 'sync-last.log'; $tmpErr = Join-Path $LogRoot 'sync-error.log'
                $argLine = '-NoProfile -ExecutionPolicy Bypass -File "' + $SyncScript + '"'
                $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList $argLine -Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput $tmpOut -RedirectStandardError $tmpErr
                if (Test-Path $tmpOut) { Get-Content $tmpOut | ForEach-Object { Add-Log $_ } }
                if (Test-Path $tmpErr) { Get-Content $tmpErr | ForEach-Object { Add-Log ('[錯誤] ' + $_) } }
                if ($proc.ExitCode -eq 0) { [System.Windows.Forms.MessageBox]::Show('同步程序已完成。請查看紀錄確認更新結果。','同步更新') | Out-Null }
                else { [System.Windows.Forms.MessageBox]::Show("同步未完成，錯誤代碼：$($proc.ExitCode)" + [Environment]::NewLine + '請查看 launcher\logs\sync-error.log','同步更新') | Out-Null }
            }
            'start' {
                try { Start-MySQL; Start-Sleep -Seconds 2; Start-LS; Start-Sleep -Seconds 3; Start-GS }
                catch { Add-Log "啟動失敗：$($_.Exception.Message)"; [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'啟動失敗') | Out-Null }
            }
            'stop' {
                $gsOk = Stop-One 'GS'; $lsOk = Stop-One 'LS'
                if ($gsOk -and $lsOk) { Add-Log '停止流程完成。' }
                else { [System.Windows.Forms.MessageBox]::Show('至少一個伺服器未確認正常關機；為保護資料，沒有強制結束程序。請查看紀錄。','安全停止') | Out-Null }
            }
            'client' {
                if (Test-Path -LiteralPath $Client) { Start-Process -FilePath $Client; Add-Log '已啟動天堂二客戶端。' }
                else { [System.Windows.Forms.MessageBox]::Show("找不到客戶端：$Client",'錯誤') | Out-Null }
            }
        }
    })
    $form.Controls.Add($btn)
}
$script:LogBox = New-Object System.Windows.Forms.TextBox
$script:LogBox.Location = New-Object System.Drawing.Point(25,205); $script:LogBox.Size = New-Object System.Drawing.Size(650,245)
$script:LogBox.Multiline = $true; $script:LogBox.ScrollBars = 'Vertical'; $script:LogBox.ReadOnly = $true
$script:LogBox.Font = New-Object System.Drawing.Font('Consolas',9); $form.Controls.Add($script:LogBox)
$footer = New-Object System.Windows.Forms.Label
$footer.Text = '伺服器根目錄：D:\TT2AYWScjg    |    設定檔、JAR、資料庫不納入同步'
$footer.Location = New-Object System.Drawing.Point(25,458); $footer.Size = New-Object System.Drawing.Size(650,22)
$footer.ForeColor = [System.Drawing.Color]::DimGray; $form.Controls.Add($footer)

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 2000
$timer.Add_Tick({
    $lsRunning = $script:LS -and -not $script:LS.HasExited
    $gsRunning = $script:GS -and -not $script:GS.HasExited
    $svc = Get-Service -Name $MySqlService -ErrorAction SilentlyContinue
    $mysqlRunning = $svc -and $svc.Status -eq 'Running'
    $script:StatusLabel.Text = 'MySQL: ' + $(if($mysqlRunning){'運作中'}else{'停止'}) + '    LS: ' + $(if($lsRunning){'運作中'}else{'停止'}) + '    GS: ' + $(if($gsRunning){'運作中'}else{'停止'})
    if (-not $script:Closing) {
        if ($script:LS -and $script:LS.HasExited -and -not $script:LSRestartAt) { Add-Log 'LS 已結束，將依原工作腳本等待 10 秒後重啟。'; $script:LSRestartAt = (Get-Date).AddSeconds(10) }
        if ($script:LSRestartAt -and (Get-Date) -ge $script:LSRestartAt) { $script:LSRestartAt = $null; try { Start-LS } catch { Add-Log "LS 自動重啟失敗：$($_.Exception.Message)" } }
        if ($script:GS -and $script:GS.HasExited -and $script:GS.ExitCode -eq 2 -and -not $script:GSRestartAt) { Add-Log 'GS 結束代碼為 2，依原批次檔規則重新啟動。'; $script:GSRestartAt = (Get-Date).AddSeconds(1) }
        if ($script:GSRestartAt -and (Get-Date) -ge $script:GSRestartAt) { $script:GSRestartAt = $null; try { Start-GS } catch { Add-Log "GS 自動重啟失敗：$($_.Exception.Message)" } }
    }
})
$timer.Start(); Add-Log '控制中心已開啟。此版本尚待本機首次測試。'
$form.Add_FormClosing({
    $script:Closing = $true; $timer.Stop()
    if (($script:LS -and -not $script:LS.HasExited) -or ($script:GS -and -not $script:GS.HasExited)) {
        $choice = [System.Windows.Forms.MessageBox]::Show('LS／GS 仍在執行。關閉控制中心不會關閉伺服器。確定離開？','確認離開',[System.Windows.Forms.MessageBoxButtons]::YesNo)
        if ($choice -ne [System.Windows.Forms.DialogResult]::Yes) { $_.Cancel = $true; $script:Closing = $false; $timer.Start() }
    }
})
[void]$form.ShowDialog()
 }
    $lsExternal = $external | Where-Object { $_.CommandLine -like '*LoginServer.jar*' }
    $gsExternal = $external | Where-Object { $_.CommandLine -like '*GameServer.jar*' }
    $lsRunning = ($script:LS -and -not $script:LS.HasExited) -or $lsExternal
    $gsRunning = ($script:GS -and -not $script:GS.HasExited) -or $gsExternal
    $svc = Get-Service -Name $MySqlService -ErrorAction SilentlyContinue
    $mysqlRunning = $svc -and $svc.Status -eq 'Running'
    $script:StatusLabel.Text = 'MySQL: ' + $(if($mysqlRunning){'運作中'}else{'停止'}) + '    LS: ' + $(if($lsRunning){'運作中'}else{'停止'}) + '    GS: ' + $(if($gsRunning){'運作中'}else{'停止'})
    if (-not $script:Closing) {
        if ($script:LS -and $script:LS.HasExited -and $script:LS.ExitCode -ne 0 -and -not $script:ManualStopLS -and -not $script:LSRestartAt) { Add-Log 'LS 已結束，將依原工作腳本等待 10 秒後重啟。'; $script:LSRestartAt = (Get-Date).AddSeconds(10) }
        if ($script:LSRestartAt -and (Get-Date) -ge $script:LSRestartAt) { $script:LSRestartAt = $null; try { Start-LS } catch { Add-Log "LS 自動重啟失敗：$($_.Exception.Message)" } }
        if ($script:GS -and $script:GS.HasExited -and -not $script:ManualStopGS -and $script:GS.ExitCode -eq 2 -and -not $script:GSRestartAt) { Add-Log 'GS 結束代碼為 2，依原批次檔規則重新啟動。'; $script:GSRestartAt = (Get-Date).AddSeconds(1) }
        if ($script:GSRestartAt -and (Get-Date) -ge $script:GSRestartAt) { $script:GSRestartAt = $null; try { Start-GS } catch { Add-Log "GS 自動重啟失敗：$($_.Exception.Message)" } }
    }
})
$timer.Start(); Add-Log '控制中心已開啟。此版本尚待本機首次測試。'
$form.Add_FormClosing({
    $script:Closing = $true; $timer.Stop()
    if (($script:LS -and -not $script:LS.HasExited) -or ($script:GS -and -not $script:GS.HasExited)) {
        $choice = [System.Windows.Forms.MessageBox]::Show('LS／GS 仍在執行。關閉控制中心不會關閉伺服器。確定離開？','確認離開',[System.Windows.Forms.MessageBoxButtons]::YesNo)
        if ($choice -ne [System.Windows.Forms.DialogResult]::Yes) { $_.Cancel = $true; $script:Closing = $false; $timer.Start() }
    }
})
[void]$form.ShowDialog()
 -and $_.CommandLine -like ('*' + $needle + '*') }
    if ($already) { throw "$Kind 已有 Java 程序在執行（PID=$($already.ProcessId)），為避免重複啟動已停止操作。" }
    if (-not (Test-Path -LiteralPath $Java)) { throw "找不到 Java 25：$Java" }
    if ($Kind -eq 'LS') {
        $work = Join-Path $Root 'login'; $cfg = Join-Path $work 'java.cfg'
        $jar = '..\libs\LoginServer.jar'; $out = Join-Path $LogRoot 'loginserver-console.log'
    } else {
        $work = Join-Path $Root 'game'; $cfg = Join-Path $work 'java.cfg'
        $jar = '..\libs\GameServer.jar'; $out = Join-Path $LogRoot 'gameserver-console.log'
    }
    $args = @(Read-JavaArgs $cfg)
    if ($Kind -eq 'GS') { $args += @('-Dbind.address=127.0.0.1','-Djava.net.preferIPv4Stack=true') }
    $args += @('-jar', $jar)
    $quoted = foreach ($a in $args) { if ($a -match '\s') { '"' + ($a -replace '"','\"') + '"' } else { $a } }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Java; $psi.Arguments = ($quoted -join ' ')
    $psi.WorkingDirectory = $work; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi; $p.EnableRaisingEvents = $true
    $outCopy = $out
    $p.add_OutputDataReceived({ param($sender,$e) if ($e.Data) { try { Add-Content -LiteralPath $outCopy -Value $e.Data -Encoding UTF8 } catch {} } })
    $p.add_ErrorDataReceived({ param($sender,$e) if ($e.Data) { try { Add-Content -LiteralPath $outCopy -Value ('[ERR] ' + $e.Data) -Encoding UTF8 } catch {} } })
    if (-not $p.Start()) { throw "$Kind 啟動失敗。" }
    $p.BeginOutputReadLine(); $p.BeginErrorReadLine()
    Add-Log "$Kind 已啟動，PID=$($p.Id)。"
    return $p
}
function Start-MySQL {
    $svc = Get-Service -Name $MySqlService -ErrorAction Stop
    if ($svc.Status -ne 'Running') {
        Start-Service -Name $MySqlService
        $svc.WaitForStatus('Running',[TimeSpan]::FromSeconds(30))
        Add-Log 'MySQL84 已啟動。'
    } else { Add-Log 'MySQL84 已在執行。' }
}
function Start-LS {
    if ($script:LS -and -not $script:LS.HasExited) { Add-Log 'LS 已在執行，略過。'; return }
    $script:LS = Start-ServerProcess 'LS'; $script:LSRestartAt = $null
}
function Start-GS {
    if ($script:GS -and -not $script:GS.HasExited) { Add-Log 'GS 已在執行，略過。'; return }
    $script:GS = Start-ServerProcess 'GS'; $script:GSRestartAt = $null
}
function Stop-One([string]$Kind) {
    $p = if ($Kind -eq 'GS') { $script:GS } else { $script:LS }
    if (-not $p -or $p.HasExited) { Add-Log "$Kind 目前沒有執行。"; return $true }
    try {
        Add-Log "向 $Kind 傳送 shutdown 指令，等待正常關機（最多 45 秒）..."
        $p.StandardInput.WriteLine('shutdown'); $p.StandardInput.Flush()
        if ($p.WaitForExit(45000)) { Add-Log "$Kind 已結束，ExitCode=$($p.ExitCode)。"; return $true }
        Add-Log "$Kind 尚未回應 shutdown。為保護資料，本啟動器不會強制終止程序。"
        return $false
    } catch { Add-Log "$Kind 安全停止失敗：$($_.Exception.Message)。未強制終止。"; return $false }
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'L2J Mobius - 伺服器控制中心'
$form.Size = New-Object System.Drawing.Size(720,520); $form.MinimumSize = New-Object System.Drawing.Size(720,520)
$form.StartPosition = 'CenterScreen'; $form.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',10)
$form.BackColor = [System.Drawing.Color]::FromArgb(245,247,250)
$header = New-Object System.Windows.Forms.Label
$header.Text = 'LINEAGE II  |  HIGH FIVE'
$header.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',17,[System.Drawing.FontStyle]::Bold)
$header.Location = New-Object System.Drawing.Point(22,18); $header.Size = New-Object System.Drawing.Size(650,36); $form.Controls.Add($header)
$sub = New-Object System.Windows.Forms.Label
$sub.Text = '私人 GitHub 安全更新・本機伺服器管理'
$sub.Location = New-Object System.Drawing.Point(25,57); $sub.Size = New-Object System.Drawing.Size(650,24)
$sub.ForeColor = [System.Drawing.Color]::DimGray; $form.Controls.Add($sub)
$script:StatusLabel = New-Object System.Windows.Forms.Label
$script:StatusLabel.Location = New-Object System.Drawing.Point(25,91); $script:StatusLabel.Size = New-Object System.Drawing.Size(650,28)
$script:StatusLabel.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',11,[System.Drawing.FontStyle]::Bold); $form.Controls.Add($script:StatusLabel)

$buttonSpecs = @(
    @{Text='同步更新';X=25;W=150;Name='sync'},
    @{Text='啟動伺服器';X=185;W=150;Name='start'},
    @{Text='安全停止';X=345;W=150;Name='stop'},
    @{Text='啟動遊戲';X=505;W=150;Name='client'}
)
foreach ($b in $buttonSpecs) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $b.Text; $btn.Name = $b.Name
    $btn.Location = New-Object System.Drawing.Point($b.X,135); $btn.Size = New-Object System.Drawing.Size($b.W,48)
    $btn.FlatStyle = 'Flat'; $btn.BackColor = [System.Drawing.Color]::White
    $btn.Add_Click({
        switch ($this.Name) {
            'sync' {
                if (($script:LS -and -not $script:LS.HasExited) -or ($script:GS -and -not $script:GS.HasExited)) {
                    [System.Windows.Forms.MessageBox]::Show('請先停止 LS／GS，再執行同步更新。','安全檢查') | Out-Null; return
                }
                if (-not (Test-Path -LiteralPath $SyncScript)) { [System.Windows.Forms.MessageBox]::Show("找不到更新程式：$SyncScript",'錯誤') | Out-Null; return }
                Add-Log '開始執行 GitHub 安全同步...'
                $tmpOut = Join-Path $LogRoot 'sync-last.log'; $tmpErr = Join-Path $LogRoot 'sync-error.log'
                $argLine = '-NoProfile -ExecutionPolicy Bypass -File "' + $SyncScript + '"'
                $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList $argLine -Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput $tmpOut -RedirectStandardError $tmpErr
                if (Test-Path $tmpOut) { Get-Content $tmpOut | ForEach-Object { Add-Log $_ } }
                if (Test-Path $tmpErr) { Get-Content $tmpErr | ForEach-Object { Add-Log ('[錯誤] ' + $_) } }
                if ($proc.ExitCode -eq 0) { [System.Windows.Forms.MessageBox]::Show('同步程序已完成。請查看紀錄確認更新結果。','同步更新') | Out-Null }
                else { [System.Windows.Forms.MessageBox]::Show("同步未完成，錯誤代碼：$($proc.ExitCode)" + [Environment]::NewLine + '請查看 launcher\logs\sync-error.log','同步更新') | Out-Null }
            }
            'start' {
                try { Start-MySQL; Start-Sleep -Seconds 2; Start-LS; Start-Sleep -Seconds 3; Start-GS }
                catch { Add-Log "啟動失敗：$($_.Exception.Message)"; [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'啟動失敗') | Out-Null }
            }
            'stop' {
                $gsOk = Stop-One 'GS'; $lsOk = Stop-One 'LS'
                if ($gsOk -and $lsOk) { Add-Log '停止流程完成。' }
                else { [System.Windows.Forms.MessageBox]::Show('至少一個伺服器未確認正常關機；為保護資料，沒有強制結束程序。請查看紀錄。','安全停止') | Out-Null }
            }
            'client' {
                if (Test-Path -LiteralPath $Client) { Start-Process -FilePath $Client; Add-Log '已啟動天堂二客戶端。' }
                else { [System.Windows.Forms.MessageBox]::Show("找不到客戶端：$Client",'錯誤') | Out-Null }
            }
        }
    })
    $form.Controls.Add($btn)
}
$script:LogBox = New-Object System.Windows.Forms.TextBox
$script:LogBox.Location = New-Object System.Drawing.Point(25,205); $script:LogBox.Size = New-Object System.Drawing.Size(650,245)
$script:LogBox.Multiline = $true; $script:LogBox.ScrollBars = 'Vertical'; $script:LogBox.ReadOnly = $true
$script:LogBox.Font = New-Object System.Drawing.Font('Consolas',9); $form.Controls.Add($script:LogBox)
$footer = New-Object System.Windows.Forms.Label
$footer.Text = '伺服器根目錄：D:\TT2AYWScjg    |    設定檔、JAR、資料庫不納入同步'
$footer.Location = New-Object System.Drawing.Point(25,458); $footer.Size = New-Object System.Drawing.Size(650,22)
$footer.ForeColor = [System.Drawing.Color]::DimGray; $form.Controls.Add($footer)

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 2000
$timer.Add_Tick({
    $lsRunning = $script:LS -and -not $script:LS.HasExited
    $gsRunning = $script:GS -and -not $script:GS.HasExited
    $svc = Get-Service -Name $MySqlService -ErrorAction SilentlyContinue
    $mysqlRunning = $svc -and $svc.Status -eq 'Running'
    $script:StatusLabel.Text = 'MySQL: ' + $(if($mysqlRunning){'運作中'}else{'停止'}) + '    LS: ' + $(if($lsRunning){'運作中'}else{'停止'}) + '    GS: ' + $(if($gsRunning){'運作中'}else{'停止'})
    if (-not $script:Closing) {
        if ($script:LS -and $script:LS.HasExited -and -not $script:LSRestartAt) { Add-Log 'LS 已結束，將依原工作腳本等待 10 秒後重啟。'; $script:LSRestartAt = (Get-Date).AddSeconds(10) }
        if ($script:LSRestartAt -and (Get-Date) -ge $script:LSRestartAt) { $script:LSRestartAt = $null; try { Start-LS } catch { Add-Log "LS 自動重啟失敗：$($_.Exception.Message)" } }
        if ($script:GS -and $script:GS.HasExited -and $script:GS.ExitCode -eq 2 -and -not $script:GSRestartAt) { Add-Log 'GS 結束代碼為 2，依原批次檔規則重新啟動。'; $script:GSRestartAt = (Get-Date).AddSeconds(1) }
        if ($script:GSRestartAt -and (Get-Date) -ge $script:GSRestartAt) { $script:GSRestartAt = $null; try { Start-GS } catch { Add-Log "GS 自動重啟失敗：$($_.Exception.Message)" } }
    }
})
$timer.Start(); Add-Log '控制中心已開啟。此版本尚待本機首次測試。'
$form.Add_FormClosing({
    $script:Closing = $true; $timer.Stop()
    if (($script:LS -and -not $script:LS.HasExited) -or ($script:GS -and -not $script:GS.HasExited)) {
        $choice = [System.Windows.Forms.MessageBox]::Show('LS／GS 仍在執行。關閉控制中心不會關閉伺服器。確定離開？','確認離開',[System.Windows.Forms.MessageBoxButtons]::YesNo)
        if ($choice -ne [System.Windows.Forms.DialogResult]::Yes) { $_.Cancel = $true; $script:Closing = $false; $timer.Start() }
    }
})
[void]$form.ShowDialog()
 -and $_.CommandLine -like ('*' + $needle + '*') }
        if ($external) { Add-Log "$Kind 是由其他啟動器啟動的；本控制中心不會強制終止外部程序。"; return $false }
        Add-Log "$Kind 目前沒有執行。"; return $true
    }
    if ($p.HasExited) { Add-Log "$Kind 目前沒有執行。"; return $true }
    try {
        Add-Log "向 $Kind 傳送 shutdown 指令，等待正常關機（最多 45 秒）..."
        $p.StandardInput.WriteLine('shutdown'); $p.StandardInput.Flush()
        if ($p.WaitForExit(45000)) { Add-Log "$Kind 已結束，ExitCode=$($p.ExitCode)。"; return $true }
        Add-Log "$Kind 尚未回應 shutdown。為保護資料，本啟動器不會強制終止程序。"
        return $false
    } catch { Add-Log "$Kind 安全停止失敗：$($_.Exception.Message)。未強制終止。"; return $false }
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'L2J Mobius - 伺服器控制中心'
$form.Size = New-Object System.Drawing.Size(720,520); $form.MinimumSize = New-Object System.Drawing.Size(720,520)
$form.StartPosition = 'CenterScreen'; $form.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',10)
$form.BackColor = [System.Drawing.Color]::FromArgb(245,247,250)
$header = New-Object System.Windows.Forms.Label
$header.Text = 'LINEAGE II  |  HIGH FIVE'
$header.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',17,[System.Drawing.FontStyle]::Bold)
$header.Location = New-Object System.Drawing.Point(22,18); $header.Size = New-Object System.Drawing.Size(650,36); $form.Controls.Add($header)
$sub = New-Object System.Windows.Forms.Label
$sub.Text = '私人 GitHub 安全更新・本機伺服器管理'
$sub.Location = New-Object System.Drawing.Point(25,57); $sub.Size = New-Object System.Drawing.Size(650,24)
$sub.ForeColor = [System.Drawing.Color]::DimGray; $form.Controls.Add($sub)
$script:StatusLabel = New-Object System.Windows.Forms.Label
$script:StatusLabel.Location = New-Object System.Drawing.Point(25,91); $script:StatusLabel.Size = New-Object System.Drawing.Size(650,28)
$script:StatusLabel.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',11,[System.Drawing.FontStyle]::Bold); $form.Controls.Add($script:StatusLabel)

$buttonSpecs = @(
    @{Text='同步更新';X=25;W=150;Name='sync'},
    @{Text='啟動伺服器';X=185;W=150;Name='start'},
    @{Text='安全停止';X=345;W=150;Name='stop'},
    @{Text='啟動遊戲';X=505;W=150;Name='client'}
)
foreach ($b in $buttonSpecs) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $b.Text; $btn.Name = $b.Name
    $btn.Location = New-Object System.Drawing.Point($b.X,135); $btn.Size = New-Object System.Drawing.Size($b.W,48)
    $btn.FlatStyle = 'Flat'; $btn.BackColor = [System.Drawing.Color]::White
    $btn.Add_Click({
        switch ($this.Name) {
            'sync' {
                if (($script:LS -and -not $script:LS.HasExited) -or ($script:GS -and -not $script:GS.HasExited)) {
                    [System.Windows.Forms.MessageBox]::Show('請先停止 LS／GS，再執行同步更新。','安全檢查') | Out-Null; return
                }
                if (-not (Test-Path -LiteralPath $SyncScript)) { [System.Windows.Forms.MessageBox]::Show("找不到更新程式：$SyncScript",'錯誤') | Out-Null; return }
                Add-Log '開始執行 GitHub 安全同步...'
                $tmpOut = Join-Path $LogRoot 'sync-last.log'; $tmpErr = Join-Path $LogRoot 'sync-error.log'
                $argLine = '-NoProfile -ExecutionPolicy Bypass -File "' + $SyncScript + '"'
                $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList $argLine -Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput $tmpOut -RedirectStandardError $tmpErr
                if (Test-Path $tmpOut) { Get-Content $tmpOut | ForEach-Object { Add-Log $_ } }
                if (Test-Path $tmpErr) { Get-Content $tmpErr | ForEach-Object { Add-Log ('[錯誤] ' + $_) } }
                if ($proc.ExitCode -eq 0) { [System.Windows.Forms.MessageBox]::Show('同步程序已完成。請查看紀錄確認更新結果。','同步更新') | Out-Null }
                else { [System.Windows.Forms.MessageBox]::Show("同步未完成，錯誤代碼：$($proc.ExitCode)" + [Environment]::NewLine + '請查看 launcher\logs\sync-error.log','同步更新') | Out-Null }
            }
            'start' {
                try { Start-MySQL; Start-Sleep -Seconds 2; Start-LS; Start-Sleep -Seconds 3; Start-GS }
                catch { Add-Log "啟動失敗：$($_.Exception.Message)"; [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'啟動失敗') | Out-Null }
            }
            'stop' {
                $gsOk = Stop-One 'GS'; $lsOk = Stop-One 'LS'
                if ($gsOk -and $lsOk) { Add-Log '停止流程完成。' }
                else { [System.Windows.Forms.MessageBox]::Show('至少一個伺服器未確認正常關機；為保護資料，沒有強制結束程序。請查看紀錄。','安全停止') | Out-Null }
            }
            'client' {
                if (Test-Path -LiteralPath $Client) { Start-Process -FilePath $Client; Add-Log '已啟動天堂二客戶端。' }
                else { [System.Windows.Forms.MessageBox]::Show("找不到客戶端：$Client",'錯誤') | Out-Null }
            }
        }
    })
    $form.Controls.Add($btn)
}
$script:LogBox = New-Object System.Windows.Forms.TextBox
$script:LogBox.Location = New-Object System.Drawing.Point(25,205); $script:LogBox.Size = New-Object System.Drawing.Size(650,245)
$script:LogBox.Multiline = $true; $script:LogBox.ScrollBars = 'Vertical'; $script:LogBox.ReadOnly = $true
$script:LogBox.Font = New-Object System.Drawing.Font('Consolas',9); $form.Controls.Add($script:LogBox)
$footer = New-Object System.Windows.Forms.Label
$footer.Text = '伺服器根目錄：D:\TT2AYWScjg    |    設定檔、JAR、資料庫不納入同步'
$footer.Location = New-Object System.Drawing.Point(25,458); $footer.Size = New-Object System.Drawing.Size(650,22)
$footer.ForeColor = [System.Drawing.Color]::DimGray; $form.Controls.Add($footer)

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 2000
$timer.Add_Tick({
    $lsRunning = $script:LS -and -not $script:LS.HasExited
    $gsRunning = $script:GS -and -not $script:GS.HasExited
    $svc = Get-Service -Name $MySqlService -ErrorAction SilentlyContinue
    $mysqlRunning = $svc -and $svc.Status -eq 'Running'
    $script:StatusLabel.Text = 'MySQL: ' + $(if($mysqlRunning){'運作中'}else{'停止'}) + '    LS: ' + $(if($lsRunning){'運作中'}else{'停止'}) + '    GS: ' + $(if($gsRunning){'運作中'}else{'停止'})
    if (-not $script:Closing) {
        if ($script:LS -and $script:LS.HasExited -and $script:LS.ExitCode -ne 0 -and -not $script:ManualStopLS -and -not $script:LSRestartAt) { Add-Log 'LS 已結束，將依原工作腳本等待 10 秒後重啟。'; $script:LSRestartAt = (Get-Date).AddSeconds(10) }
        if ($script:LSRestartAt -and (Get-Date) -ge $script:LSRestartAt) { $script:LSRestartAt = $null; try { Start-LS } catch { Add-Log "LS 自動重啟失敗：$($_.Exception.Message)" } }
        if ($script:GS -and $script:GS.HasExited -and -not $script:ManualStopGS -and $script:GS.ExitCode -eq 2 -and -not $script:GSRestartAt) { Add-Log 'GS 結束代碼為 2，依原批次檔規則重新啟動。'; $script:GSRestartAt = (Get-Date).AddSeconds(1) }
        if ($script:GSRestartAt -and (Get-Date) -ge $script:GSRestartAt) { $script:GSRestartAt = $null; try { Start-GS } catch { Add-Log "GS 自動重啟失敗：$($_.Exception.Message)" } }
    }
})
$timer.Start(); Add-Log '控制中心已開啟。此版本尚待本機首次測試。'
$form.Add_FormClosing({
    $script:Closing = $true; $timer.Stop()
    if (($script:LS -and -not $script:LS.HasExited) -or ($script:GS -and -not $script:GS.HasExited)) {
        $choice = [System.Windows.Forms.MessageBox]::Show('LS／GS 仍在執行。關閉控制中心不會關閉伺服器。確定離開？','確認離開',[System.Windows.Forms.MessageBoxButtons]::YesNo)
        if ($choice -ne [System.Windows.Forms.DialogResult]::Yes) { $_.Cancel = $true; $script:Closing = $false; $timer.Start() }
    }
})
[void]$form.ShowDialog()
 -and $_.CommandLine -like ('*' + $needle + '*') }
    if ($already) { throw "$Kind 已有 Java 程序在執行（PID=$($already.ProcessId)），為避免重複啟動已停止操作。" }
    if (-not (Test-Path -LiteralPath $Java)) { throw "找不到 Java 25：$Java" }
    if ($Kind -eq 'LS') {
        $work = Join-Path $Root 'login'; $cfg = Join-Path $work 'java.cfg'
        $jar = '..\libs\LoginServer.jar'; $out = Join-Path $LogRoot 'loginserver-console.log'
    } else {
        $work = Join-Path $Root 'game'; $cfg = Join-Path $work 'java.cfg'
        $jar = '..\libs\GameServer.jar'; $out = Join-Path $LogRoot 'gameserver-console.log'
    }
    $args = @(Read-JavaArgs $cfg)
    if ($Kind -eq 'GS') { $args += @('-Dbind.address=127.0.0.1','-Djava.net.preferIPv4Stack=true') }
    $args += @('-jar', $jar)
    $quoted = foreach ($a in $args) { if ($a -match '\s') { '"' + ($a -replace '"','\"') + '"' } else { $a } }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Java; $psi.Arguments = ($quoted -join ' ')
    $psi.WorkingDirectory = $work; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi; $p.EnableRaisingEvents = $true
    $outCopy = $out
    $p.add_OutputDataReceived({ param($sender,$e) if ($e.Data) { try { Add-Content -LiteralPath $outCopy -Value $e.Data -Encoding UTF8 } catch {} } })
    $p.add_ErrorDataReceived({ param($sender,$e) if ($e.Data) { try { Add-Content -LiteralPath $outCopy -Value ('[ERR] ' + $e.Data) -Encoding UTF8 } catch {} } })
    if (-not $p.Start()) { throw "$Kind 啟動失敗。" }
    $p.BeginOutputReadLine(); $p.BeginErrorReadLine()
    Add-Log "$Kind 已啟動，PID=$($p.Id)。"
    return $p
}
function Start-MySQL {
    $svc = Get-Service -Name $MySqlService -ErrorAction Stop
    if ($svc.Status -ne 'Running') {
        Start-Service -Name $MySqlService
        $svc.WaitForStatus('Running',[TimeSpan]::FromSeconds(30))
        Add-Log 'MySQL84 已啟動。'
    } else { Add-Log 'MySQL84 已在執行。' }
}
function Start-LS {
    if ($script:LS -and -not $script:LS.HasExited) { Add-Log 'LS 已在執行，略過。'; return }
    $script:LS = Start-ServerProcess 'LS'; $script:LSRestartAt = $null
}
function Start-GS {
    if ($script:GS -and -not $script:GS.HasExited) { Add-Log 'GS 已在執行，略過。'; return }
    $script:GS = Start-ServerProcess 'GS'; $script:GSRestartAt = $null
}
function Stop-One([string]$Kind) {
    $p = if ($Kind -eq 'GS') { $script:GS } else { $script:LS }
    if (-not $p -or $p.HasExited) { Add-Log "$Kind 目前沒有執行。"; return $true }
    try {
        Add-Log "向 $Kind 傳送 shutdown 指令，等待正常關機（最多 45 秒）..."
        $p.StandardInput.WriteLine('shutdown'); $p.StandardInput.Flush()
        if ($p.WaitForExit(45000)) { Add-Log "$Kind 已結束，ExitCode=$($p.ExitCode)。"; return $true }
        Add-Log "$Kind 尚未回應 shutdown。為保護資料，本啟動器不會強制終止程序。"
        return $false
    } catch { Add-Log "$Kind 安全停止失敗：$($_.Exception.Message)。未強制終止。"; return $false }
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'L2J Mobius - 伺服器控制中心'
$form.Size = New-Object System.Drawing.Size(720,520); $form.MinimumSize = New-Object System.Drawing.Size(720,520)
$form.StartPosition = 'CenterScreen'; $form.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',10)
$form.BackColor = [System.Drawing.Color]::FromArgb(245,247,250)
$header = New-Object System.Windows.Forms.Label
$header.Text = 'LINEAGE II  |  HIGH FIVE'
$header.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',17,[System.Drawing.FontStyle]::Bold)
$header.Location = New-Object System.Drawing.Point(22,18); $header.Size = New-Object System.Drawing.Size(650,36); $form.Controls.Add($header)
$sub = New-Object System.Windows.Forms.Label
$sub.Text = '私人 GitHub 安全更新・本機伺服器管理'
$sub.Location = New-Object System.Drawing.Point(25,57); $sub.Size = New-Object System.Drawing.Size(650,24)
$sub.ForeColor = [System.Drawing.Color]::DimGray; $form.Controls.Add($sub)
$script:StatusLabel = New-Object System.Windows.Forms.Label
$script:StatusLabel.Location = New-Object System.Drawing.Point(25,91); $script:StatusLabel.Size = New-Object System.Drawing.Size(650,28)
$script:StatusLabel.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI',11,[System.Drawing.FontStyle]::Bold); $form.Controls.Add($script:StatusLabel)

$buttonSpecs = @(
    @{Text='同步更新';X=25;W=150;Name='sync'},
    @{Text='啟動伺服器';X=185;W=150;Name='start'},
    @{Text='安全停止';X=345;W=150;Name='stop'},
    @{Text='啟動遊戲';X=505;W=150;Name='client'}
)
foreach ($b in $buttonSpecs) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $b.Text; $btn.Name = $b.Name
    $btn.Location = New-Object System.Drawing.Point($b.X,135); $btn.Size = New-Object System.Drawing.Size($b.W,48)
    $btn.FlatStyle = 'Flat'; $btn.BackColor = [System.Drawing.Color]::White
    $btn.Add_Click({
        switch ($this.Name) {
            'sync' {
                if (($script:LS -and -not $script:LS.HasExited) -or ($script:GS -and -not $script:GS.HasExited)) {
                    [System.Windows.Forms.MessageBox]::Show('請先停止 LS／GS，再執行同步更新。','安全檢查') | Out-Null; return
                }
                if (-not (Test-Path -LiteralPath $SyncScript)) { [System.Windows.Forms.MessageBox]::Show("找不到更新程式：$SyncScript",'錯誤') | Out-Null; return }
                Add-Log '開始執行 GitHub 安全同步...'
                $tmpOut = Join-Path $LogRoot 'sync-last.log'; $tmpErr = Join-Path $LogRoot 'sync-error.log'
                $argLine = '-NoProfile -ExecutionPolicy Bypass -File "' + $SyncScript + '"'
                $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList $argLine -Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput $tmpOut -RedirectStandardError $tmpErr
                if (Test-Path $tmpOut) { Get-Content $tmpOut | ForEach-Object { Add-Log $_ } }
                if (Test-Path $tmpErr) { Get-Content $tmpErr | ForEach-Object { Add-Log ('[錯誤] ' + $_) } }
                if ($proc.ExitCode -eq 0) { [System.Windows.Forms.MessageBox]::Show('同步程序已完成。請查看紀錄確認更新結果。','同步更新') | Out-Null }
                else { [System.Windows.Forms.MessageBox]::Show("同步未完成，錯誤代碼：$($proc.ExitCode)" + [Environment]::NewLine + '請查看 launcher\logs\sync-error.log','同步更新') | Out-Null }
            }
            'start' {
                try { Start-MySQL; Start-Sleep -Seconds 2; Start-LS; Start-Sleep -Seconds 3; Start-GS }
                catch { Add-Log "啟動失敗：$($_.Exception.Message)"; [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'啟動失敗') | Out-Null }
            }
            'stop' {
                $gsOk = Stop-One 'GS'; $lsOk = Stop-One 'LS'
                if ($gsOk -and $lsOk) { Add-Log '停止流程完成。' }
                else { [System.Windows.Forms.MessageBox]::Show('至少一個伺服器未確認正常關機；為保護資料，沒有強制結束程序。請查看紀錄。','安全停止') | Out-Null }
            }
            'client' {
                if (Test-Path -LiteralPath $Client) { Start-Process -FilePath $Client; Add-Log '已啟動天堂二客戶端。' }
                else { [System.Windows.Forms.MessageBox]::Show("找不到客戶端：$Client",'錯誤') | Out-Null }
            }
        }
    })
    $form.Controls.Add($btn)
}
$script:LogBox = New-Object System.Windows.Forms.TextBox
$script:LogBox.Location = New-Object System.Drawing.Point(25,205); $script:LogBox.Size = New-Object System.Drawing.Size(650,245)
$script:LogBox.Multiline = $true; $script:LogBox.ScrollBars = 'Vertical'; $script:LogBox.ReadOnly = $true
$script:LogBox.Font = New-Object System.Drawing.Font('Consolas',9); $form.Controls.Add($script:LogBox)
$footer = New-Object System.Windows.Forms.Label
$footer.Text = '伺服器根目錄：D:\TT2AYWScjg    |    設定檔、JAR、資料庫不納入同步'
$footer.Location = New-Object System.Drawing.Point(25,458); $footer.Size = New-Object System.Drawing.Size(650,22)
$footer.ForeColor = [System.Drawing.Color]::DimGray; $form.Controls.Add($footer)

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 2000
$timer.Add_Tick({
    $lsRunning = $script:LS -and -not $script:LS.HasExited
    $gsRunning = $script:GS -and -not $script:GS.HasExited
    $svc = Get-Service -Name $MySqlService -ErrorAction SilentlyContinue
    $mysqlRunning = $svc -and $svc.Status -eq 'Running'
    $script:StatusLabel.Text = 'MySQL: ' + $(if($mysqlRunning){'運作中'}else{'停止'}) + '    LS: ' + $(if($lsRunning){'運作中'}else{'停止'}) + '    GS: ' + $(if($gsRunning){'運作中'}else{'停止'})
    if (-not $script:Closing) {
        if ($script:LS -and $script:LS.HasExited -and -not $script:LSRestartAt) { Add-Log 'LS 已結束，將依原工作腳本等待 10 秒後重啟。'; $script:LSRestartAt = (Get-Date).AddSeconds(10) }
        if ($script:LSRestartAt -and (Get-Date) -ge $script:LSRestartAt) { $script:LSRestartAt = $null; try { Start-LS } catch { Add-Log "LS 自動重啟失敗：$($_.Exception.Message)" } }
        if ($script:GS -and $script:GS.HasExited -and $script:GS.ExitCode -eq 2 -and -not $script:GSRestartAt) { Add-Log 'GS 結束代碼為 2，依原批次檔規則重新啟動。'; $script:GSRestartAt = (Get-Date).AddSeconds(1) }
        if ($script:GSRestartAt -and (Get-Date) -ge $script:GSRestartAt) { $script:GSRestartAt = $null; try { Start-GS } catch { Add-Log "GS 自動重啟失敗：$($_.Exception.Message)" } }
    }
})
$timer.Start(); Add-Log '控制中心已開啟。此版本尚待本機首次測試。'
$form.Add_FormClosing({
    $script:Closing = $true; $timer.Stop()
    if (($script:LS -and -not $script:LS.HasExited) -or ($script:GS -and -not $script:GS.HasExited)) {
        $choice = [System.Windows.Forms.MessageBox]::Show('LS／GS 仍在執行。關閉控制中心不會關閉伺服器。確定離開？','確認離開',[System.Windows.Forms.MessageBoxButtons]::YesNo)
        if ($choice -ne [System.Windows.Forms.DialogResult]::Yes) { $_.Cancel = $true; $script:Closing = $false; $timer.Start() }
    }
})
[void]$form.ShowDialog()
