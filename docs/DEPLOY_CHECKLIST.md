# 牌咖部署檢查清單

更新：2026-12-07。專案／Hosting site：`paika-13250`。

完整命令、限制與應變見 [授權改版發布與回復手冊](ROLLBACK_RUNBOOK_2026-12-07.md)。本檔取代舊版直接更新 live 與錯誤的 live→live 回滾範例。

## 發布前

- [ ] 原始碼 checkpoint 含未提交變更，校驗並能解壓，另存受控位置。
- [ ] Flutter 回歸、Python 發布保護測試、Rules Emulator 全數通過。
- [ ] 使用隔離 Firebase 測試專案驗證新舊版交錯、授權／相容模式、離線重連。
- [ ] 保存實際線上 Rules、原 live Hosting version ID、發布版本來源與 CI／預覽驗收結果。
- [ ] Firestore READY 備份 snapshot 在 24 小時內，至少再保留 7 天。
- [ ] 同一份備份已還原到獨立 rollback-drill DB，資料核對有真實收據。
- [ ] 管理員權限、緊急相容模式與正式發布／回復所需 IAM 已驗證。
- [ ] 全域保持 legacy；既有帳號權益與混合版本驗收完成才另行開啟 enforced。
- [ ] 原生另完成簽章、真機與高版號重發舊邏輯演練。

## 發布

main 自動部署及 `./scripts/deploy.sh` 只更新預覽站。**預覽仍連目前的 Firebase 配置，不隔離正式資料。**

正式新版走 `scripts/hosting_release.py promote` 或手動 Hosting release workflow：先保留 live、核對備份與 Rules，再從審查過的不可變 version 切到 live。預設 dry-run；工具不部署 Firestore Rules、不回灌 DB。Rules 更新需先完成測試與保存實際線上規則，以獨立步驟發布相容版本。

## 發布後／異常時

- [ ] 核對 receipt 的前後 Hosting version、rollback channel 與 Rules hash。
- [ ] 登入／免註冊、開局、記分、續記、結算、歷史／玩家完整。
- [ ] 管理員切換 legacy 可恢復功能；不同裝置重連後設定一致。
- [ ] 出現分數、資料、登入或權限異常即停止擴大發布：先 legacy，再用 `hosting_release.py rollback` 回復保留的版本；保留新版期間資料。
- [ ] Web 重新整理及原生重開／重連均核對；不可只看剛打開的預覽站。
- [ ] 保存收據與來源；30 天內處理保留期限。原生使用較高版號重新發布舊邏輯，不要求解除安裝。

目前以上雲端與真機核對尚未完成；本機測試通過不代表已勾選。
