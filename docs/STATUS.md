# Hear Me 狀態

macOS 選單列語音輸入：按住快捷鍵說話，放開就把整理好的文字貼進目前的 App。功能與用法見 [`README.md`](../README.md)。

最新版：v0.6.2（2026-12-31），下載在 [Releases](https://github.com/river0825/hear-me/releases/latest)。各版改了什麼看該版的 release notes。

## 已知限制

- 只有 macOS 26 以上、Apple Silicon。沒有 Windows 或 iOS 版的計畫。
- 整理與翻譯要打開 Apple Intelligence，而且 Siri 的語言要和 Mac 一樣；不能用時退回規則清理。
- 辨識語言一次兩種（主語言＋第二語言），不是自動偵測一百種。
- 辨識的時間可能寫成「3:00」「1st」，整理通常會改回，但不保證。
- 改口「不對」處理得好；「不是」這種語意含糊的會保留原句。
- 翻譯可能把專有名詞直譯。
- 前面的 App 沒有收下文字時會顯示「沒貼上，請按 ⌘V」，文字在剪貼簿。
- fn 鍵的系統預設動作要使用者自己改。
- 「我的詞」只學人名、產品名這類詞的寫法，不學你的語氣或句子風格。
- 「我的詞」靠讀音比對：同音與 ㄣㄥ、ㄗㄓ、ㄌㄋ 不分都認得；兩個字的詞要前後文也對得上才換。英文名常被聽成差很多的字，多半換不回來。
- 「改回」照每一處原本聽到的字還原，本來就說對的不動。整理後同一個詞的數量和說的對不上時，分不出是哪一個，就不動文件，只記住以後不換。
- 貼上後回頭讀，只認得「改完字數不變」或「只在後面接著寫」的情況；字數變了就不讀，這種用「改這句」教。終端機與密碼欄位不讀。
- 沒做：學習語氣或寫作風格、會連外的查資料功能。

## CI/CD（GitHub Actions）

| 工作流程 | 觸發 | 做什麼 |
|---|---|---|
| `.github/workflows/ci.yml` | push `main`、pull request | 公開內容檢查（`scripts/check-public.sh`）；在 `macos-26`、Xcode 26.6 跑 `swift build`、`swift test` |
| `.github/workflows/release.yml` | push `v*` tag；手動執行只出 workflow 附件、不建 release | 打包、簽章、壓成 `HearMe.zip` 與 sha256、建 GitHub Release；release 已存在時不動它的檔案 |

- 正式版用 `scripts/release-local.sh <版本>` 在開發機出（Developer ID 簽章＋公證）。不要只推 tag，那會變成自簽版。
- 測試版用帶 `-` 的版本號（例 `0.7.0-beta.1`），同一支腳本，可以從已推上的分支出。它是 prerelease：App 的更新與「最新版」連結都不會給它，腳本發完會再查一次，不對就收回成草稿。裝了測試版的人會收到之後的正式版。
- 每個版本第一次啟動時，會先把字典與更正備份到 `~/Library/Application Support/HearMe/backups/before-<版本>/`。
- 發版前先寫 `docs/releases/v<版本>.md`：只寫使用者會看到什麼改變。沒寫、或帶了工作編號與內部字眼，`scripts/release-notes.sh` 會擋下發版（測試：`scripts/test-release-notes.sh`）。
- CI 的簽章身分來自 repo secret `HEARME_SIGN_P12_BASE64` 與 `HEARME_SIGN_P12_PASSWORD`；沒有時退回 ad-hoc 並印警告。
- 版本號由 `HEARME_VERSION` 與 `HEARME_BUILD` 寫進 Info.plist；沒帶就用 `Resources/Info.plist` 的值。
- runner 的 bash 是 3.2：變數後面接中文或全形標點時一律用 `${VAR}`。
- App 需要 macOS 26 SDK 才能編譯、macOS 26 以上才載得起測試包，所以用 `macos-26`。`XCODE_APP` 找不到時，改成該映像目前附的 Xcode 版本。
