# L2J Launcher / Safe Sync

這個資料夾提供 L2J 私人伺服器的安全更新元件。

## 目前同步範圍
僅同步以下 GitHub 路徑到本機伺服器目錄：
- game/data/html
- game/data/spawns
- game/data/stats
- game/data/buylists
- game/data/multisell
- game/data/scripts

同步前會確認 LS/GS 未執行，下載到本機 Git 快取，計算 SHA-256 差異，並先備份即將被覆蓋的檔案。同步採新增／覆蓋，不會刪除本機額外檔案。

## 明確排除
- game/config、login/config
- Database.ini、ipconfig、hexid
- db_installer、SQL 匯入及資料庫內容
- libs、JAR、Java 執行環境
- client、logs、geodata、玩家資料

## 使用前提
- Windows PowerShell 5.1
- Git for Windows
- 已授權 Git Credential Manager 存取私人 GitHub 儲存庫
- 預設本機目錄：D:\TT2AYWScjg

## 尚未整合的部分
GS/LS 的實際啟動與關閉命令必須先與本機目前可正常運作的啟動方式核對；本更新器不會猜測或替換現有啟動器。完成核對後，才把同步、啟動、關閉整合進控制中心。
