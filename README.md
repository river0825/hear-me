# Hear Me

**On-device voice typing for macOS.** Hold a key, speak, let go — the cleaned-up text is pasted into whatever app you are using. Speech recognition runs on Apple's on-device `SpeechAnalyzer`; the clean-up (filler words, self-corrections, punctuation, lists, tone per app, translation) runs on Apple's on-device Foundation Model. Nothing is sent anywhere. Inspired by [Typeless](https://www.typeless.com/).

Built for people who mostly speak Mandarin (Taiwan) with English technical terms mixed in, but works for English and Japanese too.

![Hear Me icon](docs/images/app-icon-1024.png)

*App icon generated with Codex image generation, masked to the macOS icon shape; see `assets/ai/manifest.json`.*

---

## 這是什麼

macOS 選單列的語音輸入工具。按住 fn（或右 ⌥、右 ⌘）說話、放開，整理好的文字就貼進你正在用的 app，剪貼簿會還原。全程在這台電腦上完成：

- **辨識**：Apple `SpeechAnalyzer`／`SpeechTranscriber`（macOS 26 起內建，繁體中文、英文、日文…）。
- **整理**：Apple `FoundationModels` 裝置端模型（需要打開 Apple Intelligence）。沒開的話退回規則清理，仍然可用。
- **不連網、沒有雲端 API、沒有帳號、沒有訂閱。** 記錄檔只存在本機。

### 功能

| | |
|---|---|
| 按住說、放開貼 | 快速點一下＝一直聽到下一次點 |
| 去填充詞、去重複、改口只留最後 | 「三點，不對，四點」→「四點」 |
| 補標點、明確列舉才條列 | 「有三件事，第一…」→ 編號清單 |
| 每個 app 不同語氣 | 郵件正式、通訊軟體口語、終端機與寫程式的 app 用「AI 提示」；可自訂 |
| AI 提示（交代 AI 工作時用） | 在終端機、VS Code、Cursor、Claude 說話，會分成目標、背景、限制、驗收；只有你說過的段落才出現，字都是你說的。終端機貼成一行、從不替你送出。可選輸出英文 |
| 技術詞保護 | 檔名、函式名、指令照原樣；「orderService 點 ts」→ orderService.ts |
| 記住你的詞 | 人名、產品名聽成同音字時，看前後文換成你的寫法；沒把握就不換。換了什麼會列在提示上，按「改回」就還原 |
| 改這句 | 貼上後按「改這句」（或 ⌃⌥⌘E），直接在句子裡把錯字改對、按 Enter，之後自動換掉 |
| 晶晶體 | 中文夾英文技術詞：內建開發用語表模糊修拼字（realeasenotes → release notes、icone → icon），中英之間自動加空格 |
| 兩種語言自動偵測 | 主語言＋第二語言兩個模型同時聽，整句英文不會被中文模型拼成亂碼 |
| 翻譯 | 輸出語言可選英文、日文、台灣正體中文 |
| 貼上之後再翻譯或換語氣 | 按提示上的「翻譯／換語氣」（或 ⌃⌥⌘R），剛貼上的那段直接換成新版本，可以還原 |
| 對選取文字下語音指令 | 按住 ⇧＋快捷鍵說「翻成英文」「縮短成一句」「換正式一點」 |
| 對選取文字提問 | 同一組鍵說「這個錯誤是什麼意思」「幫我找原因」：開小視窗回答，不動原文 |

## 需求

- macOS 26 以上、Apple Silicon。
- 整理功能需要「系統設定 → Apple Intelligence 與 Siri」打開（會下載幾 GB 的模型），而且 Siri 的語言要和 Mac 的語言一樣，不一樣時模型不能用。
- 權限：輔助使用（快捷鍵與貼上）、麥克風。

## 安裝

1. 到[最新正式版](https://github.com/river0825/hear-me/releases/latest)下載 `HearMe.zip`，解壓後把 `HearMe.app` 放進「應用程式」。
2. 第一次打開：這個 app 沒有 Dock 圖示也沒有主視窗，只會在選單列出現一個麥克風圖示。系統會要「輔助使用」權限（之後第一次聽寫時要麥克風）。
3. 用 fn 鍵的話，到「系統設定 → 鍵盤 → 按下 🌐 鍵時」改成「不做任何動作」，否則系統自己的聽寫會跟著跳出來；或在設定裡改成右 ⌥。
4. 若系統說「無法打開，因為無法驗證開發者」（未驗證的開發者）：
   - **先確認版本**：v0.2.0 起的版本都用 Apple Developer ID 簽並經 Apple 公證，正常不會出現這個警告。出現的話，多半是裝到了 v0.1.7 以前的自簽版（例如舊的下載檔、或從 Releases 往下捲點到舊版）。在 Finder 對 `HearMe.app` 按右鍵 →「取得資訊」看版本，或在終端機跑 `spctl -a -vv /Applications/HearMe.app`：公證版會顯示 `accepted` 與 `source=Notarized Developer ID`，自簽版顯示 `rejected`、`origin=HearMe Dev`。
   - **處理**：刪掉舊的 `HearMe.app`，到 [最新 Release](https://github.com/river0825/hear-me/releases/latest) 重新下載 `HearMe.zip`（不是「Source code」），解壓後放進「應用程式」再開。從自簽版換過來要重新允許一次輔助使用與麥克風。
   - 一定要用舊版的話：`xattr -cr /Applications/HearMe.app` 後再開。
   - 最新版也出現這個警告，請回報（附上 `spctl -a -vv` 的輸出）。
5. 之後的更新不用再回來下載：app 啟動時與每 6 小時向 GitHub 查一次最新版本號（可在設定關掉），有新版會在選單最上面出現「有新版本 vX.Y.Z，下載並安裝…」，按一下就下載、核對 sha256 與簽章、換掉 app 並重新啟動。也可以選單「檢查更新…」手動查。

## 使用

- **聽寫**：游標放在要輸入的地方，按住 fn 說，放開。畫面下方的小浮窗顯示即時文字與狀態。
- **持續聽**：快速點一下 fn，講長一點，再點一下結束。
- **指令模式**：先選一段文字，按住 ⇧＋fn 說要做什麼，小視窗會先顯示改好的內容，按 Enter 或「換掉原文」才取代選取的文字；用問的（「這個錯誤是什麼意思」）會在小視窗回答，不動原文。終端機裡的文字不能取代，只能複製改好的內容。
- **更正**：貼上後按提示上的「改這句」，或隨時按 ⌃⌥⌘E（設定可改），把錯字改對、按 Enter 就記住。
- **我的詞**：選單列 →「我的詞…」。可以加人名、產品名，修改或刪除記住的詞，也會列出 Hear Me 不確定寫法、想問你的詞。直接在貼上的文字裡改字也算：同一個詞同樣改兩次，以後就照你的寫法。用不到的話，在設定關掉「自動記住我的詞」；只想關掉「貼上後回頭讀」也可以。
- **貼上之後再翻譯或換語氣**：按提示上的「翻譯／換語氣」或 ⌃⌥⌘R，從選單選。到下一次聽寫之前都可以選，也可以還原。游標動過、終端機裡，或 App 不讓 Hear Me 確認那段在哪裡時，不會動原文，新的版本放在剪貼簿。
- **設定**：選單列 → 「設定…」：快捷鍵、辨識語言、第二語言、語氣、輸出語言、我的詞、每個 app 的語氣。
- 出問題時：選單列 → 「檢查權限…」，或「匯出診斷資料…」存成一個純文字檔（只有系統狀態、事件名稱與當機位置，沒有你說的話），附在回報裡。

## 從原始碼建置

純 SwiftPM，不需要 Xcode 專案；需要 Xcode 26 以上。

```sh
swift build
swift test                # 單元測試
./scripts/bundle.sh       # 產出 build/HearMe.app
open build/HearMe.app
```

沒有麥克風的機器可以用音檔走完整 pipeline：

```sh
./scripts/make-test-audio.sh                                   # 用系統 TTS 產測試音檔
.build/debug/HearMe --transcribe build/test-audio/zh-list.wav --polish
.build/debug/HearMe --simulate-live build/test-audio/zh-list.wav --locale zh_TW --locale2 en_US --polish
.build/debug/HearMe --doctor
```

CI 在 GitHub Actions（`macos-26`）跑 build 與測試；打 `v*` tag 會自動出 Release。目前狀態與發版方式在 [`docs/STATUS.md`](docs/STATUS.md)。

## 隱私

語音在本機辨識、本機整理，不上傳。唯一的對外連線是向 github.com 查最新版本號與下載更新檔，不帶任何使用者資料，可在設定關掉。記錄檔 `~/Library/Application Support/HearMe/history.jsonl`、「改這句」記住的 `corrections.json`、自動記住的 `learned.json`，和更新前自動備份的字典與更正（`backups` 資料夾），都只在你的電腦上，隨時可以刪。

「自動記住我的詞」會先告訴你才開始。它只存詞、你改掉的錯字、次數、日期、用在哪些 App，和常一起出現的詞，不存句子和錄音。為了知道你改了哪些字，貼上後 1 分鐘內會回頭讀 Hear Me 剛貼上的那一段，不讀其他文字；密碼欄位和終端機一律不讀。

## 已知限制

- 「AI 提示」不會補你沒說的事，也改不回聽錯的字；裝置端小模型的翻譯與回答可能有錯，送出或動手前先看一下。
- 「我的詞」靠讀音比對。英文名常被聽成差很多的字，這種換不回來；用「改這句」教過的那種聽法才會換。
- VS Code、Cursor、Zed 的內建終端機分不出來，會貼成多行。
- 只有 macOS；Windows、iOS 沒有計畫。
- 辨識語言一次兩種，不是自動偵測一百種。
- 整理模型是 Apple 的裝置端小模型：改口「不對」處理得好，「不是」這種語意含糊的會保留原句；翻譯會把專有名詞直譯。
- 從自簽版（≤ v0.1.7）換到 Developer ID 版要手動裝一次並重新允許輔助使用與麥克風；之後自動更新不會再問。

## 授權

MIT，見 [`LICENSE`](LICENSE)。
