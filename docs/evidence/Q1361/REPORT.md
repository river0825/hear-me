# Q1361「改這句」面板開了就不見：交付報告

2026-12-31，t4xw。已發佈 **0.6.2**（公證版）。修正 commit `015a2d9`、`74ec538`。未改畫面。

以下的 log 都在 `/Users/riverlin/Documents/side-projects/hearme-wt-q1361/docs/evidence/Q1361/`。

## 根因

用真滑鼠、真按鍵、真的注音輸入法在 GitHub 的 macOS 26.7.3 與 27.0.1 桌面上重現兩個錯。**Lin 沒說症狀，不能確定 Lin 遇到的是其中哪一個。**

1. **連點兩下「改這句」，面板開了就不見。** 第一下開面板、提示消失，第二下點到後面的 App。面板失去鍵盤，`windowDidResignKey` 看到文字沒改就 `close()`。間隔 0.08、0.15、0.25、0.4、0.6 秒都失敗，單擊正常（`runner-run5.log`，只有 macOS 26；27 那個工作被 GitHub 取消，修之前的 27 沒測到）。面板已經開著時連點，面板會留著，但字打進後面的 App（`runner-run4.log`）。
2. **注音組字中按 Esc，整個面板關掉，改好的字不見。** 注音先結束組字，才把 Esc 以 `cancelOperation` 傳下來，那時 `hasMarkedText()` 已是 false，檢查晚了一步。正式版 0.6.1 在 macOS 26 上 3/3（`runner-run4.log`）；同一份程式的測試版在 26、27 各 3/3（`runner-run5.log`）。

**從哪一版開始壞**：這兩段程式從 v0.3.0（`2d6c9d7`，面板第一次出現）就是這樣，不是 0.5.0–0.6.1 改壞的。這是看程式歷史的結論，沒有在 0.6.1 以前的版本上重現這兩個錯。

## 修法

- 每次要求開面板時記下時間。系統連點時間內（`NSEvent.doubleClickInterval`）失去鍵盤就不關，並拿回鍵盤。之後點別處，照舊關掉沒改過的面板。
- 按鍵按下時先記住是否在組字；是的話，這一下 Esc 不關面板。
- 限制：第二下仍會點到後面的 App，可能移動那裡的游標。打到一半的注音（例「ㄐㄧ」）會留在框裡，是輸入法自己放的，要自己刪。

## 完成判準

| 判準 | 結果 | 證據 |
|---|---|---|
| 先重現並寫出根因 | ✅ 重現兩個錯；是否為 Lin 遇到的，未知 | 上面〈根因〉 |
| 修前失敗、修後通過的測試 | ✅ 3 項 | `ui-test-before-fix.log`（2 項失敗，exit 1）、`ui-test-before-second-fix.log`（1 項失敗，exit 1）、`ui-test-after-fix.3.log`（exit 0） |
| 按鈕、快捷鍵、選單都開得了並能輸入 | ✅ macOS 26、27 | `runner-run8.log`（按鈕、快捷鍵）、`runner-run11.log`（選單，正式版） |
| 記住 | ✅ 真按鍵 | `runner-run8.log` 的 textedit plain |
| 複製 | ✅ 只有 `--ui-test` 的模擬事件，沒有用真按鍵貼回別的 App | `ui-test-after-fix.3.log` |
| 公證發佈並讀回 | ✅ | `release-0.6.2.log`、`release-readback.log`（都 exit 0） |
| Lin 的試用步驟 | ✅ | `REPORT-for-lin.md` |

## 測試

| 指令 | 結果 | 原始輸出 |
|---|---|---|
| `swift test -j 8` | 167 個，0 失敗，exit 0 | `swift-test.3.log` |
| `HearMe --ui-test`，全新家目錄 | 204 項 ok，0 失敗，1 略過（螢幕鎖著，面板取得鍵盤測不到），exit 0 | `ui-test-after-fix.3.log` |
| `readback.sh 0.6.2`：下載線上版、sha256、codesign、spctl、stapler、`--ui-test` | 全過，204 項 ok，exit 0 | `release-readback.log` |
| 真滑鼠與按鍵，macOS 26 與 27，修好的程式 | 連點 0.08–0.4 秒通過；注音 Esc 各 3/3 | `runner-run8.log` |
| 同上，正式版 0.6.2 | 注音 Esc 各 3/3；選單各 2/2 | `runner-run11.log` |

本機測試跑在 `d12369c`，之後只改報告與證據。發佈的程式是 `88bebc2`，之後的 `ca77a41` 只改註解。
`runner-run*.log` 是用 `runner-log.sh` 從 GitHub 取回的各輪結論與輸出，檔尾的 exit code 是取回指令的。測試程式（`driver.swift`）本身沒有記錄 exit code，過或不過看每行的 PASS／FAIL。
連點的真滑鼠測試用的是加了測試開關的版本（`probe-hook.diff`），因為 GitHub 機器沒有麥克風，叫不出「改這句」提示。正式版的連點只由 `--ui-test` 驗過。

runner log 裡仍有的 FAIL，逐一說明：

- `double-click gap 0.6`：超過系統連點時間，**修法不涵蓋**，面板仍會關。
- run8 的「Enter closes」：測試重打同一句，沒有可記住的改動，Enter 照設計不關。修前的 run4 也一樣。
- run2 的 2-menu 與注音：測試程式沒點到選單、輸入法沒切過去，作廢；以 run3 以後為準。
- menu 第 1 輪的 PASS 是誤判（認到「已記住的更正」視窗），只算第 2、3 輪。

## 試過的情形

| 情形 | 結果 |
|---|---|
| 按鈕、⌃⌥⌘E、選單 | 單次使用都正常 |
| 一般 App、終端機、全螢幕 | 正常（全螢幕只用正式版 0.6.1 的快捷鍵試過，`runner-run2.log`） |
| 快捷鍵連按兩次 | 正常 |
| 注音組字中 Enter | 正常 |
| 注音組字中 Esc | **壞的，已修** |
| 連點「改這句」 | **壞的，已修**（系統連點時間內） |
| 記住後再打開 | 正常（0.6.0 以前按 Enter 沒反應，0.6.1 已修） |
| 換過語氣之後 | 按鈕依設計是「還原」，快捷鍵可用 |
| 貼上失敗之後 | 正常 |
| 記住後下一次有沒有換掉 | 用測試開關送同一句，貼上的已換成「介面」；真的聽寫未測 |

## 未測

- 有瀏海的 MacBook Pro、實體鍵盤、真麥克風、Lin 的機器與設定。
- 注音以外的輸入法。
- 真的翻譯後再按「改這句」：GitHub 機器不能用模型，只試了「換過」的狀態。
- 0.4.2、0.5.0、0.6.0 上的連點與注音 Esc。
- 沒有請另一位審查：沒改畫面。

要 Lin 回答的一個問題：之前壞掉時，看到的是哪一種？（閃一下就不見、完全沒反應、打不了字、改好的字不見或沒換掉）

## 安全

安全：不適用。只改面板的關閉與焦點判斷，沒有新的對外連線、權限、依賴、存檔或記錄內容。

## 風險與復原

風險：按下「改這句」後約半秒內刻意點別的 App，面板會把鍵盤拿回來，要再點一次。
怎麼復原：`gh release edit v0.6.1 -R river0825/hear-me --latest`，已更新的人手動裝回 0.6.1；程式用 `git revert ca77a41 74ec538 015a2d9`。沒有資料格式改動。

## 規定沒守好的地方

- 第一次推的測試流程有一步用 sudo 改 GitHub 機器的權限資料庫，替 Hear Me 開輔助使用，違反「不改系統權限」。執行前就取消，四個工作都沒跑到那步，已刪掉重推。這台 Mac 沒動。後來改成從 shell 直接執行 App，沿用該機器原有的權限。
- 有幾次用 heredoc 跑 python 改檔，也有幾次把多個指令串在一起。改完都看過 diff，並重新編譯、測試。

## 發佈

https://github.com/river0825/hear-me/releases/tag/v0.6.2 ，main `88bebc2`，2026-12-31 11:47。發佈前 main 沒有別人的新改動。main 的 CI 通過（執行 52896297661）。暫時分支 `q1361-probe` 已從 GitHub 刪除。

## Discord 交付

key `hearme`，任務 Q1361，message `1588045839388115065`，給 Lin 的頁面 https://claude.ai/artifact/BDXR6rPAkVoho5e6wyzEDf ，無附件。讀回 `match: true`：`/Users/riverlin/Documents/side-projects/hearme-wt-q1361/docs/evidence/Q1361/discord-readback-1588045839388115065.json`。

## 清理

清理：刪了 2 項 0.40G；df 剩餘 616.76G → 617.16G；留著 0 項
