import AppKit
import XCTest
@testable import HearMe

/// Q1156: what surrounds a change of the pasted text. The change itself, on a real field, is in `--ui-test`.
@MainActor
final class PipelineRedoTests: XCTestCase {
    private func pipeline(isPasted: Bool = true, shown: String = "明天開會") -> Pipeline {
        let p = Pipeline(settings: Settings(defaults: UserDefaults(suiteName: "hearme-test-\(UUID().uuidString)")!))
        let first = Pasted.Version(tone: .general, base: "明天開會", text: "明天開會")
        p.pasted = Pasted(raw: "明天開會", localeId: "zh_TW", bundleId: "a.b", appName: nil, first: first,
                          shown: .init(tone: .general, base: "明天開會", text: shown), isPasted: isPasted)
        p.redoProblem = { nil }
        return p
    }

    func testWhenTheChoicesAreOffered() {
        let p = pipeline()
        XCTAssertNil(p.redoBlock)
        p.debugSet(state: .listening(mode: .dictate), finalText: "", volatileText: "")
        XCTAssertEqual(p.redoBlock, .busy)
        p.debugSet(state: .idle, finalText: "", volatileText: "")
        p.redoProblem = { .modelPreparing }
        XCTAssertEqual(p.redoBlock, .model(.modelPreparing))
        p.pasted?.shown.text = "Meeting tomorrow"
        XCTAssertNil(p.redoBlock, "the way back needs no model")
        XCTAssertEqual(pipeline(isPasted: false).redoBlock, .notPasted)
        p.forgetPasted()
        XCTAssertEqual(p.redoBlock, .nothing)
    }

    func testButtonsOnTheHUD() {
        let p = pipeline()
        p.debugSet(state: .done("明天開會"), finalText: "", volatileText: "")
        XCTAssertTrue(HUDAction.canRedo(p))
        XCTAssertEqual(HUDAction.of(p), .fix)
        p.pasted?.shown.text = "Meeting tomorrow"
        XCTAssertEqual(HUDAction.of(p), .restore)
        p.redoProblem = { HUDNotice(.warning, title: "這台 Mac 不支援", seconds: 5) }
        XCTAssertFalse(HUDAction.canRedo(p), "a button that leads nowhere")
        p.redoProblem = { nil }
        p.debugSet(state: .done("明天開會"), finalText: "", volatileText: "", mode: .command)
        XCTAssertFalse(HUDAction.canRedo(p), "a command")
        p.debugSet(state: .notice(.redoFailed(.restore)), finalText: "", volatileText: "")
        XCTAssertTrue(HUDAction.canRedo(p))
        p.debugSet(state: .notice(.nothingHeard), finalText: "", volatileText: "")
        XCTAssertFalse(HUDAction.canRedo(p))
    }

    func testOnlyInputAfterThePasteCounts() {
        let p = pipeline()
        p.watchInput(in: nil)
        defer { p.forgetPasted() }
        p.userDidSomething(at: p.pastedAt - 1)
        XCTAssertFalse(p.isTouched)
        p.isMenuOpen = { true }
        p.userDidSomething(at: p.pastedAt + 1)
        XCTAssertFalse(p.isTouched, "keys in the menu are for the menu")
        p.isMenuOpen = { false }
        p.userDidSomething(at: p.pastedAt + 1)
        XCTAssertTrue(p.isTouched)
    }

    func testWithoutTheModelNothingStarts() {
        let p = pipeline()
        p.redoProblem = { .modelPreparing }
        p.redo(.language(.english))
        XCTAssertEqual(p.state, .notice(.modelPreparing))
        XCTAssertNil(p.redoing)
    }

    func testMenu() {
        let p = pipeline().pasted!
        func titles(_ m: NSMenu) -> [String] { m.items.filter { !$0.isSeparatorItem && !$0.isSectionHeader }.map(\.title) }
        let menu = RedoMenu.make(p, restoreOnly: false) { _ in }
        XCTAssertEqual(titles(menu), ["「明天開會」", "翻成英文"] + Tone.allCases.map(\.name))
        XCTAssertEqual(menu.items.filter { $0.state == .on }.map(\.title), [Tone.general.name])
        var changed = p
        changed.shown.text = "Meeting tomorrow"
        XCTAssertEqual(titles(RedoMenu.make(changed, restoreOnly: false) { _ in }).last, "還原成第一次貼上的")
        XCTAssertEqual(titles(RedoMenu.make(changed, restoreOnly: true) { _ in }), ["「Meeting tomorrow」", "還原成第一次貼上的"])
        changed.pastedByHand = true
        XCTAssertFalse(titles(RedoMenu.make(changed, restoreOnly: false) { _ in }).contains("還原成第一次貼上的"))
        var terminal = p
        terminal.bundleId = "com.apple.Terminal"
        XCTAssertEqual(RedoMenu.make(terminal, restoreOnly: false) { _ in }.items[0].subtitle, "終端機裡不能直接換，新的會放到剪貼簿")
    }

    func testWhichShortcutWasPressed() {
        let k = FixHotkey()
        var pressed: [String] = []
        (k.onPress, k.onRedo) = ({ pressed.append("fix") }, { pressed.append("redo") })
        k.pressed(1); k.pressed(2); k.pressed(3)
        XCTAssertEqual(pressed, ["fix", "redo"])
    }

    func testKeysTypedDuringTheChangeComeAfterItInOrder() {
        let hold = KeyHold()
        func key(_ code: CGKeyCode, down: Bool, mine: Bool = false) -> CGEvent {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
            if mine { e.setIntegerValueField(.eventSourceUserData, value: TextInjector.ownKeys) }
            return e
        }
        XCTAssertFalse(hold.keep(.keyUp, key(1, down: false)), "the end of an earlier press")
        XCTAssertFalse(hold.keep(.keyDown, key(9, down: true, mine: true)), "our own ⌘V")
        XCTAssertFalse(hold.isInterrupted)
        XCTAssertTrue(hold.keep(.keyDown, key(2, down: true)))
        XCTAssertTrue(hold.keep(.keyUp, key(2, down: false)))
        XCTAssertTrue(hold.keep(.keyDown, key(3, down: true)))
        XCTAssertTrue(hold.isInterrupted)
        var after: [Int64] = []
        hold.end { after.append($0.getIntegerValueField(.keyboardEventKeycode)) }
        XCTAssertEqual(after, [2, 2, 3])
        XCTAssertFalse(hold.isInterrupted)
    }

    func testTheSameLineOfTheHistoryChanges() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hearme-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        let h = History(url: url)
        let all = ["一", "二", "三"].map { HistoryEntry(date: Date(), app: nil, mode: "dictate", tone: "general", raw: $0, output: $0, audioSeconds: 1, transcribeSeconds: 0, polishSeconds: 0) }
        all.forEach { h.append($0) }
        h.update(all[1].id) { $0.output = "很長很長的第二句" }
        XCTAssertEqual(h.recent(5).map(\.output).sorted(), ["一", "三", "很長很長的第二句"].sorted())
        h.update(all[1].id) { $0.output = "短" }
        XCTAssertEqual(h.recent(5).map(\.output).sorted(), ["一", "三", "短"].sorted())
        XCTAssertEqual(h.recent(5).map(\.raw).sorted(), ["一", "三", "二"].sorted())
    }

    func testWhatIsSaidAboutTheLanguages() {
        let known: Set<String> = ["zh-Hant", "en-Latn"]
        func status(_ mac: String?, _ siri: String?) -> ModelLanguages.Status { ModelLanguages.status(mac, siri, supported: known, supportIsKnown: true) }
        XCTAssertEqual(status("zh-Hant-TW", "en-US"), .differ(.init(mac: "繁體中文", siri: "英文")))
        XCTAssertEqual(status("zh-Hant-TW", "zh-TW"), .same)
        XCTAssertEqual(status("zh-Hant-TW", nil), .unknown)
        guard case .unsupported = status("th-TH", "en-US") else { return XCTFail("the model never comes") }
        for s in [status("zh-Hant-TW", "en-US"), .unknown, .same] {
            XCTAssertFalse(s.advice.contains("不用做什麼"))
            XCTAssertFalse(ModelLanguages.spoken(s.advice).contains("→"), "an arrow cannot be read out")
        }
    }

    func testWording() {
        let english = RedoChoice.language(.english)
        XCTAssertEqual(HUDNotice.redoFailed(english).title, "這次沒翻成英文")
        XCTAssertEqual(HUDNotice.redoFailed(.tone(.formal)).title, "這次沒換成正式")
        XCTAssertEqual(HUDNotice.redoSame(.tone(.formal)).detail, "「正式」的版本和現在一樣。")
        XCTAssertEqual(HUDNotice.redoOnClipboard(english, name: "英文", .moved).title, "沒換掉，英文版在剪貼簿")
        XCTAssertEqual(HUDNotice.redoOnClipboard(.restore, name: "", .moved).title, "沒還原，第一次的文字在剪貼簿")
        XCTAssertEqual(HUDNotice.redoOnClipboard(english, name: "英文", .noPermission).action, .openPermission)
        XCTAssertFalse(HUDNotice.redoOnClipboard(english, name: "英文", .unsure).detail.contains("動過"))
        XCTAssertFalse(ModelLanguages.spoken("到「系統設定 → Apple Intelligence 與 Siri」打開它，再問一次。").contains("→"))
    }

    // MARK: selecting the pasted text

    /// A field in an app that answers when it likes.
    private final class FakeField: @unchecked Sendable {
        let lock = NSLock(), content = "前面。明天開會" as NSString
        var range = CFRange(location: 7, length: 0), selections = 0
        var effectAfter = 0.0, readTakes = 0.0, answer = PasteField.Answer.done
        private let app = DispatchQueue(label: "app")

        var now: CFRange { lock.withLock { range } }
        var field: PasteField {
            PasteField(selection: { self.now },
                       text: { r in Thread.sleep(forTimeInterval: self.readTakes); return self.content.substring(with: NSRange(location: r.location, length: r.length)) },
                       select: { r in
                           guard self.answer != .refused else { return .refused }
                           if r.length > 0 { self.lock.withLock { self.selections += 1 } }
                           self.app.async { Thread.sleep(forTimeInterval: self.effectAfter); self.lock.withLock { self.range = r } }
                           return self.answer
                       })
        }
    }

    private func select(_ f: FakeField, _ text: String = "明天開會") async -> PasteField.Result { await PasteField.select(text, in: { f.field }) }

    func testSelectsOnlyThePastedText() async {
        let f = FakeField()
        let r = await select(f)
        XCTAssertEqual(r, .selected)
        XCTAssertEqual([f.now.location, f.now.length], [3, 4])
        let other = FakeField(), no = await select(other, "後天開會")
        XCTAssertEqual(no, .no(matches: false))
        XCTAssertEqual(other.selections, 0)
        let locked = FakeField()
        locked.answer = .refused
        let refused = await select(locked)
        XCTAssertEqual(refused, .no(matches: true))
    }

    func testASelectionThatComesLateIsWaitedFor() async {
        let f = FakeField()
        f.effectAfter = 0.4
        let r = await select(f)
        XCTAssertEqual(r, .selected)
    }

    func testTakingBackIsDoneOnlyWhenNothingIsSelected() async {
        for (delay, answer, done) in [(0, PasteField.Answer.done, true), (0.05, .done, true), (0.3, .unclear, true), (1, .done, false), (0, .refused, false)] {
            let f = FakeField()
            f.range = CFRange(location: 3, length: 4)
            (f.effectAfter, f.answer) = (delay, answer)
            let r = await PasteField.unselect("明天開會", in: { f.field })
            XCTAssertEqual(r, done, "\(delay)")
            if done { XCTAssertEqual([f.now.location, f.now.length], [7, 0], "\(delay)") }
        }
        let other = FakeField()
        other.range = CFRange(location: 0, length: 2)
        let r = await PasteField.unselect("明天開會", in: { other.field })
        XCTAssertFalse(r)
        XCTAssertEqual(other.now.length, 2, "a selection of the user's stays")
    }

    func testAfterGivingUpNothingStaysSelected() async {
        for answer in [PasteField.Answer.done, .unclear] {
            let late = FakeField()
            (late.effectAfter, late.answer) = (0.9, answer)
            let r = await select(late)
            XCTAssertEqual(r, .unclear)
            XCTAssertEqual([late.now.location, late.now.length], [7, 0], "at once: the user's keys go on now")
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            XCTAssertEqual([late.now.location, late.now.length], [7, 0])
        }
        let slow = FakeField()
        slow.readTakes = 1
        let r = await select(slow)
        XCTAssertEqual(r, .no(matches: false))
        XCTAssertEqual(slow.selections, 0, "too late: it is not even tried")
    }
}
