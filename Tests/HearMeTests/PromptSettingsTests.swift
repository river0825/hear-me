import XCTest
@testable import HearMe

final class PromptSettingsTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "hearme-test-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return UserDefaults(suiteName: name)!
    }
    private func save(_ rules: [AppToneRule], in d: UserDefaults) { d.set(try! JSONEncoder().encode(rules), forKey: "appTones") }

    func testDefaultsForCodingApps() {
        let s = Settings(defaults: defaults())
        for id in ["com.apple.Terminal", "dev.herdr.app", "com.mitchellh.ghostty", "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "com.anthropic.claudefordesktop"] {
            XCTAssertEqual(s.tone(forBundleId: id), .aiPrompt, id)
        }
        XCTAssertEqual(s.tone(forBundleId: "com.apple.dt.Xcode"), .verbatim)
        XCTAssertTrue(s.promptNews.isEmpty, "a new user has nothing to be told")
        XCTAssertTrue(Settings.isTerminal("dev.herdr.app"))
        XCTAssertFalse(Settings.isTerminal("com.microsoft.VSCode"))
        XCTAssertFalse(Tone.forEveryApp.contains(.aiPrompt))
    }

    func testOnlyUntouchedDefaultsMoveAndOnlyOnce() {
        let d = defaults()
        // iTerm was removed by the user, VS Code changed to 一般, dev.zed. covered by their own prefix.
        save([.init(bundleId: "com.apple.Terminal", tone: .verbatim), .init(bundleId: "com.microsoft.VSCode", tone: .general),
              .init(bundleId: "com.apple.dt.Xcode", tone: .verbatim), .init(bundleId: "dev.zed.", tone: .casual)], in: d)
        let s = Settings(defaults: d)
        XCTAssertEqual(s.tone(forBundleId: "com.apple.Terminal"), .aiPrompt)
        XCTAssertEqual(s.tone(forBundleId: "com.microsoft.VSCode"), .general)
        XCTAssertEqual(s.tone(forBundleId: "com.apple.dt.Xcode"), .verbatim)
        XCTAssertEqual(s.tone(forBundleId: "dev.zed.Zed"), .casual)
        XCTAssertFalse(s.appTones.contains { $0.bundleId == "com.googlecode.iterm2" })
        XCTAssertEqual(s.tone(forBundleId: "dev.herdr.app"), .aiPrompt)
        XCTAssertFalse(s.promptNews.contains("com.microsoft.VSCode"))

        s.revertPromptNews()
        XCTAssertEqual(s.tone(forBundleId: "com.apple.Terminal"), .verbatim)
        XCTAssertFalse(s.appTones.contains { $0.bundleId == "dev.herdr.app" }, "had no rule before the update")
        XCTAssertEqual(s.tone(forBundleId: "dev.herdr.app"), s.defaultTone)
        XCTAssertEqual(s.tone(forBundleId: "com.microsoft.VSCode"), .general)
        let again = Settings(defaults: d)
        XCTAssertEqual(again.tone(forBundleId: "com.apple.Terminal"), .verbatim, "moved a second time")
        XCTAssertTrue(again.promptNews.isEmpty)
    }

    func testSomeoneWhoNeverOpenedSettingsIsToldToo() {
        let d = defaults()
        XCTAssertFalse(Settings(defaults: d, usedBefore: true).promptNews.isEmpty)
        let again = Settings(defaults: d, usedBefore: true)
        XCTAssertFalse(again.promptNews.isEmpty, "not seen yet")
        again.promptNewsSeen()
        XCTAssertTrue(Settings(defaults: d, usedBefore: true).promptNews.isEmpty)
    }

    func testQuestionOrEdit() {
        for s in ["這個錯誤是什麼意思", "幫我找原因", "為什麼會這樣", "解釋這段程式", "下一步要做什麼", "這樣改對嗎", "what does this mean", "explain this"] {
            XCTAssertEqual(Explainer.intent(of: s), .answer, s)
        }
        for s in ["改短一點", "改短一點可以嗎", "翻成英文", "幫我翻譯", "把變數改成 camelCase", "加上註解說明", "縮短", "make it shorter", "translate to English"] {
            XCTAssertEqual(Explainer.intent(of: s), .edit, s)
        }
    }

    /// Design review 1: half of these replaced the selected code with a paragraph about it.
    func testEverydayQuestionsNeverReplaceTheSelection() {
        for s in ["這個錯誤是什麼意思", "我下一步要做什麼", "這要怎麼解決", "為什麼會這樣", "這段在做什麼用的", "這樣寫對嗎", "有更好的寫法嗎", "這很嚴重嗎", "教我怎麼修",
                  "這行有沒有 bug", "這段會不會有問題", "空陣列的時候會不會壞掉", "xs 是空的會不會壞", "這段在幹嘛", "這是哪種寫法", "看不懂", "跟用 for 迴圈差在哪", "是我的問題還是套件的問題",
                  "把這段改成 async 會不會壞掉", "為什麼要把 map 改成 for", "怎麼改比較好", "這型有沒有問題", "幫我看一下", "嗯", "is this safe", "does this leak"] {
            XCTAssertEqual(Explainer.intent(of: s), .answer, s)
        }
    }

    func testClearRequestsToChangeTheText() {
        for s in ["語氣客氣一點", "短一點", "正式一點", "能不能改短一點", "可以幫我翻成英文嗎", "把語氣改得客氣一點然後說明原因", "幫我修這個 bug", "請刪掉註解", "make it more formal", "fix the grammar"] {
            XCTAssertEqual(Explainer.intent(of: s), .edit, s)
        }
    }

    /// Design review 2: "改成", "加上" and "刪掉" also open questions.
    func testQuestionsAboutAChangeNeverReplaceTheSelection() {
        for s in ["改成 for 迴圈效能差多少", "把這個變數的用途講給我聽", "說一下改成 for 迴圈的影響", "幫我確認這段加上快取以後安不安全", "修這個要多久", "換個說法解釋一下",
                  "寫這段的人是想算總價吧", "tell me if this change is safe", "加上 try catch 就不會壞了吧", "換成 map 會比較快吧", "改成這樣應該沒問題吧", "刪掉這行沒關係吧",
                  "user 如果是 null 會發生什麼事", "這裡少了 await 對吧", "告訴我這行的用途", "is this safe to remove", "講解一下這段", "id 沒傳進來的話呢",
                  "刪掉這行可以嗎", "改成這樣可以嗎", "加上索引查詢會變快", "聽說改成 map 更快", "如果拿掉 await", "我想知道改成 for 的結果", "寫這段的人想算總價", "show me what to change", "刪掉的話", "移除這個套件的風險"] {
            XCTAssertEqual(Explainer.intent(of: s), .answer, s)
        }
        for s in ["濃縮成一句話", "把為什麼要更新那句拿掉", "去掉最後一句", "精簡一點", "把最後一句刪掉", "把 total 改名叫 sum", "幫我把這段改成條列", "make it sound more friendly", "改短一點吧", "這段改成條列", "我想改成條列", "加上註解說明", "換個說法"] {
            XCTAssertEqual(Explainer.intent(of: s), .edit, s)
        }
    }

    /// Two reviews found a new wording that put a paragraph over the code, so code is not replaced at all.
    func testCodeAndErrorsAreNeverReplaced() {
        for s in ["const total = items.reduce((a, b) => a + b.price, 0)", "def avg(xs): return sum(xs) / len(xs)", "x = 1", "npm run build --prod", "zsh: command not found: pnpm", "Segmentation fault: 11",
                  "npm ERR! code ERESOLVE", "{\n  \"name\": \"hearme\"\n}", "color: red;", "// 計算總價\nlet total = sum(items)", "TypeError: Cannot read properties of undefined (reading \"map\")", "SELECT id FROM users", "src/cart/Summary.tsx", "retries: 3", "user.name"] {
            XCTAssertTrue(Explainer.keepsOriginal(s, app: "com.microsoft.VSCode"), s)
        }
        for s in ["我們下週（三）會推出新版本，請大家記得更新。", "Please update the app next week. Login is faster now.", "首頁的 dashboard 載入很慢，錯誤訊息也看不懂。", "會議改到三點"] {
            XCTAssertFalse(Explainer.keepsOriginal(s, app: "com.apple.mail"), s)
            XCTAssertTrue(Explainer.keepsOriginal(s, app: "com.apple.Terminal"), "text on a terminal screen cannot be replaced")
        }
    }

    /// Design review 3: a list of what code looks like always misses something, so only plain writing is replaced.
    func testOnlyPlainWritingIsReplaced() {
        for s in ["docker compose up", "npm install left-pad", "git status", "git commit -m \"修正登入按鈕\"", "echo 你好", "- name: 安裝套件\n  run: npm ci", "title: 首頁\nmenu: 選單", "{\n  \"title\": \"首頁\"\n}",
                  "FROM node:22\nWORKDIR /app\nCOPY . .\nRUN npm ci", "錯誤：無法連線到資料庫，連線逾時", "編譯失敗：找不到模組 cart，請確認路徑", "| 指令 | 用途 |\n| npm ci | 安裝 |", "<p>\n  歡迎回來\n</p>", "print(總和)",
                  "def greet\n  puts \"hello\"\nend", "user logged in from new device", "total", "# 計算總價\n# 只算有效的項目", "先裝套件。\nnpm install left-pad express lodash", "2026-12-23 15:40:01 使用者登入", "Run this first.\nnpm install left-pad"] {
            XCTAssertFalse(Explainer.isPlainWriting(s), s)
            XCTAssertTrue(Explainer.keepsOriginal(s, app: "com.apple.Notes"), s)
        }
        for s in ["會議改到週四下午三點，地點不變，請先看過附件。", "dashboard 載入很慢，請大家先不要用。", "1. 更新登入頁\n2. 修掉閃退", "- 更新登入頁\n- 修掉閃退", "說明在 https://example.com/a?b=1，請先看。", "會議改到三點",
                  "The new release makes search faster and fixes the broken links on the pricing page.", "Our iPhone app now opens twice as fast, and login is easier.", "We are sorry that your order failed last week. A refund is on the way.",
                  "Hi Ann,\n\nThe meeting moved to Thursday at three. The room is the same,\nand lunch is at noon.\n\nThanks,\nBo", "The app is slow today."] {
            XCTAssertTrue(Explainer.isPlainWriting(s), s)
            XCTAssertFalse(Explainer.keepsOriginal(s, app: "com.apple.Notes"), s)
            for app in ["com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed", "com.apple.dt.Xcode", "com.jetbrains.intellij", "dev.herdr.app"] { XCTAssertTrue(Explainer.keepsOriginal(s, app: app), app) }
        }
    }

    /// Asked to shorten an English paragraph, the small model answers in Chinese. That is neither an edit nor an answer.
    func testAnEditKeepsTheLanguage() {
        let e = "The app is slow today."
        for say in ["改短一點", "改寫得客氣一點", "加上一句謝謝", "改成大寫開頭", "make it shorter"] { XCTAssertTrue(Explainer.changesLanguage("這個 App 今天很慢。", from: e, instruction: say), say) }
        for say in ["翻成中文", "用中文改寫", "translate this"] { XCTAssertFalse(Explainer.changesLanguage("這個 App 今天很慢。", from: e, instruction: say), say) }
        XCTAssertFalse(Explainer.changesLanguage("The app is 慢 today.", from: e, instruction: "把 slow 改成慢"))
        XCTAssertFalse(Explainer.changesLanguage("The app is slow.", from: e, instruction: "改短一點"))
        XCTAssertFalse(Explainer.changesLanguage("今天很慢。", from: "這個 App 今天很慢。", instruction: "改短一點"))
    }

    func testReview3Wording() {
        for s in ["把 faster 改成 quicker", "把什麼時候改成何時", "語氣活潑一點", "口氣輕鬆一點", "分成三點", "加上一句如果有問題請找客服", "最後加一句如果有問題請找客服", "把下個月改成一月"] { XCTAssertEqual(Explainer.intent(of: s), .edit, s) }
        for s in ["修好了沒", "改版的事情之前有說過了", "改過好幾次都沒用", "翻得不太順", "整理得很亂", "刪掉快取再跑也一樣", "修過以後還是一樣慢", "把 reduce 改成 for 會比較快嗎", "把這行改成 map 可以嗎", "加上一句道歉會不會太多"] { XCTAssertEqual(Explainer.intent(of: s), .answer, s) }
    }

    /// Whatever the wording was: an explanation never goes over code.
    func testAnExplanationIsNotAReplacementForCode() {
        let sum = "const total = items.reduce((a, b) => a + b.price, 0)", user = "const user = await db.users.findOne({ id }); return user.name"
        for (selected, result) in [
            (sum, "使用 for 迴圈的效能較差，因為 reduce 需要遍歷整個陣列並進行累加。"), (sum, "這個變數用於計算所有項目價格的總和。"),
            (user, "這項變更是否安全取決於資料庫的權限。若 `db.users` 集合的查詢權限足夠，則較為安全。建議使用 `.lean()`。"),
            (sum, "This line adds up the price of every item by calling items.reduce()."),
            (sum, "const total = sum(items)\n\n這樣改會比較好讀。"), ("npm ERR! code ERESOLVE", "套件版本互相衝突。"),
        ] { XCTAssertTrue(Explainer.isExplanation(result, insteadOf: selected, instruction: "改一下"), result) }
        for (selected, result, say) in [
            (sum, "const sum = items.reduce((a, b) => a + b.price, 0)", "把 total 改名叫 sum"), (sum, "// 計算所有項目的總價\n\(sum)", "加上註解"),
            ("def avg(xs): return sum(xs) / len(xs)", "def avg(xs):\n    \"\"\"\n    計算平均值。\n    \"\"\"\n    return sum(xs) / len(xs)", "加上註解"),
            ("<h1>歡迎</h1>", "<h1>歡迎回來</h1>", "改成歡迎回來"), ("我們下週（三）會推出新版本。", "下週推出新版。", "改短一點"),
            ("Please update the app next week.", "請在下週更新。", "翻成中文"), ("Please update the app next week.", "Please update soon.", "改短一點"),
        ] { XCTAssertFalse(Explainer.isExplanation(result, insteadOf: selected, instruction: say), result) }
    }

    func testAnswersArePlainTaiwanText() {
        XCTAssertEqual(Explainer.clean("**原因**：`items` 是 undefined，这个组件没有数据。\n```js\n  if (x) {}\n```"), "原因：items 是 undefined，這個元件沒有資料。\n  if (x) {}")
        XCTAssertEqual(TaiwanText.fromSimplified("程式碼在公里後面只有一台，乾淨的麵"), "程式碼在公里後面只有一台，乾淨的麵")
        XCTAssertTrue(Explainer.isTooLong(String(repeating: "at render (app.js:1)\n", count: 500)))
        XCTAssertFalse(Explainer.isTooLong(String(repeating: "at render (app.js:1)\n", count: 100)))
    }

    func testTitlesAndTranslationsTeachNothing() {
        let old = "目標：修登入頁。 | 背景：不要加新的套件。"
        XCTAssertEqual(FixPlan.make(old: old, new: "目標：修登入頁。 | 限制：不要加新的套件。", known: []), .onlyTitles)
        XCTAssertEqual(FixPlan.make(old: old, new: old, known: []), .unchanged)
        guard case .items(let items) = FixPlan.make(old: "目標：修登入業。 | 背景：很慢。", new: "目標：修登入頁。 | 限制：很慢。", known: []) else { return XCTFail() }
        XCTAssertEqual(items.map(\.right), ["登入頁"])
        XCTAssertEqual(FixPlan.make(old: "Fix the page.", new: "Fix the login.", known: [], translated: true), .translation)
        XCTAssertTrue(FixPlan.onlyTitles.canSubmit && FixPlan.translation.canSubmit)
    }

    func testReport() {
        var d = PromptDraft(lines: [PromptLine(text: "A.", section: .goal), PromptLine(text: "乙。", section: .context, untranslated: true)], english: true)
        XCTAssertEqual(PasteReport(d).title, "已貼上，有 1 句沒翻成英文")
        XCTAssertEqual(PasteReport(d).note, "保留原文：「乙。」")
        d.lines[0].untranslated = true
        XCTAssertEqual(PasteReport(d).title, "已貼上，沒有翻成英文")
        d.lines[0].untranslated = false; d.lines[1].untranslated = false
        XCTAssertEqual(PasteReport(d).title, "已貼上（英文）")
        XCTAssertEqual(PasteReport(d).rows.count, 2)
        d.english = false; d.usedModel = false
        XCTAssertEqual(PasteReport(d).title, "已貼上，沒有整理")
    }
}
