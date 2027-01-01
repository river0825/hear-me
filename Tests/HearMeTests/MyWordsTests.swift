import XCTest
@testable import HearMe

@MainActor
final class MyWordsTests: XCTestCase {
    private let chat = "com.example.chat"
    private func file(_ name: String) -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID()).json") }

    private func words(dictionary: [String] = [], corrections: [(String, String)] = []) -> MyWords {
        let s = Settings(defaults: UserDefaults(suiteName: "hearme-test-\(UUID().uuidString)")!)
        s.dictionary = dictionary
        let c = CorrectionStore(url: file("corrections"))
        for (wrong, right) in corrections { c.learn(wrong: wrong, right: right) }
        let w = MyWords(settings: s, corrections: c, learned: LearnedStore(url: file("learned")))
        w.start()
        return w
    }

    // MARK: one list out of three

    func testAnUpdateKeepsWhatThereWas() {
        let w = words(dictionary: ["拾光簿", "GPT 5", "書"], corrections: [("界麵", "介面"), ("介麵", "介面"), ("時光布", "拾光簿")])
        XCTAssertEqual(Set(w.rows.map(\.text)), ["拾光簿", "GPT 5", "書", "介面"])
        XCTAssertEqual(w.rows.first { $0.text == "介面" }?.heard.map(\.wrong).sorted(), ["介麵", "界麵"].sorted())
        XCTAssertTrue(w.rows.allSatisfy(\.isYours))
        XCTAssertEqual(w.settings.dictionary, ["拾光簿", "GPT 5", "書"], "an older version finds its own")
        XCTAssertEqual(w.prepare("把界麵改掉", localeId: "zh_TW", app: chat).text, "把介面改掉")
    }

    func testAWordThatAnOlderVersionTookOutIsGone() {
        let w = words(dictionary: ["拾光簿", "霧嶺"])
        w.settings.dictionary = ["霧嶺"]
        w.start()
        XCTAssertEqual(w.rows.map(\.text), ["霧嶺"])
    }

    func testAdding() {
        let w = words()
        XCTAssertEqual(w.add(" "), .empty)
        XCTAssertEqual(w.add("書"), .tooShort("書"))
        XCTAssertEqual(w.add("拾光簿"), .added("拾光簿"))
        XCTAssertEqual(w.add("拾光簿"), .known("拾光簿"))
        XCTAssertEqual(w.settings.dictionary, ["拾光簿"])
        XCTAssertEqual(w.add("霧嶺、拾光簿\n書,青磐"), .addedMany(2, skipped: 2))
        XCTAssertEqual(w.undo(), .undone)
        XCTAssertEqual(w.rows.map(\.text), ["拾光簿"])
        XCTAssertEqual(w.add("介面", heard: "介面"), .same)
        XCTAssertEqual(w.add("介面", heard: "界麵"), .addedPair(heard: "界麵", right: "介面"))
        XCTAssertEqual(w.corrections.items.map(\.wrong), ["界麵"])
    }

    func testDeletingTakesItOutOfAllThreeAndCanBeUndone() {
        let w = words(dictionary: ["霧嶺", "拾光簿", "青磐"], corrections: [("時光布", "拾光簿")])
        let before = w.rows
        XCTAssertEqual(w.delete(w.rows.first { $0.text == "拾光簿" }!), .deleted("拾光簿"))
        XCTAssertFalse(w.rows.contains { $0.text == "拾光簿" })
        XCTAssertEqual(w.prepare("時光布的合約", localeId: "zh_TW", app: chat).text, "時光布的合約")
        w.learned.said("霧嶺的合約", app: chat)
        XCTAssertEqual(w.undo(), .undone)
        XCTAssertEqual(w.settings.dictionary, ["霧嶺", "拾光簿", "青磐"], "where it was")
        XCTAssertEqual(Set(w.rows.map(\.text)), Set(before.map(\.text)))
        XCTAssertEqual(w.learned.known.first { $0.text == "霧嶺" }?.count, 1, "what was learned since stays")
        XCTAssertTrue(w.learned.content.forgotten.isEmpty)
        XCTAssertFalse(w.canUndo)
    }

    func testAnotherSpellingForAllThree() {
        let w = words(dictionary: ["拾光布"], corrections: [("時光布", "拾光布")])
        XCTAssertEqual(w.rename(w.rows[0], to: "拾光簿"), .renamed("拾光布", "拾光簿"))
        XCTAssertEqual(w.rows.map(\.text), ["拾光簿"])
        XCTAssertEqual(w.corrections.items.map(\.right), ["拾光簿"])
        XCTAssertEqual(w.settings.dictionary, ["拾光簿"])
        XCTAssertEqual(w.learned.known.map(\.source), [.added])
        XCTAssertEqual(w.undo(), .undone)
        XCTAssertEqual(w.rows.map(\.text), ["拾光布"])
    }

    func testAWordDoesNotDisappearWithItsLastHeardForm() {
        let w = words(corrections: [("界麵", "介面")])
        XCTAssertEqual(w.dropHeard(w.corrections.items[0]), .noLongerAlways("界麵"))
        XCTAssertEqual(w.rows.map(\.text), ["介面"])
    }

    func testClearing() {
        let w = words(dictionary: ["霧嶺"], corrections: [("界麵", "介面")])
        for _ in 0..<2 { w.learned.edited(old: "交密等件", new: "交冪等鍵", app: chat) }
        w.learned.said("物瓴那邊", app: chat)
        XCTAssertEqual(w.counting.count, 1)
        XCTAssertEqual(w.clear(.pending), .cleared(.pending))
        XCTAssertEqual(w.learned.pending, [])
        XCTAssertEqual(w.rows.count, 3)
        XCTAssertEqual(w.clear(.automatic), .cleared(.automatic))
        XCTAssertEqual(Set(w.rows.map(\.text)), ["霧嶺", "介面"])
        XCTAssertEqual(w.clear(.all), .cleared(.all))
        XCTAssertEqual(w.rows, [])
        XCTAssertEqual(w.settings.dictionary, [])
        XCTAssertFalse(w.canUndo)
    }

    func testABrokenFileStopsAllChanges() throws {
        let url = file("learned")
        try Data("{".utf8).write(to: url)
        let s = Settings(defaults: UserDefaults(suiteName: "hearme-test-\(UUID().uuidString)")!)
        let w = MyWords(settings: s, corrections: CorrectionStore(url: file("corrections")), learned: LearnedStore(url: url))
        w.start()
        XCTAssertEqual(w.add("拾光簿"), .notSaved)
        XCTAssertEqual(s.dictionary, [], "not half of it")
        XCTAssertEqual(w.brokenFile, url)
    }

    // MARK: switched off

    func testSwitchedOffOnlyWhatCameByItselfWaits() {
        let w = words(dictionary: ["拾光簿"], corrections: [("界麵", "介面")])
        for _ in 0..<2 { w.learned.edited(old: "交密等件", new: "交冪等鍵", app: chat) }
        w.learned.said("拾光簿在樓上", app: chat)
        let said = "時光部和界麵和密等件"
        XCTAssertEqual(w.prepare(said, localeId: "zh_TW", app: chat).text, "拾光簿和介面和冪等鍵")
        w.settings.learnsWords = false
        XCTAssertEqual(w.prepare(said, localeId: "zh_TW", app: chat).text, "拾光簿和介面和密等件")
        XCTAssertEqual(w.rows.count, 3, "kept")
    }

    // MARK: taken back

    func testTakenBackIsNotReplacedAgainInAnyWay() {
        let w = words(dictionary: ["拾光簿", "Nuvora"], corrections: [("清盤版", "青磐版")])
        w.learned.said("拾光簿在樓上", app: chat)
        let said = "時光部的清盤版和 Nuvara", right = "拾光簿的青磐版和 Nuvora"
        let first = w.prepare(said, localeId: "zh_TW", app: chat)
        XCTAssertEqual(first.text, right)
        XCTAssertEqual(Set(first.swaps.map(\.heard)), ["時光部", "清盤版", "Nuvara"])
        let back = first.swaps.map { w.takeBack($0) }
        let again = w.prepare(said, localeId: "zh_TW", app: chat)
        XCTAssertEqual(again.text, said)
        XCTAssertEqual(again.swaps, [])
        XCTAssertEqual(w.dictionary(for: said), [], "nor is it given to the model")
        XCTAssertEqual(w.dictionary(for: "時光部的合約"), ["Nuvora", "青磐版"], "the word itself was not taken back")
        back.forEach { w.putBack($0) }
        XCTAssertEqual(w.prepare(said, localeId: "zh_TW", app: chat).text, right)
    }

    func testAStoppedWordIsNotGivenToTheModel() {
        let w = words(dictionary: ["拾光簿"])
        _ = w.takeBack(.init(heard: "時光部", written: "拾光簿"))
        XCTAssertTrue(w.takeBack(.init(heard: "時光布", written: "拾光簿")).stopped)
        XCTAssertEqual(w.dictionary(for: "拾光步"), [])
        XCTAssertEqual(w.rows, [])
        XCTAssertEqual(w.toConfirm.map { $0.map(\.text) }, [["拾光簿"]])
        XCTAssertEqual(w.confirm(w.toConfirm[0], as: "拾光簿"), .confirmed("拾光簿"))
        XCTAssertEqual(w.dictionary(for: "拾光步"), ["拾光簿"])
    }

    /// Who did not see the HUD types 時光部 again. That is no new word.
    func testChangedBackByHandIsTakenBack() {
        let w = words(dictionary: ["拾光簿"])
        let swap = MyWords.Swap(heard: "時光部", written: "拾光簿")
        for _ in 0..<2 { w.noticed(old: "拾光簿在樓上", new: "時光部在樓上", swaps: [swap], app: chat) }
        XCTAssertEqual(w.prepare("時光部在樓上", localeId: "zh_TW", app: chat).text, "時光部在樓上")
        XCTAssertEqual(w.learned.pending, [])
        XCTAssertEqual(w.rows.map(\.text), ["拾光簿"])
        w.noticed(old: "拾光簿在樓上", new: "拾光步在樓上", swaps: [.init(heard: "時光布", written: "拾光簿")], app: chat)
        XCTAssertTrue(w.learned.pending.contains { $0.text == "拾光步" }, "a third spelling counts like any other")
    }

    func testChangedBackIn改這句() {
        let w = words(dictionary: ["拾光簿"])
        let swap = MyWords.Swap(heard: "時光部", written: "拾光簿")
        let plan = FixPlan.make(old: "拾光簿在樓上", new: "時光部在樓上", known: w.undoable([swap]))
        XCTAssertEqual(plan.items.map { $0.forget?.wrong }, ["時光部"])
        XCTAssertTrue(w.remember(plan.items, old: "拾光簿在樓上", new: "時光部在樓上", app: chat))
        XCTAssertEqual(w.corrections.items, [])
        XCTAssertEqual(w.prepare("時光部在樓上", localeId: "zh_TW", app: chat).text, "時光部在樓上")
    }

    func testRememberedIn改這句ItIsACorrectionAndAWord() {
        let w = words()
        let old = "物領的合約", new = "霧嶺的合約"
        XCTAssertTrue(w.remember(FixPlan.make(old: old, new: new, known: []).items, old: old, new: new, app: chat))
        XCTAssertEqual(w.rows.map(\.text), ["霧嶺"])
        XCTAssertEqual(w.rows[0].heard.map(\.wrong), ["物領"])
        XCTAssertEqual(w.learned.known.map(\.source), [.fixed])
        XCTAssertEqual(w.prepare("勿領的合約", localeId: "zh_TW", app: chat).text, "霧嶺的合約", "by sound too")
    }

    func testCapitalLettersAreNotAnnounced() {
        let w = words(dictionary: ["Nuvora"])
        XCTAssertEqual(w.prepare("nuvora 的登入頁", localeId: "zh_TW", app: chat).text, "Nuvora 的登入頁")
        XCTAssertEqual(w.prepare("nuvora 的登入頁", localeId: "zh_TW", app: chat).swaps, [])
    }
}
