import AVFoundation
import XCTest
@testable import HearMe

final class HUDPlacementTests: XCTestCase {
    private let notch = ScreenMetrics(frame: NSRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: NSRect(x: 0, y: 80, width: 1512, height: 869),
                                      safeTop: 32, leftWidth: 663.5, rightWidth: 663.5)
    private let flat = ScreenMetrics(frame: NSRect(x: 0, y: 0, width: 1920, height: 1080), visibleFrame: NSRect(x: 0, y: 0, width: 1920, height: 1050), scale: 1)
    private func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect { NSRect(x: x, y: y, width: w, height: h) }
    private let topCaret = NSRect(x: 600, y: 880, width: 400, height: 60)

    func testNotchFrames() {
        XCTAssertEqual(HUDPlacement.make(.collapsed(lines: 1), on: notch).frame, rect(619.5, 921, 273, 61))
        let sides = HUDPlacement.make(.collapsed(lines: 1), on: notch, avoid: topCaret)
        XCTAssertEqual(sides.frame, rect(619.5, 950, 273, 32))
        XCTAssertEqual(sides.layout, .besideNotch)
        XCTAssertEqual(HUDPlacement.make(.strip(wide: false), on: notch).frame, rect(596, 909, 320, 40))
        let card = HUDPlacement.make(.card(height: 100), on: notch, avoid: rect(400, 100, 700, 120))
        XCTAssertEqual(card.frame, rect(566, 849, 380, 100))
        XCTAssertEqual(card.neck, rect(663.5, 949, 185, 33))
        XCTAssertEqual(card.look, .notch)
    }

    func testACardLeavesTheAddressBarFree() {
        let p = HUDPlacement.make(.card(height: 100), on: notch, avoid: topCaret)
        XCTAssertEqual(p.frame, rect(566, 96, 380, 100))
        XCTAssertEqual(p.look, .flat)
        XCTAssertNil(p.neck)
    }

    func testWithoutANotch() {
        XCTAssertEqual(HUDPlacement.make(.collapsed(lines: 1), on: flat).frame, rect(810, 1052, 300, 26))
        XCTAssertEqual(HUDPlacement.make(.card(height: 100), on: flat).frame, rect(770, 944, 380, 100))
        XCTAssertEqual(HUDPlacement.make(.card(height: 900), on: flat).frame.height, 240)
        let two = HUDPlacement.make(.collapsed(lines: 2), on: flat)
        XCTAssertEqual(two.frame, rect(810, 998, 300, 46))
        let kept = HUDPlacement.make(.collapsed(lines: 2), on: flat, avoid: rect(700, 1000, 500, 40))
        XCTAssertEqual(kept.frame, rect(810, 1052, 300, 26), "the second line goes, the field stays free")
        XCTAssertEqual(kept.lines, 1)
    }

    func testUnlikelyNotchesAreNone() {
        for change: (inout ScreenMetrics) -> Void in [{ $0.leftWidth = nil }, { $0.rightWidth = nil }, { $0.leftWidth = 0 }, { $0.safeTop = 0 },
                                                      { $0.leftWidth = 100 }, { $0.leftWidth = 840 }] {
            var s = notch
            change(&s)
            XCTAssertNil(s.notch)
            XCTAssertEqual(HUDPlacement.make(.strip(wide: false), on: s).look, .flat)
        }
    }

    func testTheNotchNeedNotBeInTheMiddle() {
        var s = notch
        (s.leftWidth, s.rightWidth) = (20, 1307)
        XCTAssertEqual(HUDPlacement.make(.card(height: 100), on: s).frame.minX, 8)
    }

    func testCrowdedMenuBar() {
        let full = MenuBarSpace(menusEnd: 640, itemsStart: nil)
        let row = HUDPlacement.make(.collapsed(lines: 1), on: notch, menuBar: full)
        XCTAssertEqual(row.frame, rect(619.5, 921, 273, 28))
        XCTAssertEqual(row.neck?.height, 33)
        XCTAssertEqual(HUDPlacement.make(.collapsed(lines: 1), on: notch, avoid: topCaret, menuBar: full).layout, .besideNotch)
        let items = MenuBarSpace(menusEnd: nil, itemsStart: 1115)
        XCTAssertEqual(HUDPlacement.make(.collapsed(lines: 1), on: flat, menuBar: items).frame, rect(810, 1018, 300, 26))
        XCTAssertEqual(HUDPlacement.make(.collapsed(lines: 1), on: flat, avoid: rect(700, 1010, 500, 30), menuBar: items).frame.minY, 1052)
        XCTAssertEqual(HUDPlacement.make(.collapsed(lines: 1), on: flat, menuBar: MenuBarSpace(menusEnd: 802, itemsStart: 1118)).frame.minY, 1052, "8 points are enough")
        XCTAssertEqual(HUDPlacement.make(.strip(wide: false), on: flat, menuBar: items).frame, HUDPlacement.make(.strip(wide: false), on: flat).frame, "a card never covers the menu bar")
    }

    func testFullScreen() {
        var s = flat, n = notch
        (s.menuBarShown, n.menuBarShown) = (false, false)
        XCTAssertEqual(HUDPlacement.make(.collapsed(lines: 1), on: s).frame, rect(810, 1048, 300, 26))
        XCTAssertEqual(HUDPlacement.make(.collapsed(lines: 1), on: s, avoid: rect(700, 1030, 500, 40)).frame, rect(810, 16, 300, 26))
        XCTAssertEqual(HUDPlacement.make(.card(height: 100), on: s).frame.maxY, 1074)
        XCTAssertEqual(HUDPlacement.make(.collapsed(lines: 1), on: n).frame, rect(619.5, 922, 273, 60))
        XCTAssertEqual(HUDPlacement.make(.collapsed(lines: 1), on: n, menuBar: MenuBarSpace(menusEnd: 900)).layout, .aroundNotch)
        s.menuBarShown = true
        s.visibleFrame = s.frame
        XCTAssertEqual(HUDPlacement.make(.collapsed(lines: 1), on: s).frame.maxY, 1074, "a menu bar that hides itself")
    }

    func testAScreenLeftOfAndBelowTheMainOne() {
        let s = ScreenMetrics(frame: rect(-1920, -300, 1920, 1080), visibleFrame: rect(-1920, -300, 1920, 1055), scale: 1)
        XCTAssertEqual(HUDPlacement.make(.card(height: 100), on: s).frame, rect(-1150, 649, 380, 100))
    }

    func testCocoaCoordinates() {
        XCTAssertEqual(HUDPlacement.cocoa(CGRect(x: 10, y: 20, width: 30, height: 40), mainHeight: 1080), rect(10, 1020, 30, 40))
        XCTAssertEqual(HUDPlacement.cocoa(CGRect(x: 10, y: -500, width: 30, height: 40), mainHeight: 1080), rect(10, 1540, 30, 40), "a display above")
        XCTAssertEqual(HUDPlacement.cocoa(CGRect(x: -900, y: 0, width: 30, height: 40), mainHeight: 1080).minX, -900, "a display on the left")
    }

    func testWhatIsKeptFree() {
        let caret = rect(300, 500, 2, 18)
        XCTAssertEqual(HUDPlacement.avoidZone(element: rect(100, 1000, 400, 30), caret: caret), rect(88, 988, 424, 54), "an address bar")
        XCTAssertEqual(HUDPlacement.avoidZone(element: rect(100, 100, 800, 700), caret: caret), rect(100, 452, 800, 114), "an editor: the line with the caret")
        XCTAssertEqual(HUDPlacement.avoidZone(element: rect(100, 100, 800, 150), caret: nil), rect(88, 88, 824, 174))
        XCTAssertNil(HUDPlacement.avoidZone(element: rect(100, 100, 800, 700), caret: nil))
        XCTAssertNil(HUDPlacement.avoidZone(element: nil, caret: nil))
    }

    func testTheOtherWindowsStayAboveTheField() {
        let v = rect(0, 80, 1512, 869), size = NSSize(width: 480, height: 150)
        XCTAssertEqual(HUDPlacement.panelOrigin(size: size, room: 0, visible: v, avoid: nil), NSPoint(x: 516, y: 136))
        XCTAssertEqual(HUDPlacement.panelOrigin(size: size, room: 0, visible: v, avoid: rect(400, 100, 700, 100)), NSPoint(x: 516, y: 212))
        XCTAssertEqual(HUDPlacement.panelOrigin(size: size, room: 0, visible: v, avoid: rect(400, 350, 700, 100)).y, 136)
        XCTAssertEqual(HUDPlacement.panelOrigin(size: size, room: 360, visible: v, avoid: rect(400, 350, 700, 100)).y, 462, "a window that will grow")
        XCTAssertEqual(HUDPlacement.panelOrigin(size: size, room: 360, visible: v, avoid: rect(400, 350, 700, 300)).y, 136, "no room above")
    }

    func testMenuBarProbe() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        func item(_ layer: Int, _ r: CGRect, owner: String = "Window Server", pid: pid_t = 1) -> MenuBarProbe.Item { .init(layer: layer, owner: owner, pid: pid, bounds: r) }
        let bar = item(24, CGRect(x: 0, y: 0, width: 1920, height: 30))
        XCTAssertTrue(MenuBarProbe.isShown([bar], on: screen))
        XCTAssertFalse(MenuBarProbe.isShown([], on: screen))
        XCTAssertFalse(MenuBarProbe.isShown([bar], on: CGRect(x: 1920, y: 0, width: 1280, height: 800)), "only on the other display")
        XCTAssertTrue(MenuBarProbe.isShown(nil, on: screen))
        let items = [item(25, CGRect(x: 1500, y: 0, width: 30, height: 30)), item(25, CGRect(x: 1400, y: 0, width: 30, height: 30), pid: 7),
                     item(25, CGRect(x: 700, y: 0, width: 500, height: 30)), item(25, CGRect(x: 900, y: 500, width: 100, height: 20))]
        XCTAssertEqual(MenuBarProbe.itemsStart(items, on: screen, barHeight: 30, excluding: 7), 1500)
        XCTAssertNil(MenuBarProbe.itemsStart(nil, on: screen, barHeight: 30))
    }
}

final class EscapeTests: XCTestCase {
    func testOnlyTheEscThatCancelsIsTaken() {
        var f = EscapeFilter()
        func down(_ code: Int64 = 53, again: Bool = false) -> [Bool] { let r = f.handle(down: true, keyCode: code, isRepeat: again); return [r.swallow, r.cancel] }
        XCTAssertEqual(down(), [false, false], "idle: Esc belongs to the app in front")
        f.active = true
        XCTAssertEqual(down(0), [false, false], "other keys go on")
        XCTAssertFalse(f.handle(down: true, keyCode: 53, isRepeat: false, forceQuit: true).swallow, "⌥⌘Esc is macOS's")
        XCTAssertEqual(down(again: true), [false, false], "held since before the dictation")
        XCTAssertEqual(down(), [true, true])
        f.active = false
        XCTAssertFalse(f.isDone)
        XCTAssertEqual(down(again: true), [true, false], "still the same press")
        XCTAssertTrue(f.handle(down: false, keyCode: 53, isRepeat: false).swallow)
        XCTAssertTrue(f.isDone)
        XCTAssertEqual(down(), [false, false], "the next Esc is the app's again")
    }

    @MainActor private func pipeline() -> Pipeline { Pipeline(settings: Settings(defaults: UserDefaults(suiteName: "hearme-test-\(UUID().uuidString)")!)) }

    @MainActor func testEscIsOursOnlyWhileItCanCancel() {
        let p = pipeline()
        for (state, can) in [(.idle, false), (.listening(mode: .dictate), true), (.polishing, true), (.done("x"), false), (.error(.nothingHeard), false),
                             (.notPasted("x", noPermission: false), false), (.notice(.commandCancelled), false)] as [(PipelineState, Bool)] {
            p.debugSet(state: state, finalText: "", volatileText: "")
            XCTAssertEqual(p.canCancel, can, "\(state)")
        }
    }

    @MainActor func testCancelCanBeTakenBack() {
        let p = pipeline()
        p.debugSet(state: .listening(mode: .dictate), finalText: "會議改到", volatileText: "星期五")
        p.cancelByUser()
        XCTAssertEqual(p.state, .notice(.cancelled("會議改到星期五")))
        XCTAssertEqual(p.undo?.text, "會議改到星期五")
        XCTAssertEqual(HUDAction.of(p), .pasteAnyway)
        p.dismissResult()
        XCTAssertNotNil(p.undo, "the menu still has it after the card is gone")
        p.pasteAnyway()
        XCTAssertEqual(p.state, .polishing)
        XCTAssertNil(p.undo)
        p.cancel()
        p.pasteAnyway()
        XCTAssertEqual(p.state, .idle, "only once")

        p.debugSet(state: .listening(mode: .dictate), finalText: "", volatileText: " ")
        p.cancelByUser()
        XCTAssertEqual(p.state, .idle, "nothing was said: nothing to say")
        p.debugSet(state: .polishing, finalText: "翻成英文", volatileText: "", mode: .command)
        p.cancelByUser()
        XCTAssertEqual(p.state, .notice(.commandCancelled))
        XCTAssertNil(p.undo)
    }
}

final class ModelWatchTests: XCTestCase {
    @MainActor func testSaysOnceWhenTheModelIsReady() {
        let defaults = UserDefaults(suiteName: "hearme-test-\(UUID().uuidString)")!
        var status = ModelWatch.Status.preparing, here = false, told = 0
        func watch() -> ModelWatch { ModelWatch(defaults: defaults, status: { status }, canTell: { here }, tell: { told += 1 }) }
        var w = watch()
        w.resume()
        XCTAssertFalse(w.isWaiting)
        w.wait()
        w = watch()     // the app was restarted
        w.resume()
        XCTAssertTrue(w.isWaiting)
        status = .ready
        w.check()
        XCTAssertEqual(told, 0, "nobody is there")
        here = true
        w.check(); w.check()
        XCTAssertEqual(told, 1)
        XCTAssertFalse(w.isWaiting)
        w.wait()
        status = .unavailable
        w.check()
        XCTAssertFalse(w.isWaiting, "switched off: stop waiting")
        XCTAssertEqual(told, 1)
    }

    @MainActor func testWhatIsSaidWhileTheModelIsDownloaded() {
        defer { (Polisher.pretend, ModelLanguages.pretend) = (nil, nil) }
        ModelLanguages.pretend = ("zh-Hant-TW", "zh-TW")
        Polisher.pretend = .unavailable(.modelNotReady)
        XCTAssertEqual(Polisher.editFailure(DictationError.startTimeout), .modelPreparingAfterSpeaking)
        XCTAssertEqual(Polisher.editFailure(Explainer.Failure.tooLong), .selectionTooLong)
        let p = Pipeline(settings: Settings(defaults: UserDefaults(suiteName: "hearme-test-\(UUID().uuidString)")!))
        var waits = 0
        p.onModelPreparing = { waits += 1 }
        XCTAssertEqual(p.makeReport(.notPolished).note, "貼的是你說的原話。" + ModelLanguages.Status.same.advice)
        XCTAssertEqual(p.makeReport(.notPolished), PasteReport(), "once is enough")
        XCTAssertEqual(waits, 1)
        Polisher.pretend = .unavailable(.appleIntelligenceNotEnabled)
        XCTAssertEqual(Polisher.editFailure(DictationError.startTimeout).title, "Apple Intelligence 沒有打開")
        XCTAssertEqual(Polisher.editFailure(DictationError.startTimeout).action, .openModelSettings)
        Polisher.pretend = .available
        XCTAssertEqual(Polisher.editFailure(DictationError.startTimeout), .editFailed)
    }

    func testLoudnessIsMeasured() {
        let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
        func level(_ amplitude: Float) -> Float {
            let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1600)!
            b.frameLength = 1600
            for i in 0..<1600 { b.floatChannelData![0][i] = amplitude * sin(Float(i) * 0.3) }
            return AudioCapture.level(of: b)
        }
        XCTAssertEqual(level(0), 0)
        XCTAssertLessThan(level(0.003), 0.05)
        XCTAssertGreaterThan(level(0.1), 0.5)
        XCTAssertEqual(level(1), 1)
    }
}
