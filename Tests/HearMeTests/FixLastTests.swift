import XCTest
@testable import HearMe

/// Q1068: one fixed sentence must teach a pair that works in other sentences and breaks none.
final class FixLastTests: XCTestCase {
    private func learned(_ old: String, _ new: String) -> [String] {
        TextDiff.replacements(old: old, new: new).map { "\($0.wrong)→\($0.right)" }
    }

    func testLearnsWholeWords() {
        XCTAssertEqual(learned("這個設定頁的界麵很清楚，但是按鈕太小。", "這個設定頁的介面很清楚，但是按鈕太小。"), ["界麵→介面"])
        XCTAssertEqual(learned("請把按鈕放在畫面上麵。", "請把按鈕放在畫面上面。"), ["上麵→上面"])
        XCTAssertEqual(learned("把遊標移到第二行再存檔。", "把游標移到第二行再存檔。"), ["遊標→游標"])
        XCTAssertEqual(learned("它說以貼上。", "它說已貼上。"), ["以貼上→已貼上"])
        XCTAssertEqual(learned("請打開登入業。", "請打開登入頁。"), ["登入業→登入頁"])
        XCTAssertEqual(learned("把 Irannote 打開", "把 IronNote 打開"), ["Irannote→IronNote"])
        XCTAssertEqual(learned("打開 iron note 看看", "打開 IronNote 看看"), ["iron note→IronNote"])
        // A 的 the tokenizer glued on is not part of the word.
        XCTAssertEqual(learned("請打開登入業，看一下界麵上麵的遊標，然後按確認紐。", "請打開登入頁，看一下介面上面的游標，然後按確認鈕。"),
                       ["登入業→登入頁", "界麵→介面", "上麵→上面", "遊標→游標", "確認紐→確認鈕"])
    }

    /// 他/她, 在/再…: both are right somewhere, so fixing one sentence must not change the next one.
    func testSoundAlikeEverydayCharactersAreNotLearned() {
        for (old, new, from, to) in [
            ("他說下週會到。", "她說下週會到。", "他", "她"), ("我們明天在討論。", "我們明天再討論。", "在", "再"),
            ("請把檔案寄給他。", "請把檔案寄給她。", "他", "她"), ("那裡還沒決定。", "哪裡還沒決定。", "那", "哪"),
            ("跑的很快。", "跑得很快。", "的", "得"), ("我帶了眼鏡。", "我戴了眼鏡。", "帶", "戴"), ("他有來了。", "他又來了。", "有", "又"),
        ] as [(String, String, Character, Character)] {
            XCTAssertEqual(learned(old, new), [])
            let plan = FixPlan.make(old: old, new: new, known: [])
            XCTAssertEqual(plan, .contextual(.init(from: from, to: to)))
            XCTAssertTrue(plan.canSubmit)
        }
        // A real mistake in the same sentence is still learned.
        XCTAssertEqual(learned("他說這個界麵很清楚。", "她說這個介面很清楚。"), ["界麵→介面"])
        // One learned by an older version can still be undone.
        let known = [Correction(wrong: "他說", right: "她說")]
        XCTAssertNotNil(FixPlan.make(old: "她說下週會到。", new: "他說下週會到。", known: known).items.first?.forget)
    }

    /// Whatever was learned from a sentence has to fix that very sentence.
    func testLearnedPairFixesItsOwnSentence() {
        for (old, new) in [
            ("這個設定頁的界麵很清楚，但是按鈕太小。", "這個設定頁的介面很清楚，但是按鈕太小。"),
            ("把遊標移到第二行再存檔。", "把游標移到第二行再存檔。"),
            ("它說以貼上。", "它說已貼上。"),
            ("把訓練記錄繪出給教練", "把訓練記錄匯出給教練"),
            ("請幫我約陳怡君明天開會", "請幫我約陳宜均明天開會"),
            ("這個功能要重新不屬", "這個功能要重新部署"),
            ("請打開登入業，再看遊標跟界麵", "請打開登入頁，再看游標跟介面"),
        ] {
            let cs = TextDiff.replacements(old: old, new: new).map { Correction(wrong: $0.wrong, right: $0.right) }
            XCTAssertEqual(CorrectionRules.apply(old, corrections: cs).0, new, "\(cs.map { $0.wrong + "→" + $0.right })")
        }
    }

    func testApplyNeverCutsAWord() {
        let cs = [("界麵", "介面"), ("上麵", "上面"), ("現在遊", "現在游"), ("以貼上", "已貼上"), ("登入業", "登入頁")].map { Correction(wrong: $0.0, right: $0.1) }
        for (text, want) in [
            ("這個界麵很漂亮", "這個介面很漂亮"), ("新的界麵設計", "新的介面設計"), ("桌子上麵有書", "桌子上面有書"),
            ("晚上麵包店關門", "晚上麵包店關門"), ("早上麵店沒開", "早上麵店沒開"), ("我現在遊戲打到一半", "我現在遊戲打到一半"),
            ("畫面顯示以貼上", "畫面顯示已貼上"), ("這樣就可以貼上了", "這樣就可以貼上了"), ("所以貼上之後", "所以貼上之後"),
            ("登入業務系統", "登入業務系統"), ("回到登入業再試", "回到登入頁再試"),
        ] { XCTAssertEqual(CorrectionRules.apply(text, corrections: cs).0, want) }
    }

    /// Corrections run on the transcript and again on the polished text.
    func testApplyTwiceIsHarmless() {
        let cs = [Correction(wrong: "登入", right: "登入頁"), Correction(wrong: "Iron", right: "IronNote")]
        let once = CorrectionRules.apply("打開登入，再開 Iron", corrections: cs).0
        XCTAssertEqual(once, "打開登入頁，再開 IronNote")
        XCTAssertEqual(CorrectionRules.apply(once, corrections: cs).0, once)
    }

    func testPlanCases() {
        let old = "請打開登入業，謝謝"
        func plan(_ new: String, _ known: [Correction] = []) -> FixPlan { .make(old: old, new: new, known: known) }
        XCTAssertEqual(plan(old), .unchanged)
        XCTAssertEqual(plan("  "), .empty)
        XCTAssertEqual(plan("請打開登入業"), .onlyInsertDelete)
        XCTAssertEqual(plan("請打開登入業。謝謝"), .onlyPunctuation)
        XCTAssertEqual(FixPlan.make(old: "a b", new: "a c", known: []), .tooShort("b"))
        XCTAssertEqual(plan(String(repeating: "長", count: 601)), .tooLong)
        XCTAssertEqual(plan("請打開登入頁，謝謝").items.map(\.wrong), ["登入業"])
        XCTAssertFalse(plan("").canSubmit)
    }

    func testUndoingAWrongLessonForgetsIt() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hearme-fix-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = CorrectionStore(url: url)
        store.learn(wrong: "登入業", right: "登入頁")
        let plan = FixPlan.make(old: "請打開登入頁。", new: "請打開登入業。", known: store.items)
        XCTAssertNotNil(plan.items.first?.forget)
        store.commit(plan.items)
        XCTAssertTrue(store.items.isEmpty)
    }

    func testTooManyChanges() {
        let old = "蘋果，香蕉，西瓜，芒果，葡萄，鳳梨"
        let new = "汽車，飛機，輪船，火車，單車，公車"
        XCTAssertEqual(FixPlan.make(old: old, new: new, known: []), .tooMany)
    }
}
