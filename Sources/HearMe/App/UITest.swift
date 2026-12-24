import AppKit

/// Drives the real app (`--ui-test <dir>`): real windows, real key and mouse events sent to this process only,
/// and a PNG of each step. Works on a locked Mac. Needs CFFIXED_USER_HOME so it can never touch real data.
@MainActor
enum UITest {
    private static var failures = 0
    private static var dir = URL(fileURLWithPath: "/tmp")

    static func run(_ app: AppDelegate, to path: String) {
        dir = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        Task {
            await scenario(app)
            print(failures == 0 ? "ui-test: all passed" : "ui-test: \(failures) FAILED")
            if failures > 0 { exit(1) }     // terminate always reports success
            NSApp.terminate(nil)
        }
    }

    private static func check(_ what: String, _ ok: Bool) {
        if !ok { failures += 1 }
        print("\(ok ? "ok  " : "FAIL") \(what)")
    }

    private static func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }

    /// Poll instead of sleeping a fixed time.
    private static func until(_ seconds: Double = 2, _ done: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { if done() { return true }; await wait(0.02) }
        return done()
    }

    private static func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) async {
        TextInjector.postKey(code, flags: flags, pid: getpid())
        await wait(0.12)
    }

    private static func click(_ window: NSWindow, _ p: NSPoint) async {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                NSApp.postEvent(e, atStart: false)
            }
        }
        await wait(0.2)
    }

    /// A button of the HUD, found where it was really drawn. `name`: "action" or "close".
    private static func press(_ hud: HUDPanel, _ name: String) async {
        guard let f = hud.frames[name] else { return check("HUD has a button: \(name)", false) }
        await click(hud.panel, NSPoint(x: f.midX, y: hud.panel.frame.height - f.midY))
    }

    private static func shot(_ window: NSWindow, _ name: String) {
        guard let v = window.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
    }

    /// All the text the panel shows outside the editor.
    private static func hint(_ fix: FixPanelController) -> String {
        func labels(_ v: NSView) -> [String] { ((v as? NSTextField).map { [$0.stringValue] } ?? []) + v.subviews.flatMap(labels) }
        return fix.panel.contentView.map(labels)?.joined(separator: "\n") ?? ""
    }

    private static func entry(_ output: String, mode: DictationMode = .dictate) -> HistoryEntry {
        HistoryEntry(date: Date(), app: "test", mode: mode.rawValue, tone: "general", raw: output, output: output,
                     audioSeconds: 1, transcribeSeconds: 0, polishSeconds: 0)
    }

    private static func scenario(_ app: AppDelegate) async {
        let pipeline = app.pipeline!, hud = app.hud!, fix = app.fixPanel!, store = CorrectionStore.shared
        let clipboard = TextInjector.ClipboardSnapshot.take()
        defer { clipboard.restore() }
        let enter: CGKeyCode = 36, esc: CGKeyCode = 53, tab: CGKeyCode = 48, space: CGKeyCode = 49, e: CGKeyCode = 14, v: CGKeyCode = 9
        let sentence = "這個設定頁的界麵很清楚，但是按鈕太小。"
        let better = "這個設定頁的介面很清楚，但是按鈕太小。"
        func openEdited() async {
            pipeline.debugSet(state: .idle, finalText: "", volatileText: "")
            fix.open(sentence)
            fix.textView.string = better
            fix.textDidChange(Notification(name: NSText.didChangeNotification))
            _ = await until { !fix.plan.items.isEmpty }
        }
        await wait(0.5)
        if NSApp.keyWindow == nil {
            // On a locked screen no window can be key, and AppKit then drops ⌘ keys before the window sees them.
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { ev in
                guard NSApp.keyWindow == nil, ev.modifierFlags.contains(.command) else { return ev }
                return ev.window?.performKeyEquivalent(with: ev) == true ? nil : ev
            }
        }
        let locked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
        if ProcessInfo.processInfo.environment["UI_TEST_TRACE"] != nil {
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { ev in
                print("   key \(ev.keyCode) flags=\(ev.modifierFlags.rawValue) window=\(ev.windowNumber) key=\(NSApp.keyWindow?.windowNumber ?? -1) first=\(NSApp.keyWindow?.firstResponder.map { String(describing: type(of: $0)) } ?? "-")"); return ev
            }
        }

        // No history yet.
        app.fixHotkey.onPress?()
        check("no history: HUD says so", await until { hud.panel.isVisible } && !fix.isOpen)
        shot(hud.panel, "01-no-history")

        // The shortcut's registration.
        check("⌃⌥⌘E registered", !Settings.shared.fixHotkeyTaken)

        // Pasted → click 改這句 → fix one word → Enter.
        History.shared.append(entry(sentence))
        History.shared.append(entry("a command result", mode: .command))
        pipeline.debugSet(state: .done(sentence), finalText: "", volatileText: "")
        _ = await until { hud.panel.isVisible && hud.panel.alphaValue == 1 }
        await wait(0.2)
        shot(hud.panel, "02-pasted")
        check("HUD takes clicks while it has a button", !hud.panel.ignoresMouseEvents)
        check("HUD does not take the keyboard", !hud.panel.isKeyWindow)
        await click(hud.panel, NSPoint(x: 120, y: hud.panel.frame.height / 2))
        check("click beside the button puts the HUD away", await until { !hud.panel.isVisible } && !fix.isOpen)
        pipeline.debugSet(state: .done(sentence), finalText: "", volatileText: "")
        _ = await until { hud.panel.isVisible && hud.panel.alphaValue == 1 }
        await wait(0.2)
        await press(hud, "action")
        check("first click on 改這句 opens the panel", await until { fix.isOpen })
        if locked { print("skip panel has the keyboard: the screen is locked") } else { check("panel has the keyboard", fix.panel.isKeyWindow) }
        check("HUD is gone", await until { !hud.panel.isVisible })
        check("Hear Me did not become the active app", !NSApp.isActive)
        check("shows the pasted sentence, not the command", fix.textView.string == sentence)
        check("cursor at the end", fix.textView.selectedRange().location == (sentence as NSString).length)
        shot(fix.panel, "03-panel-open")
        await key(enter)
        check("Enter without a change keeps the panel", fix.isOpen)

        // Composing with an input method: Enter and Esc are not ours.
        fix.textView.setMarkedText("ㄐㄧㄝˋ", selectedRange: NSRange(location: 4, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        let kept = !fix.textView(fix.textView, doCommandBy: #selector(NSResponder.insertNewline(_:)))
            && !fix.textView(fix.textView, doCommandBy: #selector(NSResponder.cancelOperation(_:)))
        check("Enter/Esc while composing are left to the input method", kept && fix.isOpen)
        check("composing: says what Enter does, buttons off", hint(fix).contains("選好字後按 Enter") && !fix.copyButton.isEnabled && !fix.rememberButton.isEnabled)
        shot(fix.panel, "03b-composing")
        app.hotkeyPressedForTest()
        check("dictation is refused while composing", fix.isOpen && !pipeline.isListening)
        fix.textView.insertText("", replacementRange: NSRange(location: NSNotFound, length: 0))
        check("composing given up: back to the first hint", await until { hint(fix).contains("直接改上面的錯字") } && fix.textView.string == sentence)

        fix.textView.string = better
        fix.textDidChange(Notification(name: NSText.didChangeNotification))
        check("preview offers 界麵→介面", await until { fix.plan.items.map(\.right) == ["介面"] })
        shot(fix.panel, "04-panel-edited")
        app.hotkeyPressedForTest()
        check("dictation is refused while editing", fix.isOpen && !pipeline.isListening)
        shot(fix.panel, "05-dictation-refused")
        await key(tab)
        check("Tab moves to the checkbox", fix.checks.first != nil && fix.panel.firstResponder === fix.checks.first)
        await key(tab, .maskShift)
        check("⇧Tab moves back to the text", fix.panel.firstResponder === fix.textView)
        await key(enter)
        check("Enter remembers and closes", await until { !fix.isOpen } && store.items.map { $0.wrong + $0.right } == ["界麵介面"])
        _ = await until { hud.panel.isVisible }
        await wait(0.2)
        shot(hud.panel, "06-remembered")
        check("a new sentence is fixed", store.apply("這個界麵很漂亮").0 == "這個介面很漂亮")

        // Remembered but not copied: opened again, the first fix is in place.
        app.fixHotkey.onPress?()
        check("reopened after 記住: the fix is in the sentence", await until { fix.isOpen } && fix.textView.string == better)
        await key(esc)

        // Shortcut, undo a lesson, checkbox with the keyboard.
        History.shared.append(entry(better))
        await key(e, [.maskControl, .maskAlternate, .maskCommand])
        if !fix.isOpen { print("note posting ⌃⌥⌘E to this process only does not reach Carbon; calling the handler"); app.fixHotkey.onPress?() }
        check("shortcut opens the panel", await until { fix.isOpen } && fix.textView.string == better)
        fix.textView.string = sentence
        fix.textDidChange(Notification(name: NSText.didChangeNotification))
        check("undoing it offers to forget", await until { fix.plan.items.first?.forget != nil })
        shot(fix.panel, "07-forget")
        await key(tab); await key(space)
        check("Space unticks (\(String(describing: fix.checks.first?.state.rawValue)) \(fix.copyButton.title) \(type(of: fix.panel.firstResponder!))); only 複製整句 is left", fix.checks.first?.state == .off && fix.rememberButton.isHidden && fix.copyButton.title == "複製整句")
        await key(space); await key(enter)
        check("forgotten", await until { !fix.isOpen } && store.items.isEmpty)

        // Esc and clicking elsewhere.
        app.fixHotkey.onPress?()
        _ = await until { fix.isOpen }
        await key(esc)
        check("Esc closes", !fix.isOpen)
        for (steps, name) in [(1, "a checkbox"), (2, "a button")] {
            await openEdited()
            for _ in 0..<steps { await key(tab) }
            await key(esc)
            check("Esc closes with the focus on \(name)", !fix.isOpen && store.items.isEmpty)
        }
        await openEdited()
        await key(tab, .maskShift)      // backwards from the text: 關閉
        await key(enter)
        check("Enter on 關閉 closes without remembering", !fix.isOpen && store.items.isEmpty)
        await openEdited()
        await key(tab); await key(tab)
        check("two Tabs reach 記住並複製整句", fix.panel.firstResponder === fix.copyButton)
        await key(enter)
        check("Enter on 記住並複製整句 also copies", !fix.isOpen && store.items.count == 1 && NSPasteboard.general.string(forType: .string) == better)
        store.items.forEach { store.remove(id: $0.id) }

        // Never pasted: there is no old sentence to select.
        pipeline.debugSet(state: .idle, finalText: "", volatileText: "")
        pipeline.unpastedText = sentence
        pipeline.fixedCopy = nil
        fix.open(sentence, origin: .unpasted)
        shot(fix.panel, "09-unpasted")
        check("unpasted: the hint says it goes to the clipboard", hint(fix).contains("還沒貼上"))
        fix.textView.string = better
        fix.textDidChange(Notification(name: NSText.didChangeNotification))
        _ = await until { !fix.plan.items.isEmpty }
        await key(enter)
        _ = await until { hud.panel.isVisible }
        if case .notice(let n) = pipeline.state { check("unpasted: \(n.detail)", n.detail.hasPrefix("先點一下要輸入的位置")) } else { check("unpasted: notice", false) }
        await wait(0.2)
        shot(hud.panel, "10-unpasted-copied")

        // A second mistake noticed after that: go on from the fixed sentence and copy again.
        app.fixHotkey.onPress?()
        _ = await until { fix.isOpen }
        check("reopened: the first fix is still there", fix.textView.string == better)
        check("reopened: does not claim it was or was not pasted", hint(fix).contains("改好會放進剪貼簿") && !hint(fix).contains("貼上"))
        shot(fix.panel, "14-reopened")
        let best = better.replacingOccurrences(of: "太小", with: "太大")
        fix.textView.string = best
        fix.textDidChange(Notification(name: NSText.didChangeNotification))
        await key(enter)
        check("reopened: Enter copies both fixes", !fix.isOpen && NSPasteboard.general.string(forType: .string) == best)
        store.items.forEach { store.remove(id: $0.id) }

        // Everyday sound-alikes are not remembered.
        fix.open("他說下週會到。")
        fix.textView.string = "她說下週會到。"
        fix.textDidChange(Notification(name: NSText.didChangeNotification))
        check("他→她 is only copied", await until { hint(fix).contains("記了會誤改別的句子") } && fix.rememberButton.isHidden && fix.copyButton.title == "複製整句")
        shot(fix.panel, "15-sound-alike")
        await key(enter)
        check("他→她 taught nothing", !fix.isOpen && store.items.isEmpty && NSPasteboard.general.string(forType: .string) == "她說下週會到。")

        // The dictation key with nothing changed: the panel gives way.
        app.fixHotkey.onPress?()
        _ = await until { fix.isOpen }
        app.hotkeyPressedForTest()
        check("dictation closes an untouched panel", !fix.isOpen)
        pipeline.cancel()
        await wait(0.3)
        app.fixHotkey.onPress?()
        _ = await until { fix.isOpen }
        fix.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        check("losing the keyboard closes an untouched panel", !fix.isOpen)
        app.fixHotkey.onPress?()
        _ = await until { fix.isOpen }
        fix.textView.string = "改到一半"
        fix.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        check("a changed panel stays", fix.isOpen)
        fix.textView.string = Array(repeating: better, count: 12).joined()
        fix.textDidChange(Notification(name: NSText.didChangeNotification))
        await wait(0.3)
        shot(fix.panel, "08-long-text")
        check("long text scrolls inside the panel", fix.panel.frame.height < 330)
        fix.textView.string = better + "好"
        fix.textDidChange(Notification(name: NSText.didChangeNotification))
        await key(0, .maskCommand); await key(7, .maskCommand)
        check("⌘A ⌘X empties the text", fix.textView.string.isEmpty)
        await key(6, .maskCommand)
        check("⌘Z brings it back: \(fix.textView.string.count)", fix.textView.string == better + "好")
        await key(enter, .maskCommand)
        check("⌘Enter copies the sentence", await until { !fix.isOpen } && NSPasteboard.general.string(forType: .string) == better + "好")

        // Pasting: a window that takes ⌘V, one that does not, and a late ⌘V.
        let window = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let field = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        window.contentView = field
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(field)
        TextInjector.leaveOnClipboard("舊的剪貼簿")
        var outcome = await TextInjector.paste("第一句", restoreClipboard: true, pid: getpid())
        check("paste into a text field: \(outcome.rawValue)", outcome == .pasted && field.string == "第一句")
        check("clipboard restored", await until { NSPasteboard.general.string(forType: .string) == "舊的剪貼簿" })
        window.makeFirstResponder(nil)
        var late = false
        outcome = await TextInjector.paste("第二句", restoreClipboard: true, pid: getpid()) { late = true }
        check("nothing takes the text: \(outcome.rawValue)", outcome == .notRead && field.string == "第一句")
        window.makeFirstResponder(field)
        await key(v, .maskCommand)
        check("the user's own ⌘V works and is noticed", await until { late } && field.string.contains("第二句"))
        window.makeFirstResponder(nil)
        _ = await TextInjector.paste("第三句", restoreClipboard: true, pid: getpid())
        TextInjector.settle()
        check("unpasted text stays on the clipboard", NSPasteboard.general.string(forType: .string) == "第三句")

        // Not pasted, HUD put away: the panel must know whether the user pasted it themselves after that.
        History.shared.append(entry("第四句的界麵"))
        for pastedByHand in [false, true] {
            window.makeFirstResponder(nil)
            pipeline.show(await pipeline.deliver("第四句的界麵", pid: getpid()), of: "第四句的界麵")
            _ = await until { hud.panel.isVisible && hud.panel.alphaValue == 1 }
            await wait(0.2)
            await click(hud.panel, NSPoint(x: 120, y: hud.panel.frame.height / 2))
            check("not pasted: a click puts the HUD away", await until { !hud.panel.isVisible })
            if pastedByHand {
                window.makeKeyAndOrderFront(nil)
                window.makeFirstResponder(field)
                await key(v, .maskCommand)
                check("the user pastes it after that", await until { field.string.contains("第四句的界麵") })
            }
            app.fixHotkey.onPress?()
            _ = await until { fix.isOpen }
            check("panel \(pastedByHand ? "does not say" : "says") 還沒貼上", hint(fix).contains("還沒貼上") != pastedByHand)
            shot(fix.panel, pastedByHand ? "12-pasted-by-hand" : "11-hud-dismissed")
            if !pastedByHand {
                await key(v, .maskCommand)
                check("⌘V inside the panel is not the user's paste", fix.textView.string == "第四句的界麵第四句的界麵" && pipeline.unpastedText != nil)
            }
            fix.close()
        }
        window.orderOut(nil)

        // The wrong word is deleted and the right one not typed yet.
        await openEdited()
        fix.textView.string = "這個設定頁的很清楚，但是按鈕太小。"
        fix.textDidChange(Notification(name: NSText.didChangeNotification))
        check("after deleting a word the hint says to go on typing", await until { hint(fix).contains("接著打對的字") })
        shot(fix.panel, "13-deleted")
        fix.close()

        await hudScenario(app)
        await promptScenario(app)
        await answerScenario(app, locked: locked)

        // The exported file.
        let report = Diagnostics.report(summary: AppDelegate.systemSummary(.shared))
        check("export has events and no dictated text", report.contains("fix-open") && !report.contains("設定頁") && !report.contains("介面") && !report.contains("第一句") && !report.contains("undefined"))
    }

    /// Q1154: the HUD can always be put away, stays off the text field, and says what the model is doing.
    private static func hudScenario(_ app: AppDelegate) async {
        let pipeline = app.pipeline!, hud = app.hud!
        func shown() async -> Bool { let ok = await until { hud.panel.isVisible && hud.panel.alphaValue == 1 }; await wait(0.2); return ok }
        func gone() async -> Bool { await until { !hud.panel.isVisible } }

        for (name, notice) in [("nothing-heard", HUDNotice.nothingHeard), ("preparing", .modelPreparing), ("no-microphone", .startFailed(CaptureError.noInputDevice))] {
            pipeline.debugSet(state: .error(notice), finalText: "", volatileText: "")
            check("\(name): shown", await shown())
            shot(hud.panel, "40-\(name)")
            await press(hud, "close")
            let closed = await gone()
            check("\(name): × puts it away", closed && pipeline.state == .idle)
        }

        // Listening: clicks go to the app under it, and it can be cancelled and taken back.
        pipeline.debugSet(state: .listening(mode: .dictate), finalText: "會議改到", volatileText: "星期五")
        check("listening: shown", await shown())
        shot(hud.panel, "41-listening")
        check("listening: clicks pass through, no close button without the pointer", hud.panel.ignoresMouseEvents)
        check("listening: the menu bar form is \(Int(hud.panel.frame.height)) high", hud.panel.frame.height <= 61)
        print("note Esc tap installed: \(app.escape.isInstalled), can cancel: \(app.escape.canCancel)")
        app.escape.onCancel?()      // a locked screen hides all keys from taps, so the key itself is not tested here
        check("cancelled: says so and offers to paste", await until { pipeline.state == .notice(.cancelled("會議改到星期五")) } && pipeline.undo != nil)
        _ = await shown()
        shot(hud.panel, "42-cancelled")
        check("the Esc tap is gone after listening", await until { !app.escape.isInstalled })
        app.escape.onDismiss?()
        let away = await gone()
        check("Esc puts a message away", away && pipeline.state == .idle && pipeline.undo != nil)
        check("idle: Esc is not watched", !app.escape.isInstalled && !app.escape.isWatching)

        // A card right after the small form is measured as a card (review 1, A1).
        for (name, fake) in [("flat", UIRender.flatScreen), ("notch", UIRender.notchScreen)] {
            hud.fakeScreen = fake
            hud.fakeReading = CaretLocator.Reading()
            for (what, result) in [("not-pasted", PipelineState.notPasted("字", noPermission: false)), ("no-permission", .notPasted("字", noPermission: true)),
                                   ("preparing", .error(.modelPreparingAfterSpeaking)), ("no-microphone", .error(.startFailed(CaptureError.noInputDevice)))] {
                pipeline.debugSet(state: result, finalText: "", volatileText: "")
                _ = await shown()
                let alone = hud.panel.frame
                pipeline.debugSet(state: .idle, finalText: "", volatileText: "")
                _ = await gone()
                pipeline.debugSet(state: .polishing, finalText: "一二三", volatileText: "")
                _ = await shown()
                pipeline.debugSet(state: result, finalText: "一二三", volatileText: "")
                _ = await until { hud.panel.frame == alone }
                check("\(name) \(what) after polishing is whole: \(Int(hud.panel.frame.height))", hud.panel.frame == alone && alone.height > 50)
                if what == "not-pasted" { shot(hud.panel, "44-\(name)-after-polishing") }
                pipeline.debugSet(state: .idle, finalText: "", volatileText: "")
                _ = await gone()
            }
        }

        // A pointer that was left at the top does not keep the HUD there; one that moves does (review 1, A2).
        hud.fakeScreen = UIRender.flatScreen
        var at = NSPoint(x: 960, y: 1065)
        hud.pointer = { at }
        pipeline.debugSet(state: .listening(mode: .dictate), finalText: "一二三", volatileText: "")
        _ = await shown()
        await wait(0.6)
        check("listening: a resting pointer does not take the clicks", !hud.isHovered && hud.panel.ignoresMouseEvents)
        at.x += 10
        check("listening: a pointer that comes gets the close button", await until { !hud.panel.ignoresMouseEvents })
        await wait(0.1)
        shot(hud.panel, "45-close-while-listening")
        pipeline.debugSet(state: .idle, finalText: "", volatileText: "")
        _ = await gone()
        at = NSPoint(x: 960, y: 1030)
        pipeline.notify(.nothingHeard)
        _ = await shown()
        check("a resting pointer does not keep a message", !hud.isHovered && hud.panel.frame.contains(at))
        let left = await until(5) { !hud.panel.isVisible }
        check("a 3-second message goes by itself", left)
        hud.pointer = { NSEvent.mouseLocation }

        // A command stays in one place from start to end (review 2).
        hud.fakeScreen = UIRender.flatScreen
        hud.fakeReading = CaretLocator.Reading()
        pipeline.debugSet(state: .listening(mode: .command), finalText: "", volatileText: "", mode: .command)
        _ = await shown()
        let first = hud.panel.frame
        pipeline.debugSet(state: .listening(mode: .command), finalText: "改短一點", volatileText: "", mode: .command)
        await wait(0.2)
        let second = hud.panel.frame
        pipeline.debugSet(state: .polishing, finalText: "改短一點", volatileText: "", mode: .command)
        await wait(0.3)
        shot(hud.panel, "46-command-polishing")
        check("a command does not jump: \(first)", first == second && hud.panel.frame == first)
        pipeline.debugSet(state: .idle, finalText: "", volatileText: "")
        _ = await gone()

        // The caret under the middle of the top edge: the card goes elsewhere.
        let screen = UIRender.flatScreen, field = NSRect(x: 500, y: 930, width: 900, height: 60)
        hud.fakeScreen = screen
        hud.fakeReading = CaretLocator.Reading(element: field)
        pipeline.debugSet(state: .error(.modelPreparing), finalText: "", volatileText: "")
        _ = await shown()
        check("a field at the top is not covered: \(hud.place.frame)", !hud.place.frame.intersects(field))
        pipeline.dismissResult()
        _ = await gone()
        hud.fakeScreen = UIRender.notchScreen
        hud.fakeReading = CaretLocator.Reading()
        pipeline.debugSet(state: .error(.modelPreparing), finalText: "", volatileText: "")
        _ = await shown()
        check("with a notch the card hangs from it: \(hud.place.frame)", hud.place.look == .notch && hud.place.neck != nil)
        shot(hud.panel, "43-notch-preparing")
        await press(hud, "close")
        check("with a notch: × puts it away", await gone())
        (hud.fakeScreen, hud.fakeReading) = (nil, nil)

        // An edit while macOS downloads the model: said before the microphone opens; later: it is ready.
        Polisher.pretend = .unavailable(.modelNotReady)
        app.commandPressedForTest()
        check("edit while the model is downloaded: says so, no microphone", await until { pipeline.state == .error(.modelPreparing) || pipeline.state == .notice(.modelPreparing) } && !pipeline.isListening)
        check("and waits for it", app.modelWatch.isWaiting)
        pipeline.dismissResult()
        _ = await gone()
        Polisher.pretend = .unavailable(.appleIntelligenceNotEnabled)
        app.modelWatch.check()
        check("switched off: stops waiting", !app.modelWatch.isWaiting)
        Polisher.pretend = nil
    }

    private static func promptScenario(_ app: AppDelegate) async {
        let pipeline = app.pipeline!, hud = app.hud!, fix = app.fixPanel!, settings = Settings.shared
        let draft = PromptDraft(lines: [
            PromptLine(text: "加一個 cache。", section: .goal), PromptLine(text: "每次打開頁面都重新抓資料，所以很慢。", section: .context),
            PromptLine(text: "不要加新的套件。", section: .constraint), PromptLine(text: "跑一下 npm run build。", section: .verify),
        ])
        let text = draft.text(oneLine: true)

        // The one-time note after the update, with the way back.
        settings.pretendUpdatedForTest()
        check("after the update Terminal uses the prompt tone", settings.tone(forBundleId: "com.apple.Terminal") == .aiPrompt && !settings.promptNews.isEmpty)
        pipeline.debugSet(state: .done(text), finalText: "", volatileText: "", report: pipeline.makeReport(draft))
        _ = await until { hud.panel.isVisible && hud.panel.alphaValue == 1 }
        await wait(0.3)
        shot(hud.panel, "20-prompt-news")
        await press(hud, "action")
        check("改回原來的方式 puts every app back", await until { settings.tone(forBundleId: "com.apple.Terminal") == .verbatim } && settings.tone(forBundleId: "dev.herdr.app") == settings.defaultTone)
        if case .notice(let n) = pipeline.state { check("says so: \(n.title)", n.title == "改回更新前的方式了") } else { check("says so", false) }
        await wait(0.3)
        shot(hud.panel, "21-prompt-reverted")
        check("the note is not shown again", !pipeline.makeReport(draft).isNews)
        settings.appTones = Settings.defaultAppTones

        // Sections on the HUD, and moving a sentence to another section.
        History.shared.append(entry(text))
        pipeline.debugSet(state: .done(text), finalText: "", volatileText: "", report: pipeline.makeReport(draft))
        _ = await until { hud.panel.isVisible && hud.panel.alphaValue == 1 }
        await wait(0.3)
        shot(hud.panel, "22-prompt-sections")
        await press(hud, "action")
        check("改這句 opens with the pasted text", await until { fix.isOpen } && fix.textView.string == text)
        fix.textView.string = text.replacingOccurrences(of: "限制：", with: "背景：")
        fix.textDidChange(Notification(name: NSText.didChangeNotification))
        check("changing a title teaches nothing", await until { hint(fix).contains("只改標題不會記住") } && fix.plan.items.isEmpty)
        shot(fix.panel, "23-prompt-title-changed")
        fix.close()
        var e = entry("Add a cache."); e.translated = true
        History.shared.append(e)
        app.fixHotkey.onPress?()
        _ = await until { fix.isOpen }
        fix.textView.string = "Add the cache."
        fix.textDidChange(Notification(name: NSText.didChangeNotification))
        check("a translation teaches nothing", await until { hint(fix).contains("這是翻譯") } && fix.plan.items.isEmpty)
        fix.close()
    }

    private static func answerScenario(_ app: AppDelegate, locked: Bool) async {
        let panel = app.answerPanel, esc: CGKeyCode = 53, enter: CGKeyCode = 36, c: CGKeyCode = 8
        let q = Question(selected: "TypeError: undefined", text: "這個錯誤是什麼意思", app: "test")
        let words = "這個錯誤表示程式對空的資料呼叫了 map。"
        var calls = 0
        panel.answer = { _ in calls += 1; try await Task.sleep(nanoseconds: 400_000_000); if calls == 1 { throw Explainer.Failure.noAnswer }; return words }
        let before = History.shared.recent(1).first?.id
        panel.open(q, takeKeyboard: true)
        check("a question opens the window at once", panel.isOpen && panel.phase == .loading && !panel.actionButton.isEnabled)
        check("Hear Me is still not the active app", !NSApp.isActive)
        shot(panel.panel, "30-answer-loading")
        check("no answer: offers another try", await until { panel.phase == .failed(.noAnswer) } && panel.actionButton.title == "再試一次" && panel.caution.isHidden)
        shot(panel.panel, "31-answer-failed")
        await click(panel.panel, panel.actionButton.convert(NSPoint(x: 20, y: 12), to: nil))
        check("再試一次 answers", await until { panel.phase == .answered(words) } && !panel.caution.isHidden)
        shot(panel.panel, "32-answer")
        let saved = History.shared.recent(1).first
        check("the answer is in the history, the selection is not", saved?.id != before && saved?.output == words && saved?.raw == q.text)
        await click(panel.panel, panel.actionButton.convert(NSPoint(x: 20, y: 12), to: nil))
        check("複製回答 copies the answer only", NSPasteboard.general.string(forType: .string) == words && panel.actionButton.title == "已複製" && panel.isOpen)
        TextInjector.leaveOnClipboard("別的")
        if locked { panel.panel.makeFirstResponder(panel.textView) }
        await key(c, .maskCommand)
        check("⌘C without a selection copies everything", NSPasteboard.general.string(forType: .string) == words)
        TextInjector.leaveOnClipboard("別的")
        await key(enter)
        check("Enter copies too", NSPasteboard.general.string(forType: .string) == words)
        await key(esc)
        check("Esc closes", !panel.isOpen)

        let code = "const sum = items.reduce((a, b) => a + b.price, 0)"
        let asked = calls
        panel.open(Question(selected: "const total = 0", text: "把 total 改名叫 sum", app: "test", rewritten: code), takeKeyboard: true)
        check("changed code is shown at once and not asked again", panel.phase == .answered(code) && calls == asked && panel.heading.stringValue == "改好的內容" && panel.caution.stringValue.hasPrefix("原文還沒有動"))
        shot(panel.panel, "34-answer-rewritten")
        TextInjector.leaveOnClipboard("別的")
        await click(panel.panel, panel.actionButton.convert(NSPoint(x: 20, y: 12), to: nil))
        check("複製改好的內容 copies and stays open", NSPasteboard.general.string(forType: .string) == code && panel.isOpen)
        await key(esc)

        // 換掉原文, on a real text field in this process.
        let field = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 80))
        let window = KeyPanel(contentRect: field.frame, styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = field
        field.allowsUndo = true
        let onReplace = panel.onReplace
        var pressed: [Question] = []
        panel.onReplace = { pressed.append($0) }
        func edit(_ selected: String, app id: String = "test") -> Question { Question(selected: selected, text: "改短一點", app: id, rewritten: "改好的") }
        func reset(select: NSRange) { field.string = "前面。原本的句子。後面。"; window.makeKeyAndOrderFront(nil); window.makeFirstResponder(field); field.setSelectedRange(select) }
        let there = NSRange(location: 3, length: 6)

        reset(select: there)
        panel.open(edit("原本的句子。"), takeKeyboard: true)
        await wait(0.3)
        check("an edit only opens the window; the text is untouched", panel.isOpen && field.string == "前面。原本的句子。後面。" && pressed.isEmpty)
        shot(panel.panel, "35-answer-rewritten-text")
        await key(esc)
        check("Esc: the text stays", !panel.isOpen && pressed.isEmpty)
        panel.open(edit("原本的句子。"), takeKeyboard: true)
        if locked { panel.panel.makeFirstResponder(panel.textView) }
        await key(enter)
        check("Enter closes the window and asks for the replacement once", !panel.isOpen && pressed.count == 1)
        TextInjector.leaveOnClipboard("我的剪貼簿")
        reset(select: there)
        await app.pipeline.replaceSelection(edit("原本的句子。"), pid: getpid())
        check("換掉原文 replaces only the selection: \(field.string)", field.string == "前面。改好的後面。" && app.pipeline.report.replaced)
        check("and the clipboard comes back", await until { NSPasteboard.general.string(forType: .string) == "我的剪貼簿" })
        await key(6, .maskCommand)
        check("⌘Z brings the original back", field.string == "前面。原本的句子。後面。")
        app.pipeline.dismissResult()
        let lines = NSRange(location: 0, length: 5)
        field.string = "第一行。\n第二行。"; field.setSelectedRange(lines); window.makeFirstResponder(field)
        await app.pipeline.replaceSelection(Question(selected: "第一行。\n", text: "改一下", app: "test", rewritten: Explainer.fit("改好了。", to: "第一行。\n")), pid: getpid())
        check("a whole line keeps its line break", field.string == "改好了。\n第二行。")
        app.pipeline.dismissResult()
        reset(select: NSRange(location: 0, length: 3))
        await app.pipeline.replaceSelection(edit("原本的句子。"), pid: getpid())
        check("something else is selected by now: nothing is replaced, the result is on the clipboard",
              app.pipeline.state == .notice(Pipeline.selectionChanged) && field.string == "前面。原本的句子。後面。" && NSPasteboard.general.string(forType: .string) == "改好的")
        app.pipeline.dismissResult()
        panel.open(edit("原本的句子。"), takeKeyboard: true)
        await click(panel.panel, panel.replaceButton.convert(NSPoint(x: 20, y: 12), to: nil))
        check("換掉原文 works with the mouse", !panel.isOpen && pressed.count == 2)
        panel.open(edit("原本的句子。", app: "com.apple.Terminal"), takeKeyboard: true)
        check("in a terminal there is only copying", panel.replaceButton.isHidden && !panel.actionButton.isHidden)
        shot(panel.panel, "36-answer-rewritten-terminal")
        TextInjector.leaveOnClipboard("別的")
        await key(enter)
        check("and Enter copies", NSPasteboard.general.string(forType: .string) == "改好的" && pressed.count == 2)
        await key(esc)
        panel.onReplace = onReplace
        window.orderOut(nil)

        panel.answer = { _ in try await Task.sleep(nanoseconds: 300_000_000); return Array(repeating: words, count: 60).joined(separator: "\n") }
        panel.open(q, takeKeyboard: false)
        check("does not take the keyboard from someone typing", !panel.panel.isKeyWindow && panel.escLabel.isHidden)
        _ = await until { panel.phase != .loading }
        check("nor when the answer arrives", !panel.panel.isKeyWindow)
        check("a long answer scrolls", panel.panel.frame.height < 520)
        shot(panel.panel, "33-answer-long")
        app.hotkeyPressedForTest()
        check("a new dictation closes it", !panel.isOpen)
        app.pipeline.cancel()
        panel.open(q, takeKeyboard: true)
        panel.close()
        await wait(0.5)
        check("closed while thinking: stays closed", !panel.isOpen && panel.phase == .loading)
    }
}
