import XCTest
@testable import HearMe

final class EditInPlaceTests: XCTestCase {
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
