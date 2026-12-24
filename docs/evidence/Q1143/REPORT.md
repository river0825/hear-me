# Q1143 翻譯功能沒有作用：交付報告

2026-12-24，t3hn，分支 `q1143-impl`（從 origin/main 46fe393 開）。

## 「翻譯」指的是哪個功能

三個地方會翻譯：(A) 設定的「輸出語言」（中文說、英文貼；或反過來）；(B) 「AI 提示輸出英文」；(C) 選取文字後說「翻成英文」。Lin 沒說是哪一個，三個都重現並處理。

## 原因

1. **A，主因**：一次叫裝置端小模型同時整理與翻譯。它常只整理不翻，或照抄提示詞裡的範例。
2. **B**：Apple 的內容防護會擋掉普通句子（「幫我看一下為什麼 CI 一直失敗」，`guardrailViolation`），那句每次都留在中文。
3. **C**：中文文字只說「翻譯」（沒說翻成什麼）時，得到中文或「沒有答案」。
4. **看不出來**：一般聽寫不管有沒有翻成，HUD 都只說「已貼上」。

**是不是 v0.4.1 造成的？** 大部分不是。英→中失敗、B、C 在 v0.4.0 或更早就有。但 v0.4.1（Q1091）換上的英文範例**新增了一種錯**：說「明天下午三點…幫我準備資料」，貼出來是範例的「at four tomorrow afternoon. Please make a note of it.」。同時它修好了 v0.4.0 另一句（zh3）整句留在中文的問題。

## 量測（say 音檔 → 辨識 → 整理 → 翻譯，每句 12 次）

| 句子 | v0.4.0 正確 | v0.4.1 正確 | 新版正確 |
|---|---|---|---|
| zh1 明天下午三點…幫我準備資料 → 英文 | 12 | **0**（抄範例，時間與內容都錯） | 12 |
| zh2 這個功能什麼時候可以上線 → 英文 | 12 | 12 | 12 |
| zh3 我覺得我們應該先把設定頁改好… → 英文 | **0**（貼中文，還抄範例） | 12 | 12 |
| en1 I have a meeting… → 中文 | 12 | 12 | 12 |
| en2 When can we ship this feature → 中文 | **0**（「當可以發布這個功能？」不通順） | **0** | 12 |
| en3 I think we should fix… → 中文 | 7（5 次原樣貼英文） | 4（8 次原樣貼英文） | 12 |

正確與否是我逐句讀輸出判斷的。原始輸出：`raw/v040-*.txt`、`raw/v041-*.txt`、`raw/new-zh-en.txt`、`raw/new-en-zh.txt`；腳本 `eval.sh`、音檔 `make-audio.sh`（Meijia zh_TW、Samantha en_US）。

| 其他 | 新版 | 原始輸出 |
|---|---|---|
| 選取文字說「翻譯／翻成英文／翻成中文／幫我翻譯這段」，兩個方向 | 72/72 | `raw/new-commands-zh.txt`、`-en.txt` |
| AI 提示輸出英文（CI 那句） | 12/12 全英文；v0.4.1 4/4 留中文 | `raw/new-prompt-en.txt`、`raw/v041-prompt-en.txt` |
| Q1091 的 8 句夾中文 | 0/96 | `raw/q1091-set.txt` |
| 五個固定案例、AI 提示案例、日文 | 改口、條列、英文不翻、翻譯都對；字典案例「繪出」跟 0.4.1 一樣是既有的聽錯字 | `raw/five-cases.txt`、`raw/prompt-cases.txt` |

用詞還不完美，例如「出差」有時翻成「正在旅行」、設定頁「改好」翻成「修復」；意思是對的。

## 修法

- `Core/Translator.swift`（新）：先用原本的語言整理，再單獨翻譯。提示詞不放範例；逐行翻，結果要是目標語言、沒有標籤、數字與名稱沒掉，否則重試，最多 3 次；翻不成就保留原話。用 Apple 給「轉換使用者自己的文字」的 `permissiveContentTransformations`，不再誤擋普通句子。原文出現 ship、crash、上線、閃退時才附用詞提示。
- `Polisher.borrowsFromExample`：整理那一步抄了範例就重做。
- AI 提示某句翻不出來時，改用上面的翻譯再試。
- HUD：翻好顯示「已貼上（英文）」；沒翻成顯示「已貼上，沒有翻成英文」與原因、去哪裡改。
- **移除 Q1091 的第二關**（`finishEnglish`、`--finish-english`）與它的 `EnglishRepairTests`：那段程式沒有了，測試的對象也不存在；它要防的「夾中文」改由上面的檢查擋，並用 Q1091 原本的 8 句重量過（0/96，`raw/q1091-set.txt`）。`PolisherPromptTests` 少一個「提示詞要含 English」的斷言，因為整理的提示詞現在刻意不提輸出語言。

代價：翻譯多跑一次模型，五個案例裡一句約 1–2 秒；AI 提示輸出英文長句約 8 秒。

## 照設計不翻譯的情況

語氣是「照打」的 App（例如 Xcode）與「用 AI 整理」關著時不翻譯。現在 HUD 會說明並指出去哪裡改，每個 App、原因、語言各說一次。只說「英文」或「中文」兩個字仍會當成提問。

## 測試

- 修之前的紅燈：`raw/red.log`（0.4.1 程式上跑新測試，exit 1，中→英抄範例）。英→中那個測試當次碰巧通過，失敗是機率性的，以上表的 12 次量測為準。
- 編譯與完整測試（程式同發版的版本）：123 個全過、0 失敗，exit 0；`raw/swift-build.log`、`raw/swift-test.log`。
- 視窗與按鍵 `--ui-test`（隔離家目錄）：全過，1 項略過（視窗拿到鍵盤：螢幕鎖著）；`raw/ui-test.log`。

## 設計審查

有畫面文字與按鈕改動，版面沿用 Q1070 的 HUD。獨立 ux-designer 審兩輪：第一輪該先改 2 條（沒說去哪裡打開），改完第二輪該先改 0 條：`design-review.md`，圖在 `ui/`、`ui-dark/`。這是 macOS 浮動小窗，沒有手機畫面，iPhone 模擬器真觸控不適用。第二輪之後只改了翻譯邏輯，沒再動畫面。

## 請 Lin 在有麥克風的 Mac 試（這台驗不到收音、快捷鍵、貼上）

1. 選單列 Hear Me →「有新版本」更新到 0.4.2。
2. 設定 → 輸出語言選「翻成英文」，在備忘錄按住快捷鍵說「明天下午三點我要跟客戶開會，請你幫我準備資料」。應該貼出英文，HUD 顯示「已貼上（英文）」。
3. 輸出語言改「翻成台灣正體中文」，說一句英文，應該貼出中文。
4. 在 Claude 或終端機，輸出語言選「翻成英文」，說「幫我看一下為什麼 CI 一直失敗」。
5. 選一段中文，按 ⇧＋快捷鍵說「翻譯」。

如果還是沒翻，請告訴我們 HUD 上寫的那句話。

## 安全

不適用新增風險：沒有新網路連線、依賴、密鑰或資料儲存；log 仍經 `Log.redact`。翻譯用的防護設定只影響使用者自己文字的轉換，提問與改寫仍用預設防護。

## 發版

- main `37f7d6d`（推之前 fetch，origin/main 沒有別人的新 commit）；`scripts/release-local.sh 0.4.2` exit 0（`raw/release-local.log`）。https://github.com/river0825/hear-me/releases/tag/v0.4.2 ，`HearMe.zip` 2,105,447 bytes，sha256 `26f120cf…03ad4c`。
- 讀回（`raw/release-readback.log`）：`releases/latest` 是 v0.4.2、指向 37f7d6d；zip sha256 一致；`spctl` accepted、Notarized Developer ID；Info.plist 0.4.2。用**下載回來的正式版**跑 zh1→英、en3→中，都翻對。
- 復原：把 v0.4.1 設回最新版；已更新的人要手動裝回。

## Discord

threads.json key `hearme`，message ID 1585554061594333294，artifact https://claude.ai/artifact/PpDkUW51Kpq7WqCjKQMmFn ，讀回 `raw/discord-readback.json`。

## 清理

清理：刪了 3 項 0.55G；df 剩餘 495.51G → 496.07G；留著 0 項 另外移除自己開的比對用 worktree `hearme-wt-q1143-v040`。交付 worktree `hearme-wt-q1143` 留著給驗收。
