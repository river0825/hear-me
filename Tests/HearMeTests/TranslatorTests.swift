import XCTest
@testable import HearMe

/// Q1143: translation is a step of its own, and what the model gives back is checked.
final class TranslatorTests: XCTestCase {
    private let english = "I think we should fix the settings page first."

    private func fake(_ answers: [String?]) -> (ask: Translator.Ask, calls: () -> Int) {
        final class Box { var n = 0 }
        let box = Box()
        return ({ _, _, _ in defer { box.n += 1 }; return box.n < answers.count ? answers[box.n] : answers.last! }, { box.n })
    }

    func testIsNeeded() {
        XCTAssertTrue(Translator.isNeeded("明天開會", to: .english))
        XCTAssertTrue(Translator.isNeeded("We should 先把 it fixed", to: .english))
        XCTAssertFalse(Translator.isNeeded(english, to: .english))
        XCTAssertTrue(Translator.isNeeded(english, to: .traditionalChinese))
        XCTAssertFalse(Translator.isNeeded("把 GitHub 的 repo merge 到 main", to: .traditionalChinese))
        XCTAssertTrue(Translator.isNeeded("明日の会議です", to: .traditionalChinese))
        XCTAssertTrue(Translator.isNeeded("明天開會", to: .japanese))
        XCTAssertFalse(Translator.isNeeded("明天開會", to: .same))
        XCTAssertFalse(Translator.isNeeded("，。", to: .english))
    }

    func testSourceGivenBackIsNotATranslation() async {
        let (ask, calls) = fake([english, "我覺得應該先修好設定頁。"])
        let r = await Translator.translate(english, to: .traditionalChinese, ask: ask)
        XCTAssertEqual(r, .init(text: "我覺得應該先修好設定頁。"))
        XCTAssertEqual(calls(), 2)
    }

    func testNeverTranslatedKeepsTheWordsAndSaysSo() async {
        let r = await Translator.translate(english, to: .traditionalChinese, ask: fake([english]).ask)
        XCTAssertEqual(r.text, english)
        XCTAssertTrue(r.failed)
        let report = PasteReport(r, to: .traditionalChinese)
        XCTAssertEqual(report.title, "已貼上，沒有翻成中文")
        XCTAssertEqual(report.note, "這次沒翻好，貼的是你說的原話。")
        XCTAssertNil(report.caution)
    }

    func testChineseLeftInEnglishIsAskedAgain() async {
        let r = await Translator.translate("先把首頁改好", to: .english, ask: fake(["We should maybe先把 the homepage fixed", nil, "Fix the homepage first."]).ask)
        XCTAssertEqual(r.text, "Fix the homepage first.")
        XCTAssertEqual(PasteReport(r, to: .english).title, "已貼上（英文）")
    }

    func testWrongNumberIsAskedAgain() async {
        let source = "明天下午 3:00 我要跟客戶開會。"
        let r = await Translator.translate(source, to: .english, ask: fake(["I have a meeting at four tomorrow.", "I have a meeting at three tomorrow."]).ask)
        XCTAssertEqual(r.text, "I have a meeting at three tomorrow.")
    }

    func testNumbers() {
        XCTAssertEqual(Translator.missingNumbers(in: "at 3 p.m.", from: "下午 3:00"), [])
        XCTAssertEqual(Translator.missingNumbers(in: "at 3 p.m.", from: "15:00"), [])
        XCTAssertEqual(Translator.missingNumbers(in: "at 4:30", from: "4:30"), [])
        XCTAssertEqual(Translator.missingNumbers(in: "下午三點", from: "at 3"), [])
        XCTAssertEqual(Translator.missingNumbers(in: "先修設定頁", from: "20 pages"), ["20"])
        XCTAssertEqual(Translator.missingNumbers(in: "at four", from: "3:00"), ["3"])
        XCTAssertEqual(Translator.missingNumbers(in: "1,200 people", from: "1200 人"), [])
        XCTAssertEqual(Translator.missing(in: "Close the issue there.", from: "把 GitHub 上的 issue 關掉"), ["GitHub"])
    }

    func testListKeepsLinesAndMarkers() async {
        let r = await Translator.translate("這次要做兩件事：\n1. 更新登入頁\n2. release notes", to: .english,
                                           ask: fake(["Two things this time:", "Update the login page"]).ask)
        XCTAssertEqual(r.text, "Two things this time:\n1. Update the login page\n2. release notes")
        XCTAssertEqual(r.lines, 3)
        XCTAssertTrue(r.untranslated.isEmpty)
    }

    func testPartlyTranslated() async {
        let r = await Translator.translate("更新登入頁\n修閃退", to: .english, ask: fake(["Update the login page", "修閃退"]).ask)
        XCTAssertEqual(r.text, "Update the login page\n修閃退")
        XCTAssertEqual(PasteReport(r, to: .english).title, "已貼上，有 1 句沒翻成英文")
    }

    func testLabelsAndLengthAreRejected() {
        XCTAssertFalse(Translator.accepts("Translation: Fix it.", of: "修好它", to: .english))
        XCTAssertFalse(Translator.accepts("Fix it.\nNote: polite.", of: "修好它", to: .english))
        XCTAssertFalse(Translator.accepts(String(repeating: "word ", count: 60), of: "修好它", to: .english))
        XCTAssertTrue(Translator.accepts("Fix it.", of: "修好它", to: .english))
    }

    /// The instructions of the cleanup never ask for another language, and those of the translator hold no example to copy.
    func testPromptsAreSeparate() {
        for locale in ["zh_TW", "en_US"] {
            func p(_ lang: OutputLanguage) -> String {
                Polisher.instructions(for: PolishRequest(raw: "x", tone: .general, outputLanguage: lang, dictionary: [], appName: nil, speechLocale: locale))
            }
            for lang in OutputLanguage.allCases { XCTAssertEqual(p(lang), p(.same)) }
        }
        XCTAssertFalse(PromptText.hasHan(Translator.instructions(to: .traditionalChinese, tone: .formal)))
    }

    func testGlossaryOnlyWhenTheTextHasTheWord() {
        XCTAssertTrue(Translator.glossary(for: "When can we ship this feature?", to: .traditionalChinese).contains("推出"))
        XCTAssertEqual(Translator.glossary(for: "The relationship is fine.", to: .traditionalChinese), "")
        XCTAssertEqual(Translator.glossary(for: "The ship arrives on Friday.", to: .traditionalChinese), "")
        XCTAssertTrue(Translator.glossary(for: "這個功能什麼時候可以上線", to: .english).contains("go live"))
        XCTAssertEqual(Translator.glossary(for: "會議改到星期五", to: .english), "")
    }

    func testSpokenTranslationTarget() {
        func t(_ say: String, _ selected: String) -> OutputLanguage? { Explainer.translationTarget(of: say, selected: selected) }
        XCTAssertEqual(t("翻譯", "會議改到星期五"), .english)
        XCTAssertEqual(t("幫我翻譯這段", "會議改到星期五"), .english)
        XCTAssertEqual(t("翻譯", english), .traditionalChinese)
        XCTAssertEqual(t("翻譯成英文", english), .english)
        XCTAssertEqual(t("嗯 幫我翻成英文 然後語氣正式一點", "會議"), .english)
        XCTAssertEqual(t("這段翻成中文", english), .traditionalChinese)
        XCTAssertEqual(t("翻成日文", "會議"), .japanese)
        XCTAssertEqual(t("translate to English", "會議"), .english)
        XCTAssertEqual(t("translate this", english), .traditionalChinese)
        XCTAssertNil(t("翻成韓文", "會議"))
        XCTAssertNil(t("翻譯得更口語一點", "會議"))
        XCTAssertNil(t("改短一點", "會議"))
    }

    // MARK: what the HUD says when nothing can be translated

    @MainActor private func pipeline(_ set: (Settings) -> Void) -> Pipeline {
        let s = Settings(defaults: UserDefaults(suiteName: "hearme-test-\(UUID().uuidString)")!)
        (s.outputLanguage, s.appTones, s.defaultTone, s.polishEnabled) = (.english, [], .general, true)
        set(s)
        return Pipeline(settings: s)
    }

    @MainActor func testNotTranslatedSaysWhereToChangeIt() {
        let said = "會議改到星期五"
        let app = pipeline { $0.appTones = [AppToneRule(bundleId: "com.a.", tone: .verbatim)] }
        XCTAssertTrue(app.notTranslatedReport(said, bundleId: "com.a.b")!.note!.contains("每個 App 的語氣"))
        let fallback = pipeline { $0.defaultTone = .verbatim }
        XCTAssertTrue(fallback.notTranslatedReport(said, bundleId: "com.a.b")!.note!.contains("「預設語氣」"))
        let off = pipeline { $0.polishEnabled = false }
        XCTAssertTrue(off.notTranslatedReport(said, bundleId: "com.a.b")!.note!.contains("選單列"))
        XCTAssertNil(off.notTranslatedReport("Already English.", bundleId: "com.a.b"))
        XCTAssertNil(pipeline { $0.outputLanguage = .same; $0.polishEnabled = false }.notTranslatedReport(said, bundleId: nil))
    }

    @MainActor func testNotTranslatedIsSaidOncePerAppAndOnlyWhenShown() {
        let said = "會議改到星期五", p = pipeline { $0.polishEnabled = false }
        func show(_ outcome: TextInjector.PasteOutcome, _ app: String) {
            p.debugSet(state: .idle, finalText: "", volatileText: "", report: p.notTranslatedReport(said, bundleId: app) ?? PasteReport())
            p.show(outcome, of: said)
        }
        show(.notRead, "a")
        XCTAssertNotNil(p.notTranslatedReport(said, bundleId: "a"), "not pasted: the reason was not on screen")
        show(.pasted, "a")
        XCTAssertNil(p.notTranslatedReport(said, bundleId: "a"))
        XCTAssertNotNil(p.notTranslatedReport(said, bundleId: "b"))
    }

    @MainActor func testModelSwitchedOffOpensSystemSettings() {
        let p = pipeline { _ in }
        var r = PasteReport(.init(text: "會議", untranslated: ["會議"]), to: .english)
        r.explain(("Apple Intelligence 沒有打開。", true))
        XCTAssertEqual(r.note, "Apple Intelligence 沒有打開，所以不能翻譯。貼的是原話。")
        p.debugSet(state: .done("會議"), finalText: "", volatileText: "", report: r)
        XCTAssertEqual(HUDAction.of(p), .openModelSettings)
        var waiting = PasteReport(.init(text: "會議", untranslated: ["會議"]), to: .english)
        waiting.explain(ModelLanguages.Status.differ(.init(mac: "繁體中文", siri: "英文")))
        p.debugSet(state: .done("會議"), finalText: "", volatileText: "", report: waiting)
        XCTAssertEqual(HUDAction.of(p), .openModelSettings)
        XCTAssertEqual(waiting.note, "貼的是你說的原話。Mac 是繁體中文，Siri 是英文，兩個要一樣才能用 Apple Intelligence。到「系統設定 → Apple Intelligence 與 Siri → 語言」改成繁體中文。改完可能要等模型重新下載，好了會通知你。")
        waiting.explain(ModelLanguages.Status.unsupported("泰文"))
        p.debugSet(state: .done("會議"), finalText: "", volatileText: "", report: waiting)
        XCTAssertEqual(HUDAction.of(p), .fix, "no setting helps")
        XCTAssertEqual(waiting.title, "已貼上，沒有翻成英文")
    }
}
