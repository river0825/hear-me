import XCTest
@testable import HearMe

/// Only the piece that was pasted may be read again. The stand-in writes down every stretch it is asked for.
@MainActor
final class PasteWatchTests: XCTestCase {
    private final class Field: @unchecked Sendable {
        var text: String, caret: Int, isSecure = false, tellsLength = true, givesStretch = true
        private(set) var read: [String] = []
        init(_ text: String) { (self.text, caret) = (text, text.utf16.count) }

        func type(_ s: String, over old: String) {
            let r = (text as NSString).range(of: old)
            text = (text as NSString).replacingCharacters(in: r, with: s)
            caret = r.location + s.utf16.count
        }
        func typeAtEnd(_ s: String) { text += s; caret = text.utf16.count }

        var field: PasteField {
            PasteField(selection: { CFRange(location: self.caret, length: 0) },
                       text: { _ in XCTFail("this one may read all of the field"); return nil },
                       select: { _ in XCTFail("looking must not select"); return .refused },
                       length: { self.tellsLength ? self.text.utf16.count : nil },
                       exactly: { r in
                           guard self.givesStretch, r.location + r.length <= self.text.utf16.count else { return nil }
                           let s = (self.text as NSString).substring(with: NSRange(location: r.location, length: r.length))
                           self.read.append(s)
                           return s
                       },
                       isSecure: { self.isSecure })
        }
    }
    private let pasted = "寄給霍宇真看一下"

    private func look(_ f: Field) async -> PieceLook? { await PieceLook.begin(pasted, in: { f.field }) }

    func testANameOfTheSameLengthIsSeen() async {
        let f = Field("前面的字。" + pasted)
        let l = await look(f)
        f.type("霍雨蓁", over: "霍宇真")
        let answer = await l?.again()
        XCTAssertEqual(answer, .text("寄給霍雨蓁看一下"))
    }

    func testWhatTheUserGoesOnWritingIsNotRead() async {
        let f = Field(pasted)
        let l = await look(f)
        f.typeAtEnd("，密語是藍色小馬")
        var answer = await l?.again()
        XCTAssertEqual(answer, .text(pasted))
        f.type("霍雨蓁", over: "霍宇真")
        answer = await l?.again()
        XCTAssertEqual(answer, .text("寄給霍雨蓁看一下"), "and a name that is corrected later is still seen")
        XCTAssertTrue(f.read.allSatisfy { $0.count == pasted.count && !$0.contains("密") }, "\(f.read)")
    }

    func testAfterWordsWereTakenOutNothingIsRead() async {
        let f = Field(pasted + "藍色小馬")
        f.caret = pasted.utf16.count
        let l = await look(f)
        let before = f.read.count
        f.type("", over: "看一下")
        var answer = await l?.again()
        XCTAssertEqual(answer, .notNow)
        f.typeAtEnd("白色的")      // as long as before, and the stretch now ends in other text
        answer = await l?.again()
        XCTAssertEqual(answer, .notNow)
        XCTAssertEqual(f.read.count, before)
    }

    /// An input method makes the field longer and shorter until the characters are chosen.
    func testWhileANameIsBeingTypedNothingIsRead() async {
        let f = Field(pasted)
        let l = await look(f)
        let before = f.read.count
        f.type("", over: "宇真")
        var answer = await l?.again()
        XCTAssertEqual(answer, .notNow)
        XCTAssertEqual(f.read.count, before)
        f.text = "寄給霍雨蓁看一下"
        f.caret = 5
        answer = await l?.again()
        XCTAssertEqual(answer, .text("寄給霍雨蓁看一下"))
    }

    func testFieldsThatAreNotRead() async {
        let secure = Field(pasted), mute = Field(pasted), whole = Field(pasted), other = Field("別的字")
        secure.isSecure = true
        mute.tellsLength = false
        whole.givesStretch = false
        for f in [secure, mute, whole, other] {
            let l = await look(f)
            XCTAssertNil(l)
            XCTAssertEqual(f.read, [])
        }
        let later = Field(pasted)
        let l = await look(later)
        later.isSecure = true
        let answer = await l?.again()
        XCTAssertEqual(answer, .lost)
    }

    // MARK: how long

    private func watch(_ f: Field, _ w: PasteWatch, inFront: @escaping () -> Bool = { true }) -> () -> [String] {
        var edits: [String] = []
        w.step = 0.02
        w.start(pasted, isInFront: inFront, in: { f.field }) { edits.append($0) }
        return { edits }
    }
    private func wait(_ s: Double = 0.3) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

    func testReportedOnceWhenTheNextDictationBegins() async {
        let f = Field(pasted), w = PasteWatch()
        w.isSecure = { false }
        let edits = watch(f, w)
        await wait()
        f.type("霍雨蓁", over: "霍宇真")
        await wait()
        XCTAssertEqual(edits(), [])
        w.stop()
        await wait()
        XCTAssertEqual(edits(), ["寄給霍雨蓁看一下"])
        XCTAssertFalse(w.isWatching)
    }

    func testSwitchedOffNothingCounts() async {
        let f = Field(pasted), w = PasteWatch()
        w.isSecure = { false }
        let edits = watch(f, w)
        await wait()
        f.type("霍雨蓁", over: "霍宇真")
        await wait()
        w.drop()
        let n = f.read.count
        await wait()
        XCTAssertEqual(edits(), [])
        XCTAssertEqual(f.read.count, n)
    }

    /// The look may end in the same moment the switch goes off, before anybody has told the watcher.
    func testWhatWasSeenIsNotKeptOnceTheSwitchIsOff() async {
        for isOn in [true, false] {
            let s = Settings(defaults: UserDefaults(suiteName: "hearme-test-\(UUID().uuidString)")!)
            s.sawWordsNews()
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let words = MyWords(settings: s, corrections: CorrectionStore(url: dir.appendingPathComponent("c.json")), learned: LearnedStore(url: dir.appendingPathComponent("l.json")))
            let p = Pipeline(settings: s, words: words), text = "晴川社那邊的合約明天要寄。", f = Field(text)
            let v = Pasted.Version(tone: .general, base: text, text: text), field = f.field
            p.pasted = Pasted(raw: text, localeId: "zh_TW", bundleId: "com.example.chat", appName: nil, first: v, shown: v)
            (p.pastePid, p.pasteField) = (getpid(), { field })
            p.pasteWatch.isSecure = { false }
            p.pasteWatch.step = 0.02
            p.readBack()
            await wait()
            f.type("青川舍", over: "晴川社")
            await wait()
            s.readsBack = isOn
            p.pasteWatch.stop()
            await wait()
            XCTAssertEqual(words.learned.pending.map(\.text), isOn ? ["青川舍"] : [])
        }
    }

    func testAPasswordBoxOrAnotherAppEndsIt() async {
        let f = Field(pasted), w = PasteWatch(), g = Field(pasted), v = PasteWatch()
        var secure = false, inFront = true
        w.isSecure = { secure }
        v.isSecure = { false }
        _ = watch(f, w)
        _ = watch(g, v) { inFront }
        await wait()
        (secure, inFront) = (true, false)
        await wait()
        let n = (f.read.count, g.read.count)
        (secure, inFront) = (false, true)
        await wait()
        XCTAssertEqual(f.read.count, n.0)
        XCTAssertEqual(g.read.count, n.1)
        XCTAssertFalse(w.isWatching || v.isWatching)
    }
}
