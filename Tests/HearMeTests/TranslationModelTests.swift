import XCTest
@testable import HearMe

/// Q1143, on the real on-device model; skipped where there is none (CI).
final class TranslationModelTests: XCTestCase {
    private func polished(_ raw: String, _ locale: String, _ lang: OutputLanguage) async throws -> String {
        try XCTSkipUnless(Polisher.isAvailable, "no on-device model")
        let r = PolishRequest(raw: raw, tone: .general, outputLanguage: lang, dictionary: [], appName: nil, speechLocale: locale)
        return await Polisher.write(r).text
    }

    /// The English sentence came back unchanged.
    func testEnglishSpeechBecomesChinese() async throws {
        let out = try await polished("I think we should fix the settings page 1st and then deal with notifications.", "en_US", .traditionalChinese)
        XCTAssertTrue(PromptText.hasHan(out), out)
        XCTAssertTrue(out.contains("通知"), out)
    }

    /// 0.4.1 pasted the example in its prompt: "at four … Please make a note of it."
    func testChineseSpeechIsNotReplacedByAnExample() async throws {
        let out = try await polished("明天下午 3:00 我要跟客戶開會 ，請你幫我準備資料。", "zh_TW", .english).lowercased()
        XCTAssertFalse(PromptText.hasHan(out), out)
        XCTAssertTrue(out.contains("3") || out.contains("three"), out)
        XCTAssertTrue(out.contains("prepare"), out)
        XCTAssertFalse(out.contains("note of it"), out)
    }

    /// Refused by the default guardrails every time: the first line of the prompt stayed Chinese.
    func testOrdinarySentenceIsNotRefused() async throws {
        try XCTSkipUnless(Polisher.isAvailable)
        let plain = await Translator.translate("幫我看一下為什麼 CI 一直失敗。", to: .english)
        XCTAssertFalse(plain.failed)
        let draft = await PromptBuilder.build("幫我看一下為什麼 CI 一直失敗 是不是 Node 版本的問題 先不要改程式碼", english: true)
        XCTAssertEqual(draft.untranslated, [])
    }
}
