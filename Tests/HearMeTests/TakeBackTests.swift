import XCTest
@testable import HearMe

/// 改回 gives back what was said, place by place, and only what the user took back counts as taken back.
@MainActor
final class TakeBackTests: XCTestCase {
    private let chat = "com.example.chat"
    private func words(_ dictionary: [String] = []) -> MyWords {
        let s = Settings(defaults: UserDefaults(suiteName: "hearme-test-\(UUID().uuidString)")!)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let w = MyWords(settings: s, corrections: CorrectionStore(url: dir.appendingPathComponent("c.json")), learned: LearnedStore(url: dir.appendingPathComponent("l.json")))
        for d in dictionary { _ = w.add(d) }
        return w
    }
    private func pasted(said: String, _ text: String, _ swaps: [MyWords.Swap]) -> Pasted {
        let v = Pasted.Version(tone: .general, base: text, text: text)
        return Pasted(raw: text, localeId: "zh_TW", bundleId: chat, appName: nil, first: v, shown: v, words: swaps.map { WordLine(swap: $0) }, said: said)
    }
    private func back(_ p: Pasted, _ written: String) -> Pasted? {
        let s = p.words.first { $0.id == written }!.swap
        return p.exchanging([WordLine(swap: s, back: .init(swap: s, stopped: false))])
    }
    private func again(_ p: Pasted, _ written: String) -> Pasted? { p.exchanging([WordLine(swap: p.words.first { $0.id == written }!.swap)]) }

    // MARK: place by place

    func testAWordThatWasRightAllAlongStays() {
        let p = pasted(said: "拾光簿的時光部", "拾光簿的拾光簿", [.init(heard: "時光部", written: "拾光簿")])
        let b = back(p, "拾光簿")
        XCTAssertEqual(b?.shown.text, "拾光簿的時光部")
        XCTAssertEqual(b?.raw, "拾光簿的時光部")
        XCTAssertEqual(b.flatMap { again($0, "拾光簿") }?.shown.text, "拾光簿的拾光簿")
        XCTAssertEqual(p.places(of: p.words[0].swap), 1)
    }

    func testTwoMishearingsOfOneWordEachGetTheirOwn() {
        let s = MyWords.merged([.init(heard: "時光部", written: "拾光簿"), .init(heard: "時光布", written: "拾光簿")], [])
        XCTAssertEqual(s, [.init(heard: "時光部", written: "拾光簿", others: ["時光布"])])
        let p = pasted(said: "時光部和時光布都要", "拾光簿和拾光簿都要。", s)
        XCTAssertEqual(back(p, "拾光簿")?.shown.text, "時光部和時光布都要。")
        XCTAssertEqual(p.places(of: s[0]), 2)
    }

    /// Only the capitals were put right in the first one, so it was the word all along.
    func testCapitalsAloneAreTheWordItself() {
        let p = pasted(said: "nuvora 和 New Vora 都要", "Nuvora 和 Nuvora 都要", [.init(heard: "New Vora", written: "Nuvora")])
        XCTAssertEqual(back(p, "Nuvora")?.shown.text, "Nuvora 和 New Vora 都要")
        XCTAssertEqual(p.places(of: p.words[0].swap), 1)
    }

    func testPutBackDoesNotTouchTheSameCharactersElsewhere() {
        let p = pasted(said: "物領那邊的事物領域", "霧嶺那邊的事物領域", [.init(heard: "物領", written: "霧嶺")])
        let b = back(p, "霧嶺")
        XCTAssertEqual(b?.shown.text, "物領那邊的事物領域")
        XCTAssertEqual(b.flatMap { again($0, "霧嶺") }?.shown.text, "霧嶺那邊的事物領域")
    }

    func testOneOfTwoWordsPutBackLeavesTheOtherAsItWasHeard() {
        let p = pasted(said: "時光部和物領", "拾光簿和霧嶺", [.init(heard: "時光部", written: "拾光簿"), .init(heard: "物領", written: "霧嶺")])
        let both = back(back(p, "拾光簿")!, "霧嶺")!
        XCTAssertEqual(both.shown.text, "時光部和物領")
        XCTAssertEqual(again(both, "拾光簿")?.shown.text, "拾光簿和物領")
    }

    /// The model wrote the word once more, or left one out: nobody knows which one was put in.
    func testWhenThePlacesDoNotMatchNothingIsChanged() {
        XCTAssertNil(back(pasted(said: "時光部或時光布", "拾光簿", [.init(heard: "時光部", written: "拾光簿", others: ["時光布"])]), "拾光簿"))
        // One left and one mishearing: that is the one the user pressed 改回 for.
        XCTAssertEqual(back(pasted(said: "拾光簿，不對，是時光部", "拾光簿。", [.init(heard: "時光部", written: "拾光簿")]), "拾光簿")?.shown.text, "時光部。")
        XCTAssertNil(back(pasted(said: "拾光簿的時光部", "拾光簿、拾光簿、拾光簿", [.init(heard: "時光部", written: "拾光簿")]), "拾光簿"))
        // All of them were put in for the same thing, so it does not matter how many there are.
        XCTAssertEqual(back(pasted(said: "時光部呢", "拾光簿、拾光簿", [.init(heard: "時光部", written: "拾光簿")]), "拾光簿")?.shown.text, "時光部、時光部")
    }

    // MARK: changed by hand

    /// The user changed their mind about who it is for. Hear Me had been right.
    func testAnotherNameIsNoTakingBack() {
        let w = words(["拾光簿"])
        let swap = MyWords.Swap(heard: "時光部", written: "拾光簿")
        for (new, heard) in [("報價單寄給客戶", "時光部"), ("合約書寄給客戶", "時光布")] {
            w.noticed(old: "拾光簿寄給客戶", new: new, swaps: [.init(heard: heard, written: "拾光簿")], app: chat)
        }
        XCTAssertEqual(w.learned.known.map(\.text), ["拾光簿"])
        XCTAssertEqual(w.learned.known[0].keep, [])
        w.learned.said("拾光簿在樓上", app: chat)       // used in this app, so it is found by sound there
        XCTAssertEqual(w.prepare("時光部在樓上", localeId: "zh_TW", app: chat).swaps, [swap])
    }

    func testACorrectionSurvivesAnotherName() {
        let w = words()
        _ = w.add("霍雨蓁", heard: "或與真")
        w.noticed(old: "寄給霍雨蓁", new: "寄給陳經理", swaps: [.init(heard: "或與真", written: "霍雨蓁")], app: chat)
        XCTAssertEqual(w.corrections.items.map(\.wrong), ["或與真"])
    }

    /// 改回 on the last thing it was heard as: the word itself stays, and 還是要換 makes it as it was.
    func testAWordStaysWhenItsLastMishearingIsTakenBack() {
        let w = words()
        _ = w.add("霍雨蓁", heard: "或與真")
        let before = w.rows
        let t = w.takeBack(.init(heard: "或與真", written: "霍雨蓁"))
        XCTAssertEqual(w.rows.map(\.text), ["霍雨蓁"])
        XCTAssertEqual(w.prepare("寄給或與真", localeId: "zh_TW", app: chat).text, "寄給或與真")
        w.putBack(t)
        XCTAssertEqual(w.rows.map(\.text), before.map(\.text))
        XCTAssertEqual(w.rows[0].heard.map(\.wrong), ["或與真"])
        XCTAssertEqual(w.settings.dictionary, [])
    }

    /// The same in 改這句: the user agreed to no more replacing, not to losing the word.
    func testAWordStaysWhenItIsTakenBackInThePanel() {
        let w = words()
        _ = w.add("霍雨蓁", heard: "或與真")
        let plan = FixPlan.make(old: "寄給霍雨蓁", new: "寄給或與真", known: w.corrections.items, translated: false)
        XCTAssertEqual(plan.items.compactMap(\.forget).map(\.wrong), ["或與真"])
        XCTAssertTrue(w.remember(plan.items, old: "寄給霍雨蓁", new: "寄給或與真", app: chat))
        XCTAssertEqual(w.corrections.items, [])
        XCTAssertEqual(w.rows.map(\.text), ["霍雨蓁"])
    }

    /// Two mishearings in one sentence are taken back with one press, and that is once.
    func testOnePressIsOnce() {
        let w = words(["拾光簿"])
        let t = w.takeBack(.init(heard: "時光部", written: "拾光簿", others: ["時光布"]))
        XCTAssertFalse(t.stopped)
        XCTAssertEqual(w.learned.known.first?.keep, ["時光部", "時光布"])
        XCTAssertTrue(w.takeBack(.init(heard: "石光布", written: "拾光簿")).stopped)
    }
}
