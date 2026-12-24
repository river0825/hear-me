# Q1091 一般語氣輸出英文時夾中文：交付報告

2026-12-24，t3f2，分支 `q1091-impl`（從 origin/main dbc3713 開）。**未改畫面**（只改整理模型的提示詞與輸出檢查，沒有任何視窗、HUD 或設定頁改動），所以沒有走設計審查。

## 原因

中文語音 → 英文輸出時，提示詞是中文、範例裡只有第一則是英文答案，第二則（首頁／付款那句）和條列、問句範例的「整理後」都是**中文**。Q1070 回報的那句剛好就是範例本身，模型把範例的中文答案抄了一半進去（「We should maybe先把 the homepage fixed」），c8 還把範例的「Because the user sees the homepage first.」捏造進一句沒說原因的話（9/12）。

## 修法（`Sources/HearMe/Core/Polisher.swift`）

1. **提示詞**：輸出英文時，所有範例的答案都改成英文（翻譯例、條列例、問句例），換一句不同的「先把…再…」與一句「要不要…」問句當例子；加一條「每個意思都要翻出來：問句翻成問句、我覺得／可能／好像要翻出來」；結尾明說不要留任何中文。
2. **輸出檢查＋補翻**（`finishEnglish`）：結果還有漢字時才跑，平常不多花時間。
   - 先用英文指令把整段逐字稿重翻一次（附上草稿當參考），`acceptsRetranslation` 檢查：沒有漢字、行數相同（條列不被攤平）、逐字稿裡的名稱與數字（`PromptText.missing`）沒有掉、字數不少於草稿 8 成、草稿的英文字保留一半以上。最多 2 次。
   - 不過就逐個中文片語單獨翻、放回原位，`acceptsEnglishRepair` 檢查：英文字保留 6 成、中文變成了字（直接刪掉「先把」會被擋）、名稱數字不掉、行數不變。
   - 都不過就**保留原本的草稿**（夾中文也比漏字好），寫 log。
   - 原本的「請模型就地修掉中文」做法試過：模型把草稿原樣抄回 12/12，已放棄（見下表 repair-only.txt）。
3. CLI `--finish-english <草稿> --raw <逐字稿>` 單跑第二關；環境變數 `HEARME_NO_ENGLISH_REPAIR=1` 只為量測關掉第二關。

全程仍是裝置端 FoundationModels，沒有新依賴、不連外。

## 評測數字（同一台 Mac Studio，裝置端模型，每句 12 次）

評測集 `docs/evidence/Q1091/eval.sh`：8 句中文口語（含 Q1070 那句、技術詞、問句、條列、人名），`--lang english --tone general`。

| 版本 | 夾中文次數 | 原始輸出 |
|---|---|---|
| 改前（0.4.0 程式，dbc3713） | **9/96**（c1 那句 9/12，其他 0） | `raw/before.txt` |
| 只改提示詞，第一版 | 0/96，但 3 句問句變直述、c3 漏了「我覺得」 | `raw/after-prompt-only.txt` |
| 只改提示詞，加問句例與「不能漏」規則 | 0/96，問句、語氣都保留 | `raw/after-prompt-only-v2.txt` |
| **最後（提示詞＋第二關）** | **0/96** | `raw/after.txt` |

c1 改前 12 次：8 次「We should maybe先把 the homepage fixed, then work on the payment…」、1 次 handle 版、3 次正確。改後 12/12「Should we get the homepage fixed first, then handle the payment? The user sees the homepage first.」（問句保留、沒有中文）。c8 改前 9/12 多出捏造的「Because the user sees the homepage first.」，改後 12/12 沒有。

第二關單獨量（提示詞修好後實際很少觸發，所以拿 Q1070 真實的夾中文輸出與 3 句仿造的當草稿，`eval-repair.sh`，4 份草稿 × 12 次）：

| 版本 | 仍有中文 | 備註 | 原始輸出 |
|---|---|---|---|
| 就地修正 | 24/48 | 模型原樣抄回；草稿保留，沒漏字 | `raw/repair-only.txt` |
| 重翻＋片語補翻，第一版 | 0/48 | 但把「欸、我想說、那個」翻成 Hey／I want to say／That | `raw/repair-only-v2.txt` |
| 加範例＋草稿當參考 | 0/48 | d2 被範例帶成問句、「關掉」翻成 turn off | `raw/repair-only-v3.txt` |
| **最後（再加一則直述例）** | **0/48** | 4 份都正確、沒漏字 | `raw/repair-only-v4.txt` |

## 不退步

| 檢查 | 指令 | exit | 原始輸出 |
|---|---|---|---|
| 編譯（以下三項都在 798dad3 上跑，程式跟發版的 8590a1f 相同） | `swift build -j 8` | 0 | `raw/swift-build.log` |
| 單元測試 | `swift test -j 8`：115 個全過（原本 104＋新增 11 個 `EnglishRepairTests`） | 0 | `raw/swift-test.log` |
| 五個案例＋兩個選取改寫 | `docs/evidence/Q1091/five-cases.sh`（在最後的 commit 798dad3 上重跑；第一次跑的在 `raw/r1/`；音檔由 `scripts/make-test-audio.sh` 用 say Meijia zh_TW／Samantha en_US 產） | 0 | `raw/five-cases.log` |

五個案例：改口（四點）、條列、英文不翻譯、翻譯都對；字典案例的「繪出」沒改成「匯出」，跟 0.4.0 的輸出（Q1070 `r5-five-cases.txt`）逐字相同，是同語言路徑的既有狀況，這次沒動那條路徑。日文與英→中翻譯路徑沒改，重跑結果寫進 `docs/evidence/run-translate.txt`。

新的單元測試（`Tests/HearMeTests/HearMeTests.swift` `EnglishRepairTests`）：英文提示詞的範例答案不能有漢字（舊提示詞會紅）；刪掉中文、留著中文、改寫掉英文、加標籤、掉名稱、攤平條列都被擋；正確的補翻被接受。未在舊程式碼上實際跑過紅燈，改前的重現以評測集 `raw/before.txt` 為準。

## 發版

- 8590a1f 直接 fast-forward 推上 main（推之前 fetch，origin/main 仍是 dbc3713，沒有別人的新 commit）。
- `scripts/release-local.sh 0.4.1`：Developer ID 簽章、公證、staple、建 GitHub Release，exit 0（`raw/release-local.log`）。https://github.com/river0825/hear-me/releases/tag/v0.4.1，`HearMe.zip` 2,087,334 bytes，sha256 `45b0a1fd…e2adae41`。
- 讀回（`raw/release-readback.log`）：`releases/latest` 是 v0.4.1、指向 8590a1f；下載的 zip sha256 跟附檔一致；`spctl` accepted、`source=Notarized Developer ID`；Info.plist 0.4.1。已裝的使用者從選單「有新版本…」更新。

## 限制

- 評測 8 句裡 1 句是 Q1070 那句，另 7 句是我寫的，不是真實使用者語料；真人錄音沒驗（這台沒麥克風）。
- 第二關會多一到兩次模型呼叫（約 1–3 秒），只在結果還有漢字時發生。翻譯那句平常 1.1–2.2 秒，開或關第二關（`HEARME_NO_ENGLISH_REPAIR=1`）都一樣，各量 3 次；`raw/five-cases.log` 裡 9–13 秒的幾筆，在沒改的同語言路徑上也出現，是當時機器上的其他工作（模擬器、Python、MeetingNotes）占住 CPU。
- 第二關兩條路都不過時，輸出仍會夾中文（刻意：不漏字優先）。

## 安全

不適用（沒有網路、帳號、資料儲存的改動）。
