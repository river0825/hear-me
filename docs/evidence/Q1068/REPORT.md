# Q1068 Hear Me 0.3.0 交付報告

（2026-12-23，t361；接手 t35x。給 Lin 的短版：`hearme-0.3.0-for-lin.md`）

**結果**：錯字會自動修正、改上一句改一次就記住、沒貼上會明說。0.3.0 已發佈（公證版），從 0.2.0 自動更新實測成功。
**當機沒有重現**，只修了可能的原因，不能算已解決。

證據都在 `/Users/riverlin/Documents/side-projects/hearme-wt-q1068/docs/evidence/Q1068/`（下稱 `E/`）。測試在程式 commit `2d6c9d7` 上跑，例外另外註明。

## 完成判準

| 判準 | 結果 | 證據 |
|---|---|---|
| 錯字根因、修正表、測試、音檔前後對照 | ✅ | `E/raw/audio-before-after.2.log`、`E/raw/swift-test.log` |
| 回饋入口設計審查兩輪、一句話學會一個更正 | ✅ 審了三輪；自動測試教一次後，新句子會改對。真人未測 | `E/ux-review-1.md`、`E/ux-review-2.md`、`E/ux-review-3.md`、`E/raw/ui-test.log` |
| 當機與輸入窗消失：修好，或附重現不到的記錄與等 Lin 的步驟 | ✅ 走後者：沒重現，修了可能原因，步驟見〈在等 Lin〉 | `E/raw/tsan-before.txt`、`E/raw/tsan-after.log`、`E/raw/stress-hud.log` |
| Herdr 貼上可用，或誠實提示 | ✅ 隔離的 Herdr 實測兩種都對。Lin 的 Herdr 未測 | `E/raw/herdr-paste.log` |
| 發新版並讀回 | ✅ https://github.com/river0825/hear-me/releases/tag/v0.3.0；0.2.0 的複本自動更新到 0.3.0，簽章與公證通過 | `E/raw/release.log`、`E/raw/release-readback.log`、`E/raw/update-from-0.2.0.log` |

## 1. 錯字

**根因是辨識器。** Apple 的台灣中文辨識（zh_TW）等於簡體結果逐字轉繁體；一個簡體字對到兩個繁體字時會固定選錯（界面→界麵、游标→遊標、表达→錶達）。整理模型只救得回一部分。

- 修正表在 `Sources/HearMe/Core/TaiwanText.swift`，在辨識後與整理後各套一次。「牛肉麵」「早上麵包店」「官網絡繹不絕」這類不該改的都有測試。
- 38 段合成語音的前後對照：卡片列的界麵、上麵、遊標、錶達、網絡都修對。剩下的錯是聽錯（例：油標、登入業），不是簡轉繁。
- 同音聽錯不寫死規則：「以貼上→已貼上」兩種都可能對，改用「改上一句」教。dashboard 被拆錯記在 Q1070。

## 2. 改上一句

舊入口在選單深處，還要自己打「錯的→對的」。現在貼上後按「改這句」或 ⌃⌥⌘E，把句子改對，按 Enter。

- 記的是整個詞，套用時不會切斷別的詞。
- 只差一個常用同音字（他／她、在／再等 11 組）時不記，避免改錯以後正確的句子。
- 設計：`E/design.md`，審查後的改動在第 11 節。畫面：`E/ui/`（`light/`、`dark/` 是各狀態）。
- 審查：第 1、2 輪同一位，第 3 輪換人。第 3 輪抓到兩條該先改（同音字會學壞、複製後再打開會丟掉第一次的修改），都已修好並複驗。最後結論是**有條件通過、該先改 0 條**：可以合併、可以出版給 Lin 試用；注音輸入法、焦點回到原 App、從說話到改字的完整流程，要真人驗過才改成通過。
- 這是 Mac App，沒有 iPhone 畫面，所以沒有做 iPhone 模擬器真觸控。審查用真的視窗、滑鼠與按鍵事件，步數記在審查報告。
- 延後（Q1074）：只按［記住］後再打開時開放［複製整句］；點提示上的句子要不要直接打開面板。

## 3. 當機與輸入窗消失

- 改前用 ThreadSanitizer 跑，抓到辨識器的資料競爭（4 個警告）。改後同樣的測試跑 20 輪，0 個警告。
- 一般編譯跑 6 個程序各 30 輪沒有當機（t35x 做的，沒有留原始輸出）。所以資料競爭只是**可能**原因。
- 輸入窗：改前從「完成」直接再聽寫時會先回到待命，提示窗因此閃掉，已改。連續切換 200 次正常。
- 下次異常結束，選單會提示匯出診斷資料；內容只有事件名稱、數字與當機的函式名。

## 4. Herdr

- 以前送出 ⌘V 就說「已貼上」，沒有確認。現在要有程式讀走剪貼簿才算；1.5 秒內沒有就說「沒貼上」，文字留在剪貼簿。
- 隔離的 Herdr：終端機開著時，109 毫秒貼上，文字讀得回來；終端機已結束、或程式不讀剪貼簿時，回報沒貼上。這份輸出是在較早的工作樹（`53aeff4` 加未提交修改）跑的；之後 `TextInjector` 只多了一個面板用的函式，貼上的程式沒有變。
- 已知限制：剪貼簿管理工具讀了文字，也會被當成已貼上（寫在 `docs/STATUS.md`）。

## 測試

| 指令 | 結果 | 原始輸出 |
|---|---|---|
| `swift test`（含編譯與型別檢查） | 55 項全過，exit 0 | `/Users/riverlin/Documents/side-projects/hearme-wt-q1068/docs/evidence/Q1068/raw/swift-test.log` |
| `HearMe --ui-test` | 全過，1 項略過（螢幕鎖定），exit 0 | `/Users/riverlin/Documents/side-projects/hearme-wt-q1068/docs/evidence/Q1068/raw/ui-test.log` |
| 同上，ThreadSanitizer 版 | 全過、0 警告，exit 0 | `/Users/riverlin/Documents/side-projects/hearme-wt-q1068/docs/evidence/Q1068/raw/ui-test-tsan.log` |
| `HearMe --stress-live … --rounds 20`，ThreadSanitizer 版 | 20 輪、0 警告，exit 0 | `/Users/riverlin/Documents/side-projects/hearme-wt-q1068/docs/evidence/Q1068/raw/tsan-after.log` |
| `HearMe --stress-hud 200` | 200 輪，exit 0 | `/Users/riverlin/Documents/side-projects/hearme-wt-q1068/docs/evidence/Q1068/raw/stress-hud.log` |
| 音檔前後對照 | exit 0 | `/Users/riverlin/Documents/side-projects/hearme-wt-q1068/docs/evidence/Q1068/raw/audio-before-after.2.log` |
| 改口、條列、字典、英文、翻譯五個案例 | exit 0；字典案例的「匯出」仍被聽成「繪出」 | `/Users/riverlin/Documents/side-projects/hearme-wt-q1068/docs/evidence/Q1068/raw/cases.2.log` |
| 隔離 Herdr 貼上（較早的工作樹） | exit 0 | `/Users/riverlin/Documents/side-projects/hearme-wt-q1068/docs/evidence/Q1068/raw/herdr-paste.log` |

- 測試不穩：審查者跑畫面測試時有 1 次出現 2 項剪貼簿相關的失敗，之後沒有再出現。原因不明，可能是同一台機器上別的程序在用剪貼簿。
- 前幾輪的舊輸出在 `E/raw/r1/`。

**未測**（這台沒有麥克風、螢幕鎖著）：真人說話、真的注音輸入法、全域快捷鍵、貼到一般 App 與 Lin 的 Herdr、關面板後鍵盤回到原 App、VoiceOver 唸出、減少動態與透明度、多螢幕、全螢幕、真螢幕上的對比。

## 安全

這次沒有新的網路連線、權限或 runtime 依賴；更新器的檢查沒有改。

| 編號 | OWASP | 嚴重度 | 內容與重現 | 處理 |
|---|---|---|---|---|
| S-1 | A09:2021 | 低 | 診斷匯出可能帶出口述內容。重現：聽寫後匯出，搜尋說過的字 | 事件只收固定名稱與數字；`DiagnosticsTests` 與畫面測試確認匯出檔沒有口述文字。`2d6c9d7` |
| S-2 | A04:2021 | 低 | 沒貼上時，口述文字會留在系統剪貼簿，其他程式讀得到。重現：在沒有輸入框的地方聽寫 | 接受：不留就會遺失剛說的話。提示會明說，並標記為暫存，請剪貼簿工具不要記錄 |

## Discord 交付

key `hearme`、任務 Q1068、message 1585166681469223004、thread 1567016851353899149、artifact https://claude.ai/artifact/F3t5GcpwXtRUAgQdBYeXK7、無其他附件。讀回相符（match: true）：`/Users/riverlin/Documents/side-projects/hearme-wt-q1068/docs/evidence/Q1068/raw/discord-readback.json`。

## 在等 Lin

1. 目前版本。0.1.7 或更舊要手動裝一次，之後才能自動更新。
2. 在有麥克風的 Mac 說一句話，確認錯字、快捷鍵與貼上。
3. 在自己的 Herdr 說一句，看文字有沒有出現、提示對不對。
4. 用注音改一個錯字，確認選字的 Enter 不會直接送出。
5. 掛掉時從選單匯出診斷資料。Lin 的 Mac 不在 `hc machine ls`，讀不到那台的當機報告。

## 復原

在 GitHub 把 v0.3.0 標成非最新或刪除 Release，還沒更新的人就不會收到。已更新的人要手動裝回 v0.2.0。程式用 `git revert 2d6c9d7`，再出較高的版號。
