import XCTest
@testable import HearMe

final class EditInPlaceTests: XCTestCase {
    private let chat = "com.example.chat"
    private func store() -> LearnedStore { LearnedStore(url: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")) }
    private func apply(_ s: LearnedStore, _ text: String) -> String { LearnedRules.apply(text, words: s.known, app: "com.example.other").text }

    /// What the first notice promises: changed the same way twice, and from then on it is written that way.
    func testTheSameChangeTwiceIsEnoughWhateverTheSentenceIsAbout() {
        let s = store()
        for _ in 0..<2 { s.edited(old: "南野社的合約", new: "嵐野社的合約", app: chat) }
        XCTAssertEqual(apply(s, "聽說南野社下午想過來看一下"), "聽說嵐野社下午想過來看一下")
        XCTAssertEqual(apply(s, "聽說難野社下午想過來看一下"), "聽說難野社下午想過來看一下", "another near sound still needs a reason")
    }

    func testTwoDifferentMishearingsAreNotTheSameChangeTwice() {
        let s = store()
        s.edited(old: "南野社的合約", new: "嵐野社的合約", app: chat)
        s.edited(old: "藍野社的合約", new: "嵐野社的合約", app: chat)
        XCTAssertEqual(s.known.map(\.text), ["嵐野社"])
        XCTAssertEqual(apply(s, "聽說南野社下午想過來看一下"), "聽說南野社下午想過來看一下")
    }

    /// 改回 takes the promise back, and it does not count up from where it was.
    func testTakenBackItHasToBeChangedTwiceAgain() {
        let s = store()
        for _ in 0..<2 { s.edited(old: "南野社的合約", new: "嵐野社的合約", app: chat) }
        s.takenBack(heard: "南野社", written: "嵐野社")
        XCTAssertEqual(apply(s, "聽說南野社下午想過來看一下"), "聽說南野社下午想過來看一下")
        s.edited(old: "南野社的合約", new: "嵐野社的合約", app: chat)
        XCTAssertEqual(apply(s, "聽說南野社下午想過來看一下"), "聽說南野社下午想過來看一下")
    }

    /// 示範 is a word of its own. Changed twice, it still needs the sentence.
    func testAnOrdinaryWordStillNeedsTheSentence() {
        let s = store()
        for _ in 0..<2 { s.edited(old: "交給示範處理合約", new: "交給事範處理合約", app: chat) }
        XCTAssertEqual(apply(s, "老師先示範一次給大家看"), "老師先示範一次給大家看")
    }

    /// Files from before have no such list.
    func testOldFilesAreStillRead() throws {
        let w = try JSONDecoder().decode(LearnedWord.self, from: Data(#"{"id":"7747A22E-5ABA-44EC-A38B-E00EEC1E5A76","text":"嵐野社","source":"edited","count":2,"days":1,"used":0,"apps":{},"near":{},"keep":[]}"#.utf8))
        XCTAssertNil(w.corrected)
    }

    /// The name is at the front and the rest of the sentence is the same.
    func testANameChangedInsideALongerSentence() {
        for rest in ["那邊的合約明天要寄。", "的合約明天要寄。", "明天要來開會。"] {
            for start in ["", "寄給"] {
                let old = start + "晴川社" + rest, new = start + "青川舍" + rest
                XCTAssertEqual(Words.learnable(old: old, new: new).map(\.word), ["青川舍"], "\(new): \(TextDiff.replacements(old: old, new: new).map { $0.wrong + ">" + $0.right })")
            }
        }
    }
}
