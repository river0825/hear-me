# Hear Me（hearme）

POC：macOS 選單列語音輸入，對標 Typeless（按住快捷鍵說話、放開就把整理好的文字貼進目前的 app）。
狀態：`docs/STATUS.md`。

## 規則
- **這是公開 repo，內部資料一律不進來**：
  - 證據（報告、設計審查、測試輸出、截圖、錄音、評測案例）只放本機 `~/.local/state/hearme-evidence/`，不放 `docs/evidence/`。
  - repo 裡的檔案與 commit 訊息都不寫：內部報告、本機使用者路徑、Discord 或 artifact 的連結與編號、內部人名與工作編號。commit 標題在 GitHub 上看得到，也是公開內容。發版說明不用 commit 標題，另寫 `docs/releases/v<版本>.md`，只寫使用者會看到的改變。
  - 測試、註解與提示詞的例句一律自己編，不用真人說過的話。
  - `scripts/check-public.sh` 會擋 `docs/evidence/`、本機使用者路徑、這類連結與工作編號，CI 每次都跑；push 前先在本機跑一次。它看不懂內容，人名、口述句子與截圖要自己看。
- **全程裝置端，不連外**：辨識用 Apple `SpeechAnalyzer`／`SpeechTranscriber`（macOS 26+），整理用 Apple `FoundationModels` 裝置端模型。不要加任何雲端 API、不要加 runtime 依賴；需要時先問維護者。唯一例外：`Core/Updater.swift` 向 GitHub Releases API 查最新版、下載 `HearMe.zip`，不帶任何使用者資料，設定可關。
- 自動更新的安全線不能放寬：下載檔要過 Release 附的 sha256，且新 bundle 必須滿足**正在跑的 app 的指定需求**（同 identifier＋同憑證）**或** `Updater.developerIdRequirement`（identifier＋Apple 錨點＋team OU 437258HXBJ）。ad-hoc 簽的 build 只能更新到 Developer ID build。v0.1.7 以前的 app 只認「HearMe Dev」，換成 Developer ID 後那些版本要手動裝一次。
- 授權 MIT（`LICENSE`）。
- 純 SwiftPM（`Package.swift`），沒有 Xcode 專案。`swift build`、`swift test`、`scripts/bundle.sh` 產 `build/HearMe.app`。簽章順序：`~/Library/Keychains/apple-signing.keychain-db` 裡的「Developer ID Application」（Apple Developer team 437258HXBJ，hardened runtime＋`Resources/HearMe.entitlements` 的麥克風 entitlement）→ `hearme-dev.keychain-db` 的自簽「HearMe Dev」→ ad-hoc。發版用 `scripts/release-local.sh <版本>`（Developer ID 簽、公證、建 GitHub Release；不要只推 tag 讓 CI 出自簽版）。Developer ID 簽完用 `scripts/notarize.sh` 公證＋staple（金鑰來源見腳本開頭）。`scripts/send.sh` 用 croc 傳 App，代碼從環境變數 `HEARME_CROC_CODE` 給，不寫進 repo。
- 這台開發機沒有麥克風，螢幕常鎖著（終端機有輔助使用權限，但全域按鍵測不到）：聽寫 pipeline 用 `scripts/make-test-audio.sh` 產的音檔走 `HearMe --transcribe` 測；真實收音、快捷鍵、貼上要在有麥克風的機器上由人驗，沒驗過的不能寫成已完成。
- 「改上一句」與貼上用 `CFFIXED_USER_HOME=<暫存資料夾> HearMe --ui-test <dir>` 走真的視窗與按鍵；穩定性用 `--stress-live`、`--stress-hud` 搭 `swift build --sanitize=thread --scratch-path .build-tsan`；`--paste-to <pid>` 把貼上只送給一個程序。
- 台灣用語修正表在 `Core/TaiwanText.swift`：只收不會誤改的詞，每加一條都要補「不該改」的測試。
- 事件記錄 `EventLog` 只收固定名稱與數字（`StaticString`），診斷匯出只含它與當機的函式名；口述內容、剪貼簿、字典、更正都不能放進去。
- 改提示詞（`Core/Polisher.swift`）後重跑五個案例，輸出放證據資料夾；改口、條列、字典、英文不翻譯、翻譯這五件事都要仍然對。
- 翻譯是單獨一步（`Core/Translator.swift`）：不要把輸出語言寫回整理的提示詞，也不要在翻譯提示詞放範例，小模型會照抄。改了要重跑證據資料夾裡翻譯評測的 `eval.sh` 與 `eval-commands.sh`，兩個方向各 12 次。
- 「AI 提示」（`Core/PromptBuilder.swift`、`PromptText.swift`）：模型只提議斷句與分類，字一律從逐字稿切；不要改成讓模型自己寫四段（會捏造與漏句）。改了要重跑證據資料夾裡 `run-prompt.txt` 的案例。裝置端模型同時只能跑一個，測試不要平行。
- 使用者資料只在本機：記錄檔 `~/Library/Application Support/HearMe/history.jsonl`、更正記憶 `corrections.json`，不上傳、不收集。更正記憶的安全規則（中文 1 字、英文 2 字母以內不記）在 `Core/Corrections.swift`，不要放寬。
- 遠端 repo 在 GitHub：https://github.com/river0825/hear-me（公開）。push 到 main 不會觸發部署，屬自主動作。
- CI/CD 在 GitHub Actions（`.github/workflows/`）：push main／PR 在 `macos-26` runner 跑 `swift build`、`swift test`；push `v*` tag 自動用 CI 裡的「HearMe Dev」身分打包、簽章並建 GitHub Release 附 `HearMe.zip`。runner、Xcode 版本、secret 名稱與發版步驟見 `docs/STATUS.md`「CI/CD」。
- 文件用台灣正體中文；程式識別字與註解用英文。
