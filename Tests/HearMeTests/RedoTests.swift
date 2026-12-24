import XCTest
@testable import HearMe

/// Q1156: another language or tone for what was just pasted. The model is faked here.
final class RedoTests: XCTestCase {
    private final class Calls { var cleaned: [Tone] = [], translated: [String] = [], prompts: [Bool] = [] }
    private let calls = Calls()

    private func redo(modelWorks: Bool = true, translates: Bool = true, corrections: [Correction] = []) -> Redo {
        let calls = calls
        return Redo(
            clean: { r in calls.cleaned.append(r.tone); return modelWorks ? ("\(r.tone.rawValue)：\(r.raw)", r.tone != .verbatim) : (r.raw, false) },
            translate: { text, to, _ in
                calls.translated.append(text)
                guard translates else { return .init(text: text, untranslated: [text], lines: 1) }
                return .init(text: to == .english ? "EN \(text.count)" : "中文 \(text.count)")
            },
            prompt: { r, english in
                calls.prompts.append(english)
                let han = PromptText.hasHan(r.raw)
                let lines = [PromptLine(text: english && han ? "Fix it." : r.raw, section: PromptSection.allCases[0]),
                             PromptLine(text: english && han ? "Keep it." : r.raw, section: PromptSection.allCases[1])]
                return PromptDraft(lines: lines, english: english && han, usedModel: modelWorks, englishTitles: english || !han)
            },
            corrections: corrections)
    }

    private func pasted(_ raw: String = "明天下午開會", tone: Tone = .general, bundleId: String? = "com.apple.TextEdit") -> Pasted {
        let v = Pasted.Version(tone: tone, base: raw, text: raw)
        return Pasted(raw: raw, localeId: "zh_TW", bundleId: bundleId, appName: nil, first: v, shown: v)
    }

    private func made(_ o: Redo.Outcome, line: UInt = #line) throws -> Pasted.Version {
        guard case .made(let v, _) = o else { XCTFail("\(o)", line: line); throw XCTSkip("not made") }
        return v
    }

    func testToneStartsFromTheTranscriptNotFromTheLastVersion() async throws {
        var p = pasted()
        p.shown = try made(await redo().run(.tone(.formal), on: p))
        let v = try made(await redo().run(.tone(.casual), on: p))
        XCTAssertEqual(v.text, "casual：明天下午開會")
        XCTAssertEqual(calls.cleaned, [.formal, .casual])
        XCTAssertEqual(calls.translated, [])
    }

    func testToneKeepsTheTranslation() async throws {
        var p = pasted()
        p.shown = try made(await redo().run(.language(.english), on: p))
        XCTAssertEqual(p.shown.language, .english)
        let v = try made(await redo().run(.tone(.formal), on: p))
        XCTAssertEqual(v.language, .english)
        XCTAssertEqual(v.tone, .formal)
        XCTAssertEqual(calls.translated.last, "formal：明天下午開會")
    }

    func testBackToTheSpokenLanguageNeedsNoModel() async throws {
        var p = pasted()
        p.shown = try made(await redo().run(.language(.english), on: p))
        XCTAssertTrue(Redo.isInstant(.language(.traditionalChinese), on: p))
        let before = calls.translated.count
        let v = try made(await redo().run(.language(.traditionalChinese), on: p))
        XCTAssertEqual(v.text, "明天下午開會")
        XCTAssertEqual(v.language, .same)
        XCTAssertEqual(calls.translated.count, before)
    }

    func testRestoreIsTheFirstPaste() async throws {
        var p = pasted()
        p.shown = try made(await redo().run(.tone(.formal), on: p))
        XCTAssertTrue(p.canRestore)
        let back = try made(await redo(modelWorks: false).run(.restore, on: p))
        XCTAssertEqual(back, p.first)
    }

    func testFailuresPasteNothing() async {
        let tone = await redo(modelWorks: false).run(.tone(.formal), on: pasted())
        XCTAssertEqual(tone, .failed)
        let language = await redo(translates: false).run(.language(.english), on: pasted())
        XCTAssertEqual(language, .failed)
        let prompt = await redo(modelWorks: false).run(.tone(.aiPrompt), on: pasted())
        XCTAssertEqual(prompt, .failed)
        // The tone worked and the translation did not: half of it is not what was asked for.
        var p = pasted()
        p.shown = .init(tone: .general, language: .english, base: p.raw, text: "Meeting tomorrow.")
        let half = await redo(translates: false).run(.tone(.formal), on: p)
        XCTAssertEqual(half, .failed)
    }

    func testVerbatimWorksWithoutTheModel() async throws {
        var p = pasted()
        p.shown = .init(tone: .formal, base: "明天下午將召開會議。", text: "明天下午將召開會議。")
        XCTAssertTrue(Redo.isInstant(.tone(.verbatim), on: p))
        let v = try made(await redo(modelWorks: false).run(.tone(.verbatim), on: p))
        XCTAssertEqual(v.text, "明天下午開會")
    }

    func testVeryShortTextIsTheSameAndNotAFailure() async {
        let p = pasted("好的")
        let o = await redo(modelWorks: false).run(.tone(.formal), on: p)
        XCTAssertEqual(o, .same(.init(tone: .formal, base: "好的", text: "好的")))
    }

    func testPromptInATerminalIsOneLine() async throws {
        let terminal = try made(await redo().run(.tone(.aiPrompt), on: pasted(bundleId: "com.apple.Terminal")))
        XCTAssertFalse(terminal.text.contains("\n"))
        XCTAssertTrue(terminal.text.contains(" | "))
        let editor = try made(await redo().run(.tone(.aiPrompt), on: pasted()))
        XCTAssertTrue(editor.text.contains("\n"))
    }

    func testEnglishPromptIsBuiltInOneGo() async throws {
        var p = pasted()
        p.shown = try made(await redo().run(.tone(.aiPrompt), on: p))
        let v = try made(await redo().run(.language(.english), on: p))
        XCTAssertEqual(calls.prompts, [false, true])
        XCTAssertEqual(calls.translated, [])
        XCTAssertEqual(v.language, .english)
    }

    func testChinesePromptFromEnglishSpeechIsTranslatedAfterwards() async throws {
        var p = pasted("Fix the settings page")
        p.shown = .init(tone: .general, language: .traditionalChinese, base: p.raw, text: "修好設定頁")
        let v = try made(await redo().run(.tone(.aiPrompt), on: p))
        XCTAssertEqual(calls.prompts, [false])
        XCTAssertEqual(calls.translated.count, 1)
        XCTAssertEqual(v.language, .traditionalChinese)
    }

    func testCorrectionsAreAppliedToTheNewVersion() async throws {
        let c = Correction(wrong: "formal", right: "正式")
        let v = try made(await redo(corrections: [c]).run(.tone(.formal), on: pasted()))
        XCTAssertEqual(v.text, "正式：明天下午開會")
    }

    func testLanguagesOffered() {
        XCTAssertEqual(pasted("明天開會").languages, [.english])
        XCTAssertEqual(pasted("Meeting tomorrow afternoon").languages, [.traditionalChinese])
        XCTAssertEqual(pasted("明日の会議です").languages, [.english, .traditionalChinese])
    }
}
