# Q1074 只按「記住」後再打開，能複製改好的整句：交付報告

2026-12-24，t3kq。分支 `q1074-impl`，審查與測試的程式 commit `86f337c`；main 是 `a539c89`（壓成一個 commit，程式相同）。已發佈 **0.6.1**（公證版）。

## 做了什麼

- 只按［記住］或［忘掉］後再打開「改上一句」，［複製整句］可以按，⌘Enter 和 Enter 也可以。沒改過的句子照舊兩顆停用。
- 打開時顯示使用者改完的整句。記不住的改動（他→她、加的字）不會變回去。這句只留在記憶體，跟著那一筆聽寫，翻譯或換語氣後清掉。
- App 重開過、沒有留著的句子時，重新套用更正，提示改成「已換上你記住的字，看過再複製整句，也可以接著改。」

設計：`design.md`。離屏圖：`render/`；真視窗截圖：`ui/`。

## 完成判準

| 判準 | 結果 | 證據 |
|---|---|---|
| 只按記住後再打開，能用按鈕與 ⌘Enter 複製改好的整句 | ✅ 測試視窗、模擬事件；實體鍵盤未測 | `ui-test.log`，`ui/16-reopened-remembered.png` |
| `--ui-test` 有檢查 | ✅ 滑鼠、Tab＋Enter、⌘Enter、Enter 四種；另有同音字、加字、第二次記住、忘掉、沒有留著的句子、下一句不混到 | `ui-test.log` |
| 公證發佈並讀回 | ✅ | `raw/release-0.6.1.log`、`raw/release-readback.log` |
| 請 Lin 試的步驟 | ✅ | 下面 |
| 順便：點 HUD 上的句子要不要直接打開面板 | **沒做**。卡片寫等真人試用後決定，目前沒有試用回饋 | — |

## 審查

另一位沒參與設計與實作的 ux-designer，同一位審兩輪。

- 第 1 輪（`ux-review-1.md`，`099b37e`）：有條件通過，該先改 1 條。再打開時會把原句重新套用更正，記不住的改動變回錯字，面板卻說「改好的句子」又能一鍵複製。
- 第 2 輪（`ux-review-2.md`，`86f337c`）：**有條件通過，該先改 0 條，可以合併**。主要任務 4 次按鍵、0 次點按、卡住 0 次（不算改字）。條件是真機上的注音輸入法與關閉後的焦點，見〈請 Lin 試〉。
- 沒做的兩條打磨，都是以前就有的：打開時 VoiceOver 不會唸提示；翻譯過的句子，沒改之前和改了之後的提示互相矛盾。
- iPhone 模擬器真觸控：不適用，這是 Mac App，沒有 iPhone 畫面。

## 測試（程式 `86f337c`，工作樹的 Sources 沒有未提交的修改）

| 指令 | 結果 | 原始輸出 |
|---|---|---|
| `swift build -j 8` | exit 0 | `swift-build.log` |
| `swift test -j 8` | 167 個，0 失敗，3 略過，exit 0 | `swift-test.log` |
| `HearMe --ui-test`，全新家目錄 | 200 項 ok，0 失敗，1 略過（面板取得鍵盤，螢幕鎖著），exit 0 | `ui-test.log` |
| 執行緒檢查 `--stress-hud 300`、`--stress-live … --rounds 5` | 0 個報告，exit 0 | `stress-hud-tsan.log`、`stress-live-tsan.log` |
| say 音檔（寫明語系）走 `--transcribe` | exit 0，只有規則整理，沒有模型 | `say-transcribe.log` |

`r1/` 是第 1 輪審查前的程式 `099b37e` 的記錄，已被上面的取代。

## 未測

- 真的注音輸入法、實體鍵盤的 ⌃⌥⌘E、關閉後焦點有沒有回到原 App、從說話到貼回別的 App 的完整流程：螢幕鎖著、沒有麥克風。
- 真的重開 App：用清掉留著的句子來模擬。
- 真的翻譯模型、VoiceOver、［複製整句］的藍色與焦點框。
- 沒有真人第一次使用的觀察。

## 安全

安全：不適用。沒有新的對外連線、密鑰、依賴或存檔；留著的句子只在記憶體，不寫檔、不進事件記錄。

## 風險與復原

- 風險：複製會換掉剪貼簿。只有句子和貼上的不同時才開放，按鈕寫明「複製整句」，複製後有提示。
- 怎麼復原：`gh release edit v0.6.0 -R river0825/hear-me --latest`，已更新的人手動裝回 0.6.0；程式用 `git revert a539c89`。沒有資料格式改動。

## 請 Lin 試（MacBook Pro）

1. 選單列 Hear Me →「有新版本…」更新到 0.6.1。
2. 備忘錄裡說一句話，貼上後按 ⌃⌥⌘E。
3. 用注音改兩處，按［記住］。
4. 再按 ⌃⌥⌘E：應該是剛改完的整句。按 Enter 複製。
5. 選取原本那句，按 ⌘V：應該換成改好的句子。

## 規定沒守好的地方

卡片規定改檔用 Edit／Write、指令一次一件事。我有幾次用 `sed -i` 改原始碼，也有幾次把多個測試放在同一條指令裡平行跑。改完都看過 diff 並重新編譯、測試。

## 發佈

- **0.6.1**，2026-12-24 18:17 公開：https://github.com/river0825/hear-me/releases/tag/v0.6.1 ，main `a539c89`。發佈前 fetch 過，main 和線上版（0.6.0）都沒有別人未併的東西。
- 發版：Developer ID 簽章、公證 Accepted、已 staple，exit 0（`raw/release-0.6.1.log`）。
- 讀回線上下載的那份：sha256 相符、版本 0.6.1、公證與 staple 有效，`--ui-test` 全過，exit 0（`raw/release-readback.log`）。
- GitHub CI：交件時 main 這次的執行還沒跑完，沒有結果可報。上一次（Q1156）失敗是 GitHub 沒派到 macOS 機器（The job was not acquired by Runner），測試沒有跑。標籤觸發的 Release 工作流程成功，沒有蓋掉公證版（設計上看到已有就不上傳）。

## Discord 交付

threads.json key `hearme`，任務 Q1074，message `1585602635984281761`，給 Lin 的頁面 https://claude.ai/artifact/MTPKFYvvn9p8qcHovbpMU1，無附件。讀回 `match: true`：`discord-readback-1585602635984281761.json`。

## 清理

清理：刪了 3 項 0.59G；df 剩餘 409.89G → 409.42G；留著 0 項
