# L2J Mobius High Five - 控制中心與安全同步

## 控制中心
- `L2-ControlCenter.ps1`：Windows PowerShell 5.1 圖形控制介面。
- `Start-L2-ControlCenter.vbs`：隱藏 PowerShell 啟動入口。
- `Install-L2-ControlCenter.ps1`：安裝到 `D:\TT2AYWScjg\launcher` 並建立桌面捷徑。
- `Sync-L2Updates.ps1`：私人 GitHub 安全同步元件。

## 安裝
1. 在本機 Git 專案根目錄執行 `git pull origin main`。
2. 以 PowerShell 5.1 執行：
   `powershell -NoProfile -ExecutionPolicy Bypass -File .\launcher\Install-L2-ControlCenter.ps1`
3. 從桌面開啟「L2J 伺服器控制中心」。

安裝程式只複製控制中心檔案及建立捷徑，不會啟動或停止伺服器，也不會覆蓋賣家提供的 `L2-OneClick.exe`。

## 控制中心功能
- 同步更新：要求 LS／GS 停止後才執行安全同步。
- 啟動伺服器：使用 `NapMysqlTool\\mysql-8.0.39-winx64\\my.ini` 啟動隨附 MySQL 8.0.39（資料目錄沿用原本 data、連接埠 3306），確認 TCP 3306 就緒後才啟動 LS，再啟動 GS。
- 安全停止：依序向 GS、LS 的標準輸入傳送 `shutdown`，最多等待 45 秒；未確認停止時不會強制終止程序。
- 啟動遊戲：開啟 `client\System_tw\L2.exe`。
- 狀態列會顯示由控制中心或其他啟動器執行的 LS／GS。

## 伺服器啟動參數
沿用本機 `jdk-25.0.4\bin\java.exe`、`login\java.cfg`、`game\java.cfg` 及原本的 JAR 路徑。GS 保留原有 bind.address 與 IPv4 參數。LS 非零結束後等待 10 秒重啟；GS 僅在結束代碼 2 時重啟。

## 安全同步範圍
僅同步以下 GitHub 路徑：
- game/data/html
- game/data/spawns
- game/data/stats
- game/data/buylists
- game/data/multisell
- game/data/scripts

同步前確認 LS／GS 未執行，計算 SHA-256 差異，並先備份將被覆蓋的本機檔案。採新增／覆蓋，不刪除本機額外檔案。

明確排除：game/config、login/config、Database.ini、IP 設定、hexid、db_installer、SQL、資料庫內容、libs、JAR、Java 執行環境、client、logs、geodata、玩家資料。

## 環境需求與注意事項
- Windows PowerShell 5.1、Git for Windows、Git Credential Manager。
- 預設伺服器目錄：`D:\TT2AYWScjg`。
- 本版尚未在使用者電腦完成首次啟動測試。尤其「安全停止」所使用的 Java 標準輸入 `shutdown` 指令，必須在首次測試確認伺服器有正常回應；逾時會保留程序，不會強制結束。
