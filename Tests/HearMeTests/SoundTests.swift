import XCTest
@testable import HearMe

final class SoundTests: XCTestCase {
    private func hit(_ term: String, _ text: String) -> [String] { Sound.hits(of: term, in: Array(text)).map { "\($0.heard)/\($0.differences)" } }

    func testSameSoundDifferentCharacters() {
        XCTAssertEqual(hit("霧嶺", "物領那邊的合約"), ["物領/0"])
        XCTAssertEqual(hit("拾光簿", "我想試用時光部的新版本"), ["時光部/0"])
        XCTAssertEqual(hit("霍雨蓁", "或與真明天請假"), ["或與真/0"])
        XCTAssertEqual(hit("霧嶺", "霧嶺那邊"), ["霧嶺/0"], "already right is a hit too: it was heard")
        XCTAssertEqual(hit("霧嶺", "物理那邊"), [])
    }

    /// ㄣㄥ, ㄗㄓ, ㄌㄋ: one difference each.
    func testPairsThatSpeechMerges() {
        XCTAssertEqual(hit("蔡苡晴", "寄給蔡以芹"), ["蔡以芹/1"])
        XCTAssertEqual(hit("張思齊", "問臧思齊"), ["臧思齊/1"])
        XCTAssertEqual(hit("林宜靜", "您宜靜"), ["您宜靜/1"])
        XCTAssertEqual(hit("蔡苡晴", "寄給才一起"), [])
    }

    func testUmlautAndSecondReadings() {
        XCTAssertEqual(hit("呂安", "魯安"), [], "lü is not lu")
        XCTAssertEqual(hit("曾樂", "增悅"), ["增悅/0"])
    }

    func testLatinNames() {
        XCTAssertEqual(hit("Nuvora", "New Vora的登入頁"), ["New Vora/1"])
        XCTAssertEqual(hit("Nuvora", "打開 nuvora"), ["nuvora/0"])
        XCTAssertEqual(hit("Brambli", "把 Brandble 關掉"), ["Brandble/2"])
        XCTAssertEqual(hit("Nuvora", "a new version of the page"), [])
    }

    /// The whole dictionary in the prompt made the model write its words where nobody said them.
    func testOnlyWordsThatWereHeardGoToTheModel() {
        let words = ["蔡苡晴", "青磐", "霧嶺", "Nuvora", "Kestrel 後台"]
        XCTAssertEqual(Sound.heard(words, in: "我想買一臺新的腳踏車"), [])
        XCTAssertEqual(Sound.heard(words, in: "記得回電給房東，問一下水費的事"), [])
        XCTAssertEqual(Sound.heard(words, in: "蔡以芹說 New Vora 壞了"), ["蔡苡晴", "Nuvora"])
        XCTAssertEqual(Sound.heard(words, in: "打開 kestrel 後台"), ["Kestrel 後台"])
        let r = PolishRequest(raw: "我想買一臺新的腳踏車", tone: .general, outputLanguage: .same, dictionary: words, appName: nil, speechLocale: "zh_TW",
                              corrections: [Correction(wrong: "物領", right: "霧嶺")])
        XCTAssertEqual(r.onlyHeard.dictionary, [])
        XCTAssertEqual(r.onlyHeard.corrections, [])
    }
}
