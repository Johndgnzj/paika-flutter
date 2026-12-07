# 授權改版：發布與回復手冊

日期：2026-12-07（Asia/Taipei）。適用 Firebase 專案／Hosting site：`paika-13250`。

## 發布原則

本次採可逐步啟用的改版，不搬走 Firestore、不改名或刪除原有牌局、玩家、設定欄位。授權文件與既有遊戲資料分開。程式回復時保留改版後新增的牌局，不把整個資料庫倒回過去。

**目前僅完成本機實作與下列驗證；沒有部署線上程式、Rules，也沒有啟用正式授權模式。正式環境的備份與還原演練尚未執行，不能宣告已完成線上回復驗收。**

## 各層如何回復

| 出錯範圍 | 第一個處置 | 保留／限制 |
| --- | --- | --- |
| 授權錯配、正常帳號突然被鎖 | 管理員「功能授權設定」→填原因→「恢復原有功能（相容模式）」 | 設為 `config/accessControl.mode = legacy`，既有登入帳號恢復原功能；個人授權、玩家、牌局不刪除。離線裝置重連後才更新 |
| Web 畫面或流程異常 | 先恢復相容模式，再將保留的不可變 Hosting version 發布回 live | 回復的是程式；保留新版期間的牌局；已開啟頁面須重新整理，離線快取可能尚未更新 |
| Rules 權限異常 | 優先保留已驗證的相容 Rules，修復規則；必要時以備份的「實際線上規則」發布回復 | Web／Rules 是不同發布單位。不能只退 Web，留下 enforced 讓舊版被拒；也不能直接退到不允許新版讀取 config 的舊 Rules |
| 原生 App 程式異常 | 遠端恢復相容模式；停止擴大發佈，重建舊邏輯並提高版本與 build number 再上架 | 商店已安裝的新版無法保證直接降回舊包；不得要求使用者解除安裝，以免丟掉本機紀錄 |
| 已確認資料損毀 | 停止有問題的寫入；把備份還原到另一個資料庫比對，再規劃選擇性修復 | 不自動覆寫正式 DB；需保留事發後仍正確的新資料。程式 bug 不構成全庫回灌理由 |

## 已落實的保護

- `scripts/release_checkpoint.py` 保存 Git HEAD、完整 Git 歷史 bundle、工作目錄所有未忽略的來源檔（包含未提交變更），附 SHA-256。排除金鑰及環境機密；不等於雲端備份。
- 本次改授權前的 checkpoint：`.release-backups/20261207T102958Z-before-access-rollout`，204 個來源檔。已校驗、實際解壓到全新目錄 `/tmp/paika-pre-access-restore-20261207`；Git bundle 完整性也驗證成功。HEAD 是 `de77504`，尚未證明它就是目前線上 Hosting 的版本。
- `FeatureAccess` 分別管理玩家管理與歷程統計。config 確認不存在或 `schemaVersion=1, mode=legacy` 時保留既有登入功能；新安裝尚未取得設定、未知 schema、錯誤 mode 均不自行放行。訂閱失敗保留最後確認的設定，不把網路錯誤當作解除授權。
- `mode=enforced` 才依全域開關、帳號功能設定及撤銷狀態管制；不在此批擅自決定雲端同步或 AI 的收費權益。
- 管理頁需要 Firebase `admin` custom claim；以交易檢查 revision，變更原因必填，同一筆交易寫入 before／after 稽核紀錄。人工 override 不覆蓋原有商店來源或 active／revoked 欄位。一般帳號不能自行改授權。
- 原有 games、playerProfiles 與設定資料格式未變；保留 `de77504` 的資料讀取程式於 `test/fixtures/legacy_v3_4_3`，用它讀取新版實際保存的牌局、分數、玩家、設定。
- main 自動部署與本機 `scripts/deploy.sh` 改為只發預覽站；正式發佈獨立操作，固定到已審查的不可變 Hosting version，不重新編譯另一份程式冒充預覽成果。
- 正式 Hosting 發佈工具預設 dry-run；執行時先檢查目前 live ID、保存實際線上 Rules、核對可用的資料備份／還原驗收，再將原 live 複製到有效 30 天的 rollback channel。保留成功、再次確認 live 未變才切換。失敗會停下並留下 receipt。
- 推進新版前須通過 Flutter／Python 回歸與獨立 demo 專案的 Rules Emulator 測試。緊急 Hosting 回復可略過新版測試，仍必須保存與核對 live；不變更正式資料。

本機 checkpoint 目前仍只在此工作目錄，沒有另存遠端 Git tag 或異地備份。部署前須把 checkpoint 與發佈收據另存可取回的受控位置，不能把只有本機一份視為災難復原。

## 發布順序與門檻

1. 在獨立 Firebase 測試專案／Emulator 驗證下方清單。**目前 Hosting 預覽仍使用正式 Firebase 設定；預覽網址不等於資料隔離**，不能在預覽測試時隨意改正式全域 config。
2. 完成 Rules Emulator 測試，再保存「實際線上 Rules」及本次來源 checkpoint。Rules 必須先以相容模式部署、確認新舊客戶端都可操作，不能與授權強制啟用綁成一個動作。
3. 為正式 Firestore 備妥 READY 備份，snapshot 不超過 24 小時、至少再保留 7 天；將**同一份備份**還原到 `rollback-drill-*` 新資料庫，人工核對牌局數、代表牌局分數／明細、玩家與設定，保存驗收收據。這會使用備份／暫存 DB 的雲端資源，目前尚未建立或計費。
4. 在測試環境走完「舊版→新版→記分→相容模式→舊版讀取／續記」。另外測未授權、部分授權、全域停用、撤銷、切帳號、離線重連與不同版裝置共用帳號。
5. 審查預覽站對應的 Hosting version ID 與該版本來源／CI 結果；記錄原 live version ID。先以 legacy 發布新版程式、驗證，再配置既有帳號權益。未完成既有帳號授權與混合版本驗收，不切 enforced。
6. 使用正式發佈工具執行；新版本首輪出現登入失敗、無法開局／續記、分數異常、玩家資料缺失或大量 PERMISSION_DENIED，就停止擴大發佈並回復。兩種版本要能同時存在，不能假設所有裝置會立刻更新。
7. 預覽、rollback channel 與 CI artifacts 都有期限，30 天內需完成這輪觀察並另存長期來源／收據；不可在觀察期手動刪除保留的 Hosting version。尚未設定 GitHub production environment reviewer／分支保護，部署腳本的限制也不是 IAM 層的禁止。

## 操作命令

所有範例預設僅檢查或 dry-run；ID 必須取自實際結果，不把範例字串當作版本。

```bash
# 建立來源 checkpoint（含未提交變更）
python3 scripts/release_checkpoint.py --label before-release

# 驗證與解壓到「不存在」的新目錄；不覆蓋工作目錄
python3 scripts/release_checkpoint.py \
  --verify .release-backups/20261207T102958Z-before-access-rollout \
  --extract-to /tmp/paika-restore-review

# 查看實際 Hosting live／preview 的 release.version.name
firebase hosting:channel:list --site paika-13250 --project paika-13250 --json

# 預覽程式，不改 live（仍連目前配置的 Firebase）
./scripts/deploy.sh

# 發布新版：預設只顯示計畫，完成備份／演練後才加 --execute
python3 scripts/hosting_release.py promote \
  --version REVIEWED_NEW_VERSION_ID --expected-live CURRENT_LIVE_VERSION_ID \
  --backup projects/paika-13250/locations/REGION/backups/BACKUP_ID \
  --restore-drill /path/to/accepted-restore-drill.json

# 緊急 Web 回復：先將授權 mode 恢復 legacy；預設仍是 dry-run
python3 scripts/hosting_release.py rollback \
  --version PRESERVED_OLD_VERSION_ID --expected-live BROKEN_LIVE_VERSION_ID
```

正式 `--execute` 需要已授權的 Firebase CLI、gcloud，及讀取 Rules／Firestore backup、保留／發布 Hosting 的權限。腳本不輸出 access token。GitHub 的手動 `hosting-release.yml` 使用既有 service account secret；實際 IAM 權限尚未驗證。發佈視窗內維持單一操作者，GitHub concurrency 不能阻止其他人同時操作 Console。

工具的回復底層是 `firebase hosting:clone SITE:@VERSION_ID SITE:live`，不是把 live 複製回 live。若工具因 Rules API／憑證等因素無法執行，可在 Firebase Console Hosting release history 選已記錄的舊 release 執行 Rollback，記下前後版本並完成同樣驗證；此例外操作不會自動保存新收據或回復授權。

若管理頁本身無法使用，由具正式專案權限的管理員於 Firebase Console 確認／修復 `config/accessControl` 的 `schemaVersion: 1`、`mode: legacy`，保留其他欄位與個人 entitlement，並補記事件、修改前後值與原因。這是具權限操作者的緊急處置，不提供一般客戶端繞過規則的入口。

還原演練收據需來自**實際驗收**，至少具備下列欄位，不能預填成功：

```json
{
  "backupResource": "projects/paika-13250/locations/REGION/backups/BACKUP_ID",
  "targetDatabase": "projects/paika-13250/databases/rollback-drill-YYYYMMDD",
  "checksPassed": true,
  "checkedBy": "實際驗收者",
  "checkedAt": "實際時間",
  "evidence": "牌局數／抽樣分數與玩家資料核對紀錄"
}
```

工具會向雲端確認備份 READY、時間／保留期及獨立 DB 存在；內容核對仍依驗收者提供的證據，不冒充腳本自動驗證了所有資料。含個資的內容核對紀錄不要放公開 repo；workflow receipt 路徑須使用去識別化版本。

## 驗證紀錄與待完成事項

| 項目 | 本次結果 |
| --- | --- |
| 舊來源還原 | 204 個檔案校驗並實際解壓，完整 Git bundle 驗證通過 |
| Flutter 回歸 | 12 suites／70 案例通過，含授權開關回復與 N-1 模型讀取；本環境禁用本機 socket，以 Flutter tester VM 執行相同 suite，非真機測試 |
| 發布保護工具 | Python 13 個單元測試通過；含 live 變更、缺備份、保留舊版失敗、checksum 損毀與禁止覆蓋來源。雲端 API／clone 行為使用 mock，未執行正式切版 |
| 靜態分析／Web | 結果見同日實作紀錄；不取代原生打包與真機 |
| Rules | 已備妥 17 個真實 Rules Emulator 案例；本機先遇 Java 17，改用 Android Studio 內建 Java 21 後，仍因 localhost listen EPERM 無法啟動；**尚未通過**。CI 使用 Java 21，且發布新版須等待成功 |
| 正式備份／Hosting 退版 | 尚未執行；目前未核實 live ID、READY backup、實際還原演練或正式環境 IAM，故正式發布尚不可執行 |
| 原生 | 尚無可發佈 IPA／AAB；升級與舊邏輯重發測試需待依賴、簽章與開發者帳號完成 |

統計是依已下載的牌局在本機計算，這批的「統計授權」是產品 UI／操作限制，不是對自有原始資料的加密 DRM。Firestore 玩家寫入則有 Rules 檢查；既有連結碼／跨帳號規則另有安全驗收待辦。

新增訪客紀錄使用獨立身分與 namespace，回復到原始 `de77504` 不會刪除紀錄，但那版沒有訪客入口，所以無法直接操作這些訪客紀錄。優先只退本次授權改版，保留第一批訪客版本；若必須退更早版本，先匯出訪客牌局，不能假裝舊版已提供訪客 UI，也不能自動把它歸到下一個登入帳號。

## 官方機制參考

- [Firebase Hosting 版本、保留與 rollback](https://firebase.google.com/docs/hosting/manage-hosting-resources)
- [Firestore 備份與還原至新資料庫](https://firebase.google.com/docs/firestore/backups)
- [Apple：已上架 App 無法回到前一個版本，需建立新版本](https://developer.apple.com/help/app-store-connect/update-your-app/create-a-new-version/)
- [Android：更新版 versionCode 必須遞增](https://developer.android.com/studio/publish/versioning)
