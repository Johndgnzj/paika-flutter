# 上架前第一批修正與功能實作

日期：2026-12-07（Asia/Taipei）。本批為工作目錄內的程式變更，尚未部署 Web、Firestore Rules，亦未送審或建立商店商品。

## 同日後續決策與回復保護（取代下方第一批權益／收費實作假設）

依後續討論，先保留 Firestore，新增管理員可控的功能授權與相容模式；付費下載或 IAP 的最終串接方式尚未定案。下方第一批「未付費即鎖」及「必須新增 IAP」不再是當前發布方案。

- `config/accessControl` 缺省或 legacy 時維持既有登入功能；enforced 才依全域與帳號開關控制玩家管理／歷程統計。管理員變更含原因、revision 與交易內稽核；核心牌局記分不跟著關閉。
- 原始碼 checkpoint 已校驗並實際還原，Web 正式發佈改採保留 live 後切不可變版本；來源、實際線上 Rules、資料備份與 Hosting 版本分開保存。詳見[發布與回復手冊](ROLLBACK_RUNBOOK_2026-12-07.md)。目前沒有部署任何新程式或規則。
- 最新 Flutter 回歸為 12 suites／70 案例通過，含用 `de77504` 的舊模型讀取新版保存資料；Python 發布保護測試 13 案例通過（雲端操作使用 mock）。來源備份 204 檔案已解壓驗證，Git bundle 完整。
- Rules 的 17 案例已寫好但尚未執行成功：改用本機 Android Studio Java 21 排除 Java 版本問題後，Emulator 仍因 localhost socket EPERM 無法啟動。CI 已加入 Java 21 與強制驗證順序；不把未執行案例計入通過數。
- 最新 analyze 無錯誤或 warning，僅四項既有 Web info；Web JavaScript Release 編譯成功（Wasm dry run 提示仍在）。
- 線上備份、獨立 DB 還原、正式 Hosting 回復、原生真機／較高版號重發演練仍待完成，不宣稱已具備已驗收的線上退版能力。

## 已完成

| 項目 | 行為 |
| --- | --- |
| 免註冊入口 | 登入頁可選「免註冊，開始記牌」；免費流程不建立 Firebase 匿名帳號，沒有網路或沒有 Firebase 初始化時仍可使用本機模式 |
| 本機保存 | 訪客有獨立 namespace；進行中牌局、結算後的歷史、規則、音效與主題可保存，重啟可接續 |
| 場次獨立 | 免費新局不自動帶入上一場玩家檔案，不建立常用玩家與跨場身分連結；仍可回看、結算與分享單場資料 |
| 資料隔離 | 訪客資料不會被舊版 orphan migration 接走；切帳號時取消舊監聽、清空記憶體狀態並核對後續同步的帳號 |
| Pro 入口 | 顯示預定推廣 149／正式 199 買斷方案；尚未開賣，按鈕停用，不模擬扣款或假裝已解鎖 |
| Pro 權益 | 只讀取可信任伺服器寫入的 `users/{uid}/entitlements/pro`；UI 與玩家管理操作有權益分界；權益只屬於對應 UID，不沿用上一個帳號 |
| 權益規則 | Rules 禁止客戶端修改 entitlement；玩家檔案的擁有者寫入與常用玩家寫入要求 Pro。規則已修改但尚未部署／以 Emulator 驗證 |
| 原生音效 | 用 audioplayers 補上 iOS／Android 播放；iOS 採 ambient，尊重靜音；同時最多一個效果，背景與離開牌局停止音效／語音 |
| 原生權限 | 補 iOS 麥克風、語音、相片與相機說明；Android 補網路、錄音、語音服務查詢與適用版本藍牙權限 |
| iPad 分享 | 截圖與所有匯出入口提供分享定位；JSON／CSV 以實際檔案分享，附檔名；仍待 iPad 真機驗收 |
| 原生設定 | 顯示名稱改牌咖；Firebase 鎖定套件要求 iOS 15，最低設定統一為 15；Android 最低設定 API 24；AGP 升至符合 share_plus 要求的 8.12.1 |
| iOS 識別碼 | Debug 統一為目前 Firebase 與 Release 使用的識別碼；新開發者帳號若改 App ID，需同步重新登錄 Firebase，尚未替新帳號註冊任何 ID |
| Android 簽章 | Release 不再預設使用 debug key；可讀未追蹤的 `android/key.properties`。沒有 release key 時產出未簽章設定，不宣稱可直接送商店 |
| 文案 | 修正「密碼本機 SHA-256」「匿名登入」「所有語音都在裝置內」等與實際不同的說法；更新照片、訪客本機儲存與管理權限說明 |

【第一批歷史狀態，已被上方後續方案取代】既有登入帳號的雲端牌局與玩家資料未刪除。這版未持有已驗證 Pro 權益的帳號會被視為免費帳號，玩家管理與長期統計入口會顯示 Pro 頁；因此不能直接把本批變更部署到所有既有使用者，必須先完成權益移轉／測試帳號配置與購買流程。

## 驗證結果與限制

| 檢查 | 結果 |
| --- | --- |
| Flutter analyze | `--no-fatal-infos` 通過；無錯誤、無 warning，保留四項既有 Web 舊 API／使用方式的 info |
| 測試 | 11 個 suite 共 67 個案例通過，包含原有計分、統計、結算、尺寸、頭像與新增訪客案例 |
| 測試方式 | 正常 `flutter test` 因環境禁止本機 server socket 而無法啟動；改將同一批 suite 交由 test_api 的 Declarer／LiveTest，在 Flutter tester VM 內逐一執行，不啟用 VM service；不是用四個新情境代替既有測試 |
| 新增驗證 | 無 Firebase 的啟動→免註冊→開局 UI；F1 實際分數與重啟接續；歷史／規則／音效設定保留；跨帳號隔離；免費權益不可越界；撤銷的 Pro 不視為有效 |
| Web Release | 最終程式已成功編譯為 JavaScript Release；Wasm dry run 仍提示 image 套件相容性，不宣稱本批已支援 Wasm |
| iOS plist | `plutil -lint` 通過 |
| iOS 原生打包 | 已指定現有完整 Xcode，進到 pod install；CocoaPods CDN 無法解析／下載依賴而中止，未產生可用 IPA |
| Android 原生打包 | 下載 Gradle 時無法解析 services.gradle.org；本機也尚無 NDK，原生工具鏈仍需補齊，未產生可用 APK／AAB |
| 真機與商店 | 尚未執行。不能將 VM 畫面測試當作 iPhone／iPad／Android 實機結果 |

軟體回歸測試的通過沒有直接填入逐裝置 CSV；其中各真機項目仍是未執行，付費交易項目仍為 Blocked。

## 新帳號準備好後的接續工作

1. 確認 Apple Team、最終 bundle ID／Android applicationId、Firebase app 對應與開發者帳號類型。
2. 新增一次性 non-consumable Pro 商品。推廣價 149、正式 199；推廣起訖仍待決定。商店畫面的實際價格必須取自商店，不能以目前預告文字作為扣款金額。
3. 串接 StoreKit／Google Play 購買、伺服器交易驗證、交易完成／acknowledgement、恢復購買、退款／撤銷與帳號綁定。只有驗證成功的後端可寫入 entitlement；目前「重新確認帳號權益」只重新讀伺服器，不等於商店恢復購買。
4. 實作帳號／雲端資料刪除、訪客紀錄明確匯入帳號，以及同名玩家的人工連結；目前訪客資料會留在免費模式，不自動轉到剛登入的帳號。
5. 完成連結碼與跨帳號資料規則的獨立安全驗收；既有連結讀取範圍與單次兌換仍需加固，不能因本批加上 Pro 規則就視為全面完成權限安全。
6. 在可下載依賴的環境完成 Gradle／NDK／CocoaPods，設定 release keystore 與 iOS 發佈簽章；重新打包，再跑四類真機與商店測試軌。
7. 依原生測試計畫驗證衝突、離線重連、PDF 中文、圖片程序回收與長時間牌局；這些尚不能宣告通過。
8. 固定牌咖群排行榜、牌友對戰紀錄與每月戰報仍是提案，不在本批冒充已完成賣點。

## 權益資料契約（尚無付款驗證後端）

路徑：`users/{uid}/entitlements/pro`。客戶端僅接受 `active == true` 且 `revoked != true`，只能讀取自己的文件，不能寫入。

後端須在核對平台、App ID、商品 ID、交易有效性與 UID 綁定後，冪等寫入這份權益，並在退款／撤銷時更新。不可把前端傳來的 active 值或任意交易字串直接當驗證結果。測試環境可由管理者透過可信任後台配置 QA 權益，不能在正式客戶端加「測試解鎖」開關。

Android 發佈憑證沿用 Flutter 的 `key.properties` 欄位：`storeFile`、`storePassword`、`keyAlias`、`keyPassword`。檔案與憑證均在既有 ignore 規則內。僅限本機測試時可明確指定 Gradle property `paikaAllowDebugSigning=true`；不得以此包上傳正式商店。

相關文件：[討論 Memo](LAUNCH_MEMO_2026-12-07.md)、[原生測試計畫](NATIVE_TEST_PLAN_2026-12-07.md)、[逐裝置執行紀錄](NATIVE_TEST_RUNS_2026-12-07.csv)。
