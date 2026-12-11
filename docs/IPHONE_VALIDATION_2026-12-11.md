# iPhone 優先實測紀錄

日期：2026-12-11（Asia/Taipei）。

## 已確認的方向

- 維持 Flutter 共用 Web、iOS、Android；現階段不拆成三套。
- 第一優先是 iPhone 原生 App 可安裝並完成實測；Android 其次。
- iPad 仍在原生測試範圍，但不能用 iPhone 的通過結果代替 iPad 驗證。
- 新的 Apple 開發者帳號尚未準備好；老闆已同意接上 iPhone。先處理本機建置與安裝準備，TestFlight 待帳號與簽章就緒後接續。

## 本次檢查

| 項目 | 實際結果 |
| --- | --- |
| 工具鏈 | 已確認完整 Xcode 27.2；沿用 Flutter 3.38.9／Dart 3.10.8，未升級套件 |
| iOS 設定 | 最低部署目標 15.0；三組態 Bundle ID 與 Firebase iOS 設定一致；權限用途說明已存在。仍須成功編譯／真機驗證 |
| 裝置 | Xcode Run Destination 顯示已選取的實體 iPhone（iOS 26.6.2）；裝置識別碼不寫入公開文件 |
| 簽章 | 專案仍使用既有 Team；尚未確認可用於本產品的簽章資格。未切換到其他公司的憑證、未註冊新 App ID 或改 Bundle ID |
| 本機首次建置 | `flutter build ios --release --no-codesign --no-pub` 在 CocoaPods 寫入使用者快取目錄時被執行環境拒絕 |
| 獨立快取重試 | 改用 `/tmp/paika-iphone-cocoapods`；CocoaPods 下載站的代理連線逾時，已停止等待中的重試。尚未產生可安裝的 iOS App |
| 遠端建置 | 新增獨立 iPhone 驗證工作流程；只驗證未簽章 Release 編譯，結果另行記錄。它不連接正式 Firebase、不部署 Hosting／Rules、不含簽章憑證 |

原始碼檢查點：`.release-backups/20261211T073236Z-before-iphone-first-build`。未修改雲端牌局資料。

## 依序完成的關卡

1. **成功編譯**：鎖定 Dart 依賴，取得 CocoaPods 相依，成功產生 iPhone Release。未簽章建置只證明可編譯，不代表可安裝。
2. **實機安裝**：確認老闆自己的 Apple 帳號／Team、裝置配對與開發者模式，簽章後安裝；首次測試可用本機開發包。需要手機上的信任／重啟等操作，由老闆完成。不得為了測試覆蓋或移除已有牌咖資料。
3. **完整操作**：依下表進行並記錄通過／失敗、版本、證據；Web 或 widget 測試不能代替。
4. **Release 複驗**：若首次使用 Debug 安裝，後續以有效簽章的 Release／TestFlight 再驗證啟動、資料保留與原生能力，才可宣稱候選版通過。
5. **Android**：iPhone 關鍵問題排除後再投入 Android 建置與真機驗證；Web 持續做共用邏輯回歸。

| iPhone 驗收項目 | 通過條件 | 狀態 |
| --- | --- | --- |
| 安裝、冷啟動、中文輸入 | 無白屏／崩潰；鍵盤與安全區不擋操作 | 未執行 |
| 免註冊開局與手動記分 | 依原計畫 F1／F2 人工算例核對分數與結算 | 未執行 |
| 牌型與自訂牌型 | 選擇→保存→重開；局數詳情顯示贏家與牌型；授權帳號統計正確 | 未執行 |
| 前後台、鎖屏與重啟 | 進行中牌局、規則與成績保留；避免重複記分 | 未執行 |
| 離線與恢復連線 | 訪客可離線記分；登入帳號的同步行為與錯誤提示符合實際能力 | 未執行 |
| 登入與 Pro 權益 | 使用明確測試帳號驗證玩家管理／統計、切帳號隔離；不新增真實帳號資料作 fixture | 未執行 |
| 麥克風與語音 | 允許／拒絕／設定後重試；辨識結果經確認才記錄 | 未執行 |
| 音效、照片與分享 | 真機可播放、選圖、匯出中文內容與叫出分享面板；分享至自己的測試儲存位置 | 未執行 |
| 長時間與覆蓋更新 | 依原計畫做 4 小時牌局及同識別碼／簽章更新；不丟失資料 | 未執行 |

詳細案例沿用 [原生測試計畫](NATIVE_TEST_PLAN_2026-12-07.md) 與 [逐裝置執行表](NATIVE_TEST_RUNS_2026-12-07.csv)，只更新真正執行過的結果。

## 本機接續命令

目前代理環境不能下載 CocoaPods 相依。可在 Mac 的一般終端機執行以下未簽章編譯；不會送審、部署 Firebase 或安裝到手機：

```sh
cd /Users/ws011/Documents/20_personal/paika
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  PUB_CACHE=/tmp/paika-pub-cache COCOAPODS_DISABLE_STATS=true \
  /tmp/paika-flutter-sdk/bin/flutter build ios --release --no-codesign --no-pub
```

以上 SDK／快取位於暫存目錄，若已不存在，先重新準備鎖定工具鏈，不直接升級替換。簽章與實機安裝從 `ios/Runner.xcworkspace` 開啟，另確認目標 Team 與 iPhone，不能把未簽章產物當成可安裝 IPA。
