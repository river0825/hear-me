# Hear Me STATUS

原名〈說寫〉（shuoxie），CEO 10-23 15:5x 指示改名 Hear Me 並放上 GitHub：https://github.com/river0825/hear-me（CEO 10-23 17:4x 指示改公開）。

最後更新：2026-12-31（第十九輪：「改這句」面板開了就不見）

## 是什麼
CEO 10-23 直接交辦：「參考 Typeless 的功能，寫一個可以語音輸入的軟體」。
做出來的是 macOS 選單列 app〈Hear Me〉：按住 fn（或右 ⌥／右 ⌘）說話，放開後把 Apple 裝置端語音辨識的逐字稿交給 Apple 裝置端模型整理（去填充詞、去重複、改口只留最後、補標點、明確列舉才條列、依 app 換語氣、個人字典、翻譯），再用 ⌘V 貼進原本在用的 app，剪貼簿還原。**全程不連外，沒有任何雲端 API 或 runtime 依賴。**

## Typeless 功能對照（來源：typeless.com 首頁與定價頁，10-23 抓）

| Typeless | Hear Me 這一輪 | 備註 |
|---|---|---|
| 按住說話、貼進任何 app | ✅ fn／右⌥／右⌘ 按住說、放開貼；快速點一下＝持續聽到下一次點 | 快捷鍵與貼上需要「輔助使用」權限 |
| 去填充詞、去重複 | ✅ 裝置端模型；「照打」模式只用規則 | 證據 `docs/evidence/run-*.txt` |
| 改口只留最後（「三點，不對，四點」） | ✅ 逐字稿有「不對／不是／應該是」時加提醒 | 「不對」穩定；「不是」這種語意含糊的會保留原句（見 run-zh-correction.txt 第三例） |
| 自動排版（清單、步驟） | ✅ 只在明確列舉三項以上才條列 | 第一版什麼都條列，已修 |
| 個人字典 | ✅ 同時餵給辨識（contextual strings）與整理模型 | 辨識端對 TTS 的「IronNote」沒救回，整理端 3/3 修回 |
| 更正記憶（Typeless 的「字典自動加入」） | ✅ 10-23 第三輪：「錯的→對的」配對存本機；逐字稿一出來先確定性替換，再告訴整理模型，右邊的詞也餵給辨識器。入口在 12-23 換成「改這句」（第十二輪） | CEO 10-23 16:0x 提議；證據 `run-corrections.txt` |
| 每個 app 不同語氣 | ✅ bundle id → 一般／正式／口語／照打；預設郵件正式、通訊軟體口語、終端機與寫程式的 App 用「AI 提示」、Xcode 照打 | 設定頁可改，支援前綴規則 |
| 100+ 語言、自動偵測 | ✅ 兩種語言自動偵測（10-23 第四輪）：主語言＋第二語言兩個模型同時聽同一段聲音，放開後用「信心 × 文字系統比對」挑一個；整理模型也跟著用該語言的規則。預設 zh_TW＋en_US | 不是 100 種；只有兩種。10-23 17:4x CEO 說「直接把它變成公開的 repo」被英文模型搶走（「So the champions and Gong Kai」），規則收緊：只有主語言模型自己吐出非本語言文字（漢字比例＜0.5）才考慮第二語言。證據 `run-dual-language.txt` |
| 翻譯 | ✅ 輸出語言：英文／日文／台灣正體中文 | 日文把「首頁」直譯了；en→zh 用了「崩潰」「發送」等非台灣用語 |
| 選取文字下語音指令（改短、換語氣、翻譯、摘要、提問） | ✅ 按住 ⇧＋快捷鍵；先 ⌘C 抓選取文字；用問的開小視窗回答，不動原文；要求改字也先在小視窗顯示，按 Enter 或［換掉原文］才取代，終端機只能複製 | 檔案路徑驗過「翻成英文、正式一點」與「縮短成一句」 |
| 個人化風格學習 | ❌ 沒做 | 需要累積記錄再做 |
| 隱私：零雲端、不訓練、記錄在本機 | ✅ 比 Typeless 更嚴：根本不連網 | 記錄 `~/Library/Application Support/HearMe/history.jsonl` |
| Windows／iOS／Android | ❌ 只有 macOS 26+（Apple Silicon、Apple Intelligence 開啟） | |
| 「Ask anything」查資料、開網頁 | ❌ 不做（會連外） | |

## 怎麼跑

```
builtin cd hearme
swift build                      # 需要 Xcode 26+（macOS 27 SDK），Swift 5 語言模式
swift test                       # 14 個單元測試（按住／點一下狀態機、規則清理、語氣對照、記錄檔、提示詞）
./scripts/bundle.sh              # 產 build/HearMe.app（release，ad-hoc 簽名）；傳給別台：ditto -c -k --keepParent build/HearMe.app build/HearMe.zip 再 croc send
open build/HearMe.app           # 選單列出現麥克風圖示；第一次會要「輔助使用」與「麥克風」

# 無麥克風的機器：走檔案路徑
./scripts/make-test-audio.sh     # 用系統 TTS 產 4 段測試音檔到 docs/evidence/（gitignore）
.build/debug/HearMe --doctor
.build/debug/HearMe --simulate-live docs/evidence/zh-list.wav --polish --verbose   # 即時路徑（麥克風串流）用音檔模擬
.build/debug/HearMe --transcribe docs/evidence/zh-list.wav --polish --tone casual --dict "release notes"
.build/debug/HearMe --polish-text "嗯 我明天 呃 明天下午三點 不對 四點 要跟客戶開會"
.build/debug/HearMe --command "<選取的文字>" --say "幫我翻成英文"
HEARME_DEMO=1 build/HearMe.app/Contents/MacOS/HearMe   # 啟動 1 秒後自動開始聽寫
.build/debug/HearMe --render-ui docs/evidence/ui          # HUD 各狀態與設定頁離屏畫成 PNG
```

第一次用 fn 鍵前，到「系統設定 → 鍵盤 → 按下 🌐 鍵時」改成「不做任何動作」，否則系統自己的聽寫／表情符號會跟著跳出來。

## 證據（10-23，這台 Mac Studio，M3 Ultra、macOS 27.0）

| 關卡 | 結果 | 證據 |
|---|---|---|
| 編譯、單元測試 | `swift build` 過；`swift test` 14/14 | 本檔；重跑即可 |
| 裝置端模型可用 | `SystemLanguageModel.default.availability == available` | `--doctor` 輸出 |
| 語音辨識（檔案） | zh_TW 6.4 秒音檔 0.2–0.5 秒出稿；en_US 第一次 12.8 秒（含下載模型），之後 0.2 秒 | `docs/evidence/run-*.txt` |
| 整理（裝置端模型） | 每段 0.6–1.5 秒 | 同上 |
| 改口 | 「三點 不對 四點」→「我明天下午四點要跟客戶開會，你幫我記一下。」 | `run-zh-correction.txt` |
| 條列 | 「三件事 第一…第二…第三…」→ 編號三行；一般句子不條列 | `run-zh-list.txt`、`run-zh-correction.txt` |
| 字典 | 辨識出「Irannote」，整理後 3/3 次是「IronNote」；「繪出」→「匯出」 | `run-zh-dict.txt` |
| 英文不被翻譯、去 um/uh/you know | ✅ | `run-en-filler.txt` |
| 翻譯 | 中→英、中→日、英→中 | `run-translate.txt` |
| 選取文字下指令 | 翻成英文並正式化、縮短 | `run-command-and-translate.txt` |
| app 啟動 | `build/HearMe.app` 以 `HEARME_DEMO=1` 啟動，跑 5 秒沒 crash，log 只有「Accessibility not granted yet」 | `docs/evidence/app-launch.log` |
| HUD 與設定頁外觀 | `screencapture` 被擋（終端機沒有螢幕錄製權限），改用 `--render-ui` 離屏畫出 5 個 HUD 狀態與設定頁 | `docs/evidence/ui/*.png` |
| 即時路徑（麥克風串流的那條程式路徑） | `--simulate-live` 把音檔切成麥克風大小的塊餵進即時辨識：三段都 44 筆左右的即時更新、最後一筆 final、收尾 0.06 秒 | `run-simulate-live.txt` |
| **真人收音、快捷鍵／選單啟動、貼進別的 app** | ✅ **CEO 的 Mac 10-23 16:04–16:06 通過**：內建麥克風 48 kHz → 16 kHz，五段真實語音即時辨識、收尾 0.03–0.17 秒、貼上。第一次因麥克風權限 2.5 秒才起來、0 buffer，之後都正常 | `docs/evidence/ceo-mac-log-2026-10-23.txt`（CEO 貼來的 log） |

## 10-23 第二輪：CEO 那台卡在「聽寫中」關不掉
CEO 的 Mac（macOS 26.6.2、Apple Silicon、Apple Intelligence 未開）用選單「開始聽寫」後一直聽寫中、關不掉。在這台機器用 `--simulate-live` 重現並修了三件事：
1. 辨識結果迴圈每筆都 `await MainActor.run` 回報 UI，主執行緒一忙就整條卡住（CLI 模式 8.7 秒音訊只收到一個字）。改成 `DispatchQueue.main.async`。
2. 分析器收尾後結果流不一定會結束，`await resultsTask.value` 永遠等不到。改成最多等 1.5 秒，之後用已累積的文字。
3. 我寫的逾時包裝用 task group，group 會等子任務結束才返回，逾時形同沒有。改成 continuation 競速。
另外加了：啟動 20 秒逾時、收尾 8 秒逾時、選單「取消（強制回到待命）」、log 寫到 `~/Library/Logs/HearMe.log`（選單「顯示 log 檔」）。
**CEO 那台的根因還沒確認**（沒有 log），新版若再卡住，請把 log 檔貼過來。

## 10-23 第四輪：從 CEO 的 log 修的三件事
1. **Apple Intelligence 沒開**（`appleIntelligenceNotEnabled`；CEO 10-23 晚上回報已在系統設定開好）：整理模型跟 Apple Intelligence 共用裝置端模型，系統沒開就不可用。沒開時輸出＝規則清理；規則清理加了「去掉中文標點前後的空格」（辨識器會寫成「功能 ，看」）。
2. **中文模式說整句英文變亂碼**：做了兩種語言自動偵測（見對照表）。
3. **每次重打包要重勾輔助使用**：ad-hoc 簽名的指定需求含 cdhash，每次都變。改用自簽的「HearMe Dev」程式碼簽章身分（openssl 產、放在獨立的 `~/Library/Keychains/hearme-dev.keychain-db`，無密碼；公鑰憑證在 `Resources/HearMeDev.cer.pem`），指定需求變成「identifier + 憑證指紋」，重打包不變。`scripts/bundle.sh` 偵測到那個 keychain 就用它簽，沒有就退回 ad-hoc。**還沒在 CEO 那台驗證 TCC 真的接受未信任的自簽憑證**；下一次重打包後 log 若 `ax=true`，就是過了。這把身分只保護「權限不用重勾」，遺失就重做一把、重勾一次權限。

## 要 CEO 驗（有麥克風的 Mac，macOS 26+，Apple Intelligence 開啟）
1. `./scripts/bundle.sh && open build/HearMe.app`，允許「輔助使用」（系統會跳出）與「麥克風」（第一次聽寫時跳出）。
2. 開備忘錄，按住 fn 說「嗯 明天下午三點 不對 四點 跟客戶開會 幫我記一下」，放開。預期 2 秒內貼上「明天下午四點跟客戶開會，幫我記一下。」
3. 開郵件寫信，同一句，預期語氣變正式（「您」）。開終端機，預期只去填充詞、不改寫。
4. 選一段文字，按住 ⇧+fn 說「幫我翻成英文」，預期選取處被英文取代。
5. 快速點一下 fn，講一段長的，再點一下結束。
6. 看 `~/Library/Application Support/HearMe/history.jsonl` 有沒有每一筆的 raw／output／秒數。

## 10-23 第三輪：更正記憶（CEO 提議「圈選錯的、輸入正確的，以後記住」）
辨識準確率三層：(1) 辨識前偏好＝個人字典→contextual strings（已有，只能偏向）；(2) 辨識後確定性更正＝這輪做的；(3) Apple 自訂語言模型（`SFCustomLanguageModelData`）只接在舊式 `DictationTranscriber`，新的 `SpeechTranscriber` 沒有這個口，沒做。
做法改成「貼上之後」更正而不是聽寫中：HUD 收音中不接滑鼠。安全規則：中文 1 個字、英文 2 個字母以內的片段不記（全域替換會誤傷）；差異比對時英數字擴到整個單字、中文往左補到 3 個字。

## CI/CD（GitHub Actions，10-23 第五輪）

| 工作流程 | 觸發 | runner／工具 | 做什麼 |
|---|---|---|---|
| `.github/workflows/ci.yml` | push `main`、pull_request | `macos-26`（GitHub 託管 arm64 映像 `macos-26-arm64`，macOS 26.6.2）；`sudo xcode-select -s /Applications/Xcode_26.6.app`（Xcode 26.6 / Swift 6.3.3 / macOS 26.5 SDK） | `swift build`、`swift test` |
| `.github/workflows/release.yml` | push `v*` tag；手動 workflow_dispatch（只出 artifact、不建 release） | 同上 | 匯入自簽身分 → `scripts/bundle.sh` → `codesign -dv --verbose=2`／`-d -r-`／`--verify --strict` 印進 log → `ditto -c -k --keepParent` 成 `build/HearMe.zip` + sha256 → 上傳 artifact `HearMe-<tag>` → `gh release create <tag>` 附 zip 與 sha256，notes＝上個 tag 以來的 commit 清單 + GitHub 自動產生的 |

- **簽章身分**：release 從 repo secret `HEARME_SIGN_P12_BASE64`（「HearMe Dev」p12 的 base64）與 `HEARME_SIGN_P12_PASSWORD` 匯進 runner 的 `~/Library/Keychains/hearme-dev.keychain-db`（與 `bundle.sh` 找的路徑相同），再用 `Resources/HearMeDev.cer.pem` 加進系統信任；secret 不在時印 warning、退回 ad-hoc。p12 與私鑰不進 repo；遺失就重做一把、重設 secret、重勾一次權限。
- **版本號**：`bundle.sh` 讀 `HEARME_VERSION`（tag 去掉 v）與 `HEARME_BUILD`（run number）寫進 Info.plist；本機跑不帶這兩個變數就維持 `Resources/Info.plist` 的值。
- **怎麼發版**：`git tag v0.1.2 && git push origin v0.1.2`。約 1–2 分鐘後 zip 在 `https://github.com/river0825/hear-me/releases/tag/v0.1.2`，同一份也在該 run 的 Artifacts。tag 已有 release 時改為覆蓋上傳資產。
- **證據（v0.1.0，10-23 17:1x）**：
  - CI run #1 綠：https://github.com/river0825/hear-me/actions/runs/39930719474 — build 11 秒、23/23 XCTest 過、整個 job 31 秒。
  - Release run #1 綠：https://github.com/river0825/hear-me/actions/runs/39930875737 — log 印出 `1 valid identities found`、`Authority=HearMe Dev`、`designated => identifier "xyz.riverdm.hearme" and certificate leaf = H"9b1df6796456df0b21c86d051fea503f6454b077"`、`satisfies its Designated Requirement`、Info.plist 0.1.0。
  - Release：https://github.com/river0825/hear-me/releases/tag/v0.1.0 — `HearMe.zip` 1,426,761 bytes，sha256 `f234bb6b…0fb771e2`。
  - 下載回這台 Mac 解開比對：sha256 與 log 一致；`codesign -d -r-` 的指定需求與本機 `bundle.sh` 產的**完全相同**，`codesign --verify --strict` 過。對 TCC 來說 CI 打包＝本機打包，權限不用重勾（前提仍是 S-1：TCC 接受自簽憑證還沒在 CEO 那台驗）。
- **證據（v0.1.1，10-23 17:2x）**：改完 release notes 由 commit 產生後第一次 tag 失敗——runner 的 `/bin/bash` 是 3.2，`$TAG）`（全形括號）會把多位元組字元的第一個 byte 吃進變數名，`TAG\xef: unbound variable`；改成 `${TAG}）` 後重打 tag。Release run 綠：https://github.com/river0825/hear-me/actions/runs/39931510614；release https://github.com/river0825/hear-me/releases/tag/v0.1.1（notes 列出 v0.1.0 → v0.1.1 的兩個 commit；`HearMe.zip` 1,426,773 bytes，Info.plist 0.1.1 / build 4，指定需求同上）。手動 workflow_dispatch 也驗過：https://github.com/river0825/hear-me/actions/runs/39931356901 只出 artifact `HearMe-main`、不建 release。
- **寫 workflow 的坑**：runner 的 bash 是 3.2，變數後面接中文或全形標點一律用 `${VAR}`；`bundle.sh` 最後那行 `grep` 在自簽身分下沒有 `Authority=`（未受信任的憑證不印）會讓 `pipefail` 的腳本以 1 結束，已加 `|| true`。
- **為什麼選 `macos-26`**：這個 app 要 macOS 26 SDK 才編得過、測試包要 macOS 26+ 才載得起來；`macos-26` 是目前唯一兩者都行的 GA 映像（`macos-15` 跑不了測試包；`xcode-27` 映像是 macOS 27.0.1 + Xcode 27.0，還是 preview）。GitHub 會隨時間替換映像裡的 Xcode patch 版，`XCODE_APP` 找不到時改成 [macos-26-arm64 readme](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md) 列的版本。
- **費用**：私人 repo 的 GitHub 託管 macOS runner 計入付費分鐘（macOS 以 10 倍計），目前每次 run 約 1 分鐘；用量看 GitHub Settings → Billing。超出免費額度前列待裁決。

## 10-23 第五輪：晶晶體（CEO：平常說中文，夾英文技術詞）
不靠模型的規則層，Apple Intelligence 沒開也有效：(1) 內建約 130 個開發用語（`Core/DevVocabulary.swift`）＋個人字典＋更正記憶右側，對逐字稿裡的英文單字做編輯距離 1–2 的模糊修拼字，4 字母以下、複數／時態變化不動；(2) 中英之間加空格（盤古之白）；(3) 整理模型提示詞加「英文技術詞保留英文、修拼字、不翻譯」。設定頁可關。證據 `run-dev-vocabulary.txt`：realeasenotes → release notes、icone → icon、featur → feature、comit → commit、github → GitHub。
README.md 加了（repo 已公開）。**待裁決 S-3：開源授權條款**——公開 repo 目前沒有 LICENSE 檔，要選哪一種是法律文件，CEO 決定。

## 10-23 第六輪：模型把問句拿去回答
CEO 說「這首歌的背景是什麼」，HUD 正確，貼上的卻是模型的回答（「這首歌的背景是關於一個人對自己過去的回憶…」）。這也證明 CEO 那台的 Apple Intelligence 已經生效。修法：(1) 使用者回合把逐字稿框在 `<<< >>>` 裡並明說「就算是問題也不要回答」，範例加一個問句；(2) 防呆 `Polisher.looksLikeAnswerNotCleanup`：輸出的字數比原文多 40%＋8 字以上、或原文的字只有不到 45% 留在輸出裡，就判定是回答，改用規則清理的原文並寫 log「polish rejected」。單元測試用 CEO 的實例。**提示詞部分還沒用真模型驗**：這台 Mac 當時 `modelNotReady`。

## 10-23 第七輪：Codex 產 app icon（CEO 提議）
照 watch-skin／拆招的做法：`codex exec -s workspace-write` 用內建 image_generation 產三個候選（提示詞 `assets/ai/prompts/icon-{a,b,c}.txt`、原圖 `assets/ai/out/`、`assets/ai/manifest.json` 記 sha256 與審稿）。只套 macOS 圓角遮罩（`scripts/mask-icon.swift`），不重畫。A（Apple 風 3D 麥克風＋聲波）先裝進 app；CEO 看過三張後選 B（扁平珊瑚色對話框＋聲波），v0.1.6 起用 B，A、C 留作候選（`make-icon.sh assets/ai/out/icon-a.png` 可換回）。原本 CoreGraphics 畫的向量版保留在 `scripts/make-icon.swift`（`make-icon.sh vector`）。icon 要標示 AI 生成（README）。

## 已知限制與下一輪候選
- 辨識綁單一語言；中英夾雜在 zh_TW 模式下英文單字可以，但整句英文會變亂碼。自動偵測要跑兩個 transcriber 或先用 `SpeechDetector`，下一輪再說。
- 辨識的時間寫成「3:00」「1st」這種數字格式，整理模型通常會改回「三點」「first」，但不保證。
- 裝置端模型對「不是」這類改口判斷保守（會整句保留）；「不對」穩定。要更準可以在逐字稿層做規則，或等更大的模型。
- ad-hoc 簽名：每次重打包，輔助使用權限要重新勾。要穩定需要 Apple Development 憑證（這台機器 `security find-identity` 沒有任何簽章身分 → 待裁決：要不要用 CEO 的 Apple ID 建開發憑證）。
- fn 鍵的系統預設動作要使用者自己改；之後可以用 CGEvent tap 攔掉，但要「輸入監控」權限。
- 沒做：個人化風格學習、Windows／手機版、HUD 顯示波形、長句的即時逐字顯示只顯示最後 90 字。
- 日文翻譯會把中文專有名詞直譯（「首頁」）；可以在翻譯模式也餵字典對照。

## 10-23 第八輪：icon 定案 B、v0.1.6
CEO 看過三張候選選 B，`make-icon.sh` 預設改成 B，tag v0.1.6（Release 由 CI 出，croc 碼不變）。CEO 回報 Apple Intelligence 已設定好。

## 10-23 第九輪：MIT 授權、GitHub 自動更新（CEO 核准連 GitHub）
- `LICENSE` MIT（S-3 結案）。
- `Core/Updater.swift`：啟動 15 秒後與每 6 小時匿名打 `api.github.com/repos/river0825/hear-me/releases/latest`（設定「自動檢查更新」可關，預設開）。有新版 → 選單最上面「有新版本 vX，下載並安裝…」；按下後：下載 CI 出的 `HearMe.zip`＋`.sha256` → 比對 sha256 → `ditto` 解開、去隔離屬性 → 用 Security framework 檢查新 bundle **滿足正在跑的 app 的指定需求**（`identifier "xyz.riverdm.hearme" and certificate leaf = H"9b1d…b077"`）→ 舊 bundle 移到一旁再丟垃圾桶、新 bundle 放原路徑 → 用 `/bin/sh` 等舊程序退出後 `open` 新的。選單另有「檢查更新…」。CLI：`--check-update`、`--update --target <HearMe.app>`；GUI 無頭測試用 `HEARME_UPDATE_NOW=1`。
- 證據 `docs/evidence/run-update.txt`（這台 Mac 真跑）：(1) CLI 把本機打的 0.1.5 從 GitHub 更新到 v0.1.6，3.6 秒，`codesign --verify --strict` 過；(2) 反向：目標是 ad-hoc 簽的 → 簽章檢查失敗（-67050）、目標不動；(3) GUI：0.1.5 啟動 → 6 秒內下載、驗章、換掉、重啟，log 看到 `launched 0.1.6`，`lsof` 確認新程序跑的是 ~/Applications 裡換過的檔。
- 限制：app 要放在使用者寫得到的資料夾（應用程式或 ~/Applications 都可）；App Translocation（隔離路徑）下會拒絕並提示先移到應用程式；ad-hoc 簽的開發版不會自動更新（本機 `bundle.sh` 有 keychain 時都是 HearMe Dev 簽，沒問題）。
- **CEO 這次還是要用 croc 裝一次 v0.1.7**（第一個含更新器的版本），之後就從選單更新。沒驗的：CEO 那台的 TCC 在更新後是否仍 `ax=true`（簽章相同、路徑相同，理論上會）。

## 10-26 第十輪：Apple Developer 簽章（CEO 10-26 說「我現在有 apple developer 了，請幫忙 sign」）
公司 10-26 已有 Apple Developer team 437258HXBJ、App Store Connect API key（Admin）與 agent 用的 `apple-signing.keychain-db`（見 `../hq/ios/README.md`）。帳號上還沒有 Developer ID Application 憑證（API 查過 0 張），而 agent 建憑證會被 auto mode 分類器擋（Access Added As A Means，跟 hq/ios 當初一樣），所以做好了所有不用憑證的部分：
- `../hq/ios/setup-developer-id.sh`：用 ASC API 建 Developer ID Application 憑證、匯入 apple-signing keychain（含 Apple 的 Developer ID G2／WWDR G3 中繼憑證）、p12 備份到 gopass `services/apple/developer-id-cert/`。**要 CEO 跑一次**（`! hq/ios/setup-developer-id.sh`）。
- `scripts/bundle.sh`：有 Developer ID 就用它簽（`--options runtime --timestamp`＋`Resources/HearMe.entitlements` 的 `com.apple.security.device.audio-input`，hardened runtime 沒這條會收不到麥克風），沒有退回 HearMe Dev，再沒有退回 ad-hoc。已驗退回路徑：這台目前仍簽出 HearMe Dev 的指定需求。
- `scripts/notarize.sh`：zip → `notarytool submit --wait` → `stapler staple` → `spctl -a`。金鑰從 env 或 gopass `services/apple/asc-api-key/`。
- `Core/Updater.swift`：新 bundle 滿足「目前 app 的指定需求」**或**「Developer ID＋team OU 437258HXBJ＋identifier」其一即可，所以 HearMe Dev 簽的 app（跑這版以後的程式）可以自動換到 Developer ID 版；之後憑證到期換新也不會斷。測試 `testDeveloperIdRequirementParses`。
- `.github/workflows/release.yml`：有 `HEARME_DEVID_P12_BASE64`／`HEARME_DEVID_P12_PASSWORD` 就匯入 Developer ID 簽（並下載 Apple 中繼憑證）；有 `HEARME_ASC_KEY_P8_BASE64`／`HEARME_ASC_KEY_ID`／`HEARME_ASC_ISSUER_ID` 就公證＋staple；都沒有就照舊 HearMe Dev。
- 憑證建好後要做的：(1) 把 p12 與 ASC key 設成 GitHub secrets（`gh secret set` 從 gopass 讀）；(2) 本機 `bundle.sh`＋`notarize.sh` 真跑一次，`spctl -a -vv` 要看到 `source=Notarized Developer ID`；(3) tag 新版，CI 出公證過的 Release；(4) 用 HearMe Dev 簽的 app 跑更新器，驗它接受 Developer ID 版（證據補進 `run-update.txt`）。
- 影響 CEO：裝的 v0.1.7 只認 HearMe Dev，**換成 Developer ID 的第一版要手動裝一次**，輔助使用與麥克風權限因憑證不同會再問一次；之後就穩定了，而且不再需要 `xattr -cr`。
- **待裁決 S-5**：CI 公證要把 ASC API key 放進 GitHub secrets。現在那把是 Admin 權限，放進公開 repo 的 secrets（只有 tag push 會用、fork 的 PR 拿不到）風險可接受嗎？替代：CEO 在 App Store Connect → 使用者與存取 → 整合，另建一把 Developer 權限的 key 專供公證，告訴我 gopass 路徑。沒裁決前 CI 出的是「Developer ID 簽但沒公證」的版本（Gatekeeper 第一次開會警告，但 TCC 穩定）。

## 10-29 第十一輪：Developer ID 憑證到位、第一個公證版 v0.2.0
- ASC API 建 Developer ID 被 Apple 擋：403「This operation can only be performed by the Account Holder」。改成 `setup-developer-id.sh --csr` 在這台產私鑰＋CSR → CEO 在 developer.apple.com 建 → `--import`。憑證 `Developer ID Application: HungHao lin (437258HXBJ)`，cert id PCZ3JLCRAR，到期 2027-11-28；p12 在 gopass `services/apple/developer-id-cert/`。
- `bundle.sh` 簽出 `flags=0x10000(runtime)`、Authority 鏈到 Apple Root CA、有時戳、帶麥克風 entitlement；指定需求＝`Updater.developerIdRequirement`。`notarize.sh` 送 Apple：Accepted，staple 成功，`spctl -a -vv` → `source=Notarized Developer ID`。（順手修了 notarize.sh 兩個誤判：pipefail＋`grep -q` 的 SIGPIPE、`codesign -dv` 預設不印 Authority。）
- 用 `codesign -R` 驗更新器的需求字串：公證版通過、同一份改用 HearMe Dev 簽就失敗。
- 已發 **v0.2.0**（第一個公證版）。證據 `docs/evidence/run-developer-id.txt`：(1) 從 GitHub 下載、加上瀏覽器隔離標記後 `spctl` → accepted、`source=Notarized Developer ID`；(2) HearMe Dev 簽的 0.1.8 自動更新到 v0.2.0，3 秒，log `new bundle satisfies [Developer ID team 437258HXBJ]`，新程序是 Developer ID、hardened runtime；`ax` 由 true 變 false，換憑證要重勾一次（預期）；(3) CI 的 v0.2.0 run 印出「already has HearMe.zip … not uploaded」，Release 上的 sha256 仍是公證版。
- 這台 Mac 的裝置端模型恢復可用，問句防呆用真模型補驗過（`run-question-guard.txt`）：「欸 這首歌的背景是什麼」→「這首歌的背景是什麼？」，沒有回答；改口、晶晶體也對。
- 發版改由這台 Mac：`scripts/release-local.sh <版本>`（bundle → 公證 → zip＋sha256 → `gh release create`）。CI 看到 Release 已有 HearMe.zip 且自己不是 Developer ID 簽的，就不上傳，避免自簽版蓋掉公證版。S-5 若核准把 Developer ID p12 與 ASC key 放進 GitHub secrets，CI 就能自己公證，release-local.sh 變成備援。

## 11-03 回報巡檢：使用者說「未驗證的開發者」打不開
- 來源：客服信（mail-bug `2026-11-03T0934-8aba58b9`）。任務檔 `../hq/tasks/2026-11-03-hearme-feedback-1.md`。
- 從 GitHub 下載最新 Release v0.2.0、加 Safari 隔離標記後驗：`spctl` → accepted、`source=Notarized Developer ID`，`stapler validate` 通過，zip sha256 與 Release 附檔一致。對照 v0.1.7：`rejected`、`origin=HearMe Dev`、沒 ticket。證據 `docs/evidence/run-gatekeeper-2026-11-03.txt`。
- 結論：最新版沒問題，不用補公證；使用者很可能裝到 v0.1.7 以前的自簽版。README 安裝第 4 點與 KB 改成先確認版本（取得資訊／`spctl -a -vv`）、刪舊版重抓 releases/latest、最新版仍跳警告再回報。S-5 不變。
- 回覆使用者由 PM／客服處理（建議內容見任務檔「## 結果」）。

## 12-31 第十九輪：「改這句」面板開了就不見（Q1361，v0.6.2）

- Lin 回報「hear me 的改這一句，壞掉了」，沒說症狀。用真滑鼠、真注音在 GitHub 的 macOS 26、27 機器上重現兩個錯，不確定 Lin 遇到的是哪一個。
- **連點兩下「改這句」**：第一下開面板、提示消失，第二下點到後面的 App，面板失去鍵盤又沒改過字，就自己關掉。面板已經開著時連點也一樣，字會打進後面的 App。現在按下後的系統連點時間內（`NSEvent.doubleClickInterval`）失去鍵盤會拿回來。間隔更長的第二下、平常點別處，照舊關掉沒改過的面板。
- **注音組字中按 Esc**：注音先結束組字才把 Esc 傳下來，`hasMarkedText()` 那時已是 false，面板關掉、改好的字不見。現在看按鍵按下時是否在組字（`ComposingTextView.wasComposing`），第一下 Esc 不關面板。打到一半的注音（例「ㄐㄧ」）會變成文字留在框裡，那是輸入法自己放的，要自己刪。
- 證據：`docs/evidence/Q1361/`。
- **沒驗過**：有瀏海的 MacBook Pro、實體鍵盤、注音以外的輸入法。

## 12-24 第十八輪：只按「記住」後，還能複製整句（Q1074，v0.6.1）

- 改好錯字只按［記住］，再打開「改上一句」時，以前兩顆按鈕都是灰的。現在顯示的句子和當初貼上的不同，就能直接複製整句（按鈕、⌘Enter、Enter）。句子沒改過時照舊停用。
- 只按［記住］或［忘掉］時，使用者改完的整句留在記憶體（`Pipeline.remembered`，跟著那一筆記錄的 id），再打開就顯示它：記不住的改動（他→她、加的字）不會變回去。翻譯或換語氣後清掉。App 重開過就重新套用更正，提示會請使用者看過再複製。
- 面板的 `Shown`／`canSubmit` 決定按鈕與提示。設計、兩輪審查（有條件通過，該先改 0 條）、證據：`docs/evidence/Q1074/`。
- 「點提示上的句子就打開面板」沒做：卡片寫等真人試用後決定，目前沒有試用回報。
- **沒驗過**：螢幕鎖著，實體鍵盤的 ⌃⌥⌘E、真的注音輸入法、貼回別的 App。

## 12-24 第十七輪：貼上之後再翻譯或換語氣（Q1156，v0.6.0）

- Lin：「能不能在貼上之後也可以有機會可以再選擇要不要翻譯、或是選擇語調情境」。設計與兩輪審查：`docs/evidence/Q1156/design/`。
- **怎麼用**：貼上後的提示有「翻譯／換語氣」，⌃⌥⌘R 和選單列打開同一份選單（翻成英文／中文、五種語氣、還原）。提示收掉後仍可用，到下一次聽寫為止。語氣和語言分開記，換一件另一件不變；每一版都從逐字稿重做，不從上一版改（`Core/Redo.swift`）。
- **替換**（`Core/Replacer.swift`）：先用輔助使用核對游標前那段等於剛貼上的字，再選取、貼上。讀不到輸入框且貼上後沒動過時，才用 ⇧← 選回並以 ⌘C 核對，上限 200 字。選取期間攔住按鍵與點擊（`KeyHold`），有動作就放棄並照順序放行。不能確定、終端機、寫程式的 App 讀不到輸入框時，一律放剪貼簿並說「沒換掉」。放棄時一定取消反白，按鍵送回原本那個 App，不送給後來換到前面的。
- **已知限制**：⌘C 沒拿到字、App 又把貼上的字縮短、游標後面還有字，三件同時發生時，取消反白可能選到後面的字（`design/review-2.md` B5）。
- **模型不能用的說明**：0.5.0 的「不用做什麼」全部拿掉（R-CEO 裁決）。Siri 語言和 Mac 不一樣時直接說去哪裡改（`Core/ModelLanguages.swift`）。讀 Siri 語言用的不是公開 API，讀不到時用保守文案。
- **沒驗過**：見 `docs/evidence/Q1156/REPORT.md`〈未測〉。這台的 Siri 語言在 15:45 變成英文，模型不能用，所以真模型的各動作 12 次沒跑。

## 12-24 第十六輪：提示窗跟瀏海結合、關得掉、不擋游標（Q1154，v0.5.0）

- Lin 用 0.4.2 回報「這個位置會擋到，而且關不掉。能不能跟我們 mac book pro 的瀏海結合」。規格與競品研究：`docs/evidence/Q1154/design/design.md`。
- **位置**（`App/HUDPlacement.swift`，純計算、有單元測試）：聽寫中只占瀏海兩側與下面一行；結果是掛在瀏海下的卡片。沒有瀏海的螢幕放在選單列中間，訊息在選單列下。游標所在的輸入框（`CaretLocator`，輔助使用 API，最多等 0.15 秒）若在那裡就避開，移到螢幕下方。瀏海尺寸一律問系統，不寫死機型。
- **關掉**：訊息有 ×、點空白處、Esc 都能關；聽寫與整理中按 Esc 或停在上面 0.3 秒出現的 × 取消，取消後可「還是要貼上」。Esc 用只在聽寫／整理中存在的事件攔截（`EscapeKey`），不用 Carbon 快捷鍵：按住 fn 等修飾鍵時 Carbon 收不到。
- **「還在下載需要的模型」**：那是 macOS 自己的 Apple Intelligence 模型（`modelNotReady`），0.4.2 沒有多要任何檔案，App 也拿不到進度。做這輪時開發機剛好也在這個狀態，系統的 ModelCatalog 記錄把整套模型標成未就緒；macOS 為什麼變成這樣沒查到。現在：說明發生什麼、聽寫照常、好了通知一次（`Core/ModelWatch.swift`）；按改字快捷鍵時在開麥克風前就說。
- 0.5.0 已公證發佈並讀回；貼上後的快速動作（Q1156）只在設計稿 §11 預留版位，沒有實作。
- **沒驗過**：真的瀏海、實體鍵盤的 Esc（鎖定畫面收不到全域按鍵）、真麥克風的音量條。

## 12-24 第十五輪：翻譯改成單獨一步（Q1143，v0.4.2）

- Lin 回報「翻譯功能沒有作用」。原因：以前一次叫小模型同時整理＋翻譯。它會照抄提示詞的範例（0.4.1：「三點…準備資料」變成「at four … make a note of it」，12/12），或只整理不翻（英→中 5–8/12 原樣貼回英文；0.4.0 有一句中→英 12/12 貼中文）。HUD 不管有沒有翻成都說「已貼上」。
- 現在：`Polisher.clean` 只整理（提示詞不再提輸出語言）→ `Core/Translator.swift` 逐行翻譯，提示詞不放範例；結果要是目標語言、沒有標籤、名稱與數字沒掉，否則重試（最多 3 次）；翻不成保留原話，HUD 說「已貼上，沒有翻成英文」與原因。Q1091 的第二關（`finishEnglish`）被取代，已移除。
- 普通句子（「幫我看一下為什麼 CI 一直失敗」）會被 Apple 的預設內容防護擋下，AI 提示輸出英文時那句每次留在中文。翻譯改用 `SystemLanguageModel(guardrails: .permissiveContentTransformations)`；AI 提示某句翻不出來時用 Translator 再試。
- 整理那步也會抄範例（「我覺得我們應該」變成「我們是不是應該」）：`Polisher.borrowsFromExample` 擋下重做。
- 選取文字只說「翻譯」：中文翻成英文，其他翻成中文；結果不是目標語言就用 Translator 重翻。
- 「照打」與關掉「用 AI 整理」時照舊不翻譯，HUD 每次開 App 說明一次。
- 證據 `docs/evidence/Q1143/REPORT.md`。

## 12-24 第十四輪：輸出英文不再夾中文（Q1091，v0.4.1）

- 原因：中文語音翻英文的提示詞裡，範例答案多數是中文，模型把範例的中文抄進翻譯（「We should maybe先把 the homepage fixed」）。範例答案全改英文，加問句例與「每個意思都要翻出來」。
- 結果還有漢字時跑第二關：英文指令重翻整段（名稱、數字、行數、字數都要對得上才換），不過就逐個中文片語補翻；都不過保留原文，不漏字。`--finish-english <草稿> --raw <逐字稿>` 單跑第二關；`HEARME_NO_ENGLISH_REPAIR=1` 只為量測關掉。
- 8 句 × 12 次：夾中文 9/96 → 0/96；第二關在真實夾中文草稿上 0/48 殘留。證據 `docs/evidence/Q1091/REPORT.md`。

## 12-23 第十三輪：AI 提示、對選取文字提問、技術詞保護（Q1070，v0.4.0）

- **AI 提示語氣**：終端機（Terminal、iTerm、Ghostty、Herdr、Warp、kitty、Alacritty）、VS Code、Cursor、Zed、Claude、Codex／ChatGPT 預設套用。斷句、改口、分類後排成目標、背景、限制、驗收；字都從逐字稿切，不由模型寫。終端機貼成一行（` | ` 分隔），從不送 Enter。8 個字以內的英文指令不動。
- **AI 提示輸出英文**：設定裡的開關，預設關。沒翻好的句子保留中文，提示會說有幾句。
- **對選取文字提問**：⇧＋快捷鍵用問的，開小視窗回答，不動原文；答案存本機記錄，選取的內容不存。要求改字也只開小視窗顯示改好的內容，按「換掉原文」（或 Enter）才取代，而且要確認選取的還是同一段；終端機只能複製（`Question.canReplace`、`Pipeline.replaceSelection`）。不要再加「自動取代」的規則：三輪審查加一次複查，每次都找到會蓋掉程式碼的說法或內容。
- **技術詞保護**：`Core/CodeTerms.swift`；順手修掉 text→test、mode→model 這類誤改。
- **更新時**：只有仍是舊預設「照打」的 App 會換；第一次貼上時提示有［改回原來的方式］，按了每個 App 都回到更新前的語氣（原本照打的回照打，原本沒列的回預設語氣）。
- **已發佈 v0.4.0**（12-23，公證版；從 0.3.0 自動更新實測通過）。真人說話、快捷鍵、在別的 App 換掉文字、貼進 Claude Code 等 Lin 確認。
- 報告、前後對照、還沒驗的：`docs/evidence/Q1070/REPORT.md`。

## 12-23 第十二輪：錯字、改上一句、穩定、誠實的貼上結果（Q1068，v0.3.0）
- **錯字根因**：Apple 的 zh_TW 辨識是 zh_CN 結果逐字簡轉繁，一對多的字固定選錯（界面→界麵、游标→遊標）。`Core/TaiwanText.swift` 用確定性對照修回，網絡也改成網路；38 段合成語音前後對照在 `docs/evidence/Q1068/REPORT.md`。
- **改上一句**：HUD「改這句」或 ⌃⌥⌘E → 小面板改字 → Enter 記住。記的是整個詞，套用時不切斷別的詞。舊的「更正上一次聽寫」「從選取文字學習」拿掉。
- **穩定**：辨識器的資料競爭修掉（改前 ThreadSanitizer 抓得到，改後 20 輪沒有警告）。Lin 遇到的當機沒有重現，資料競爭只是可能原因。下次異常結束會記下當時在做什麼，選單可匯出診斷資料。
- **貼上結果**：對方真的讀了剪貼簿才說「已貼上」，否則說「沒貼上，請按 ⌘V」並把文字留在剪貼簿。隔離的 Herdr 實測：終端機收得到；沒有終端機時回報沒貼上。 已知限制：別的程式（例如剪貼簿管理工具）讀了剪貼簿，也會被當成已貼上。
- **設計審查**：三輪，最後是有條件通過（該先改 0 條）；注音輸入法、關面板後焦點、完整流程要真人驗過才算通過。後續 Q1074。
- **還要有麥克風的 Mac 驗**：真實收音、全域快捷鍵、Lin 自己的 Herdr。

## 待裁決
- **S-5. 要不要讓 CI 自己簽章與公證？** 需要把 Developer ID p12 與 ASC API key 放進 GitHub secrets（公開 repo，只有 tag push 用得到）。不放也行：現在用 `scripts/release-local.sh` 從這台 Mac 發公證版，缺點是發版要這台 Mac 開著。
- ~~S-1. 要不要簽開發憑證？~~ 10-26 CEO 開了 Apple Developer，改用 Developer ID（第十輪）。
- **S-2. 這個 POC 要不要進點子漏斗走產品長審？** 目前是 CEO 直接交辦，沒有提案書；市場上 Typeless、Wispr Flow、superwhisper 已經很擠，差異化只有「完全不連外、免費」。

## 檔案
- `Sources/HearMe/Core/`：`Settings`（偏好、app 語氣規則）、`PushToTalk`（按住／點一下狀態機）、`HotkeyMonitor`（CGEvent tap）、`AudioCapture`、`Transcriber`（SpeechAnalyzer）、`Polisher`（FoundationModels 提示詞）、`TextInjector`（剪貼簿＋⌘V）、`History`、`Pipeline`。
- `Sources/HearMe/App/`：`AppDelegate`（選單列）、`HUDPanel`／`HUDView`／`HUDContent`／`HUDPlacement`（提示窗：視窗、畫面、內容、位置）、`CaretLocator`、`EscapeKey`、`SettingsView`（SwiftUI 設定）、`Main`（CLI 模式）。
- `Tests/HearMeTests/`：純邏輯單元測試。
- `docs/evidence/`：`run-*.txt` 跑出來的逐字稿與整理結果、截圖；`.wav` 不進 git（`make-test-audio.sh` 重產）。
