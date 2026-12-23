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
