import AppKit

/// The user's words with real windows, keys and clicks: 改回, looking again at the pasted text, and the window.
extension UITest {
    static func wordsScenario(_ app: AppDelegate) async {
        await wordsInTheText(app)
        await wordsNews(app)
        await wordsWindow(app)
    }

    /// What Accessibility would say about `field`. Asked off the main thread, like the real one.
    private static func access(_ field: NSTextView, isSecure: Bool = false) -> @Sendable () -> PasteField? {
        func onMain<T>(_ body: @MainActor () -> T) -> T { DispatchQueue.main.sync { MainActor.assumeIsolated(body) } }
        var f = PasteField(
            selection: { onMain { let r = field.accessibilitySelectedTextRange(); return CFRange(location: r.location, length: r.length) } },
            text: { r in onMain { field.accessibilityString(for: NSRange(location: r.location, length: r.length)) } },
            select: { r in onMain { field.setAccessibilitySelectedTextRange(NSRange(location: r.location, length: r.length)) }; return .done })
        f.length = { onMain { (field.string as NSString).length } }
        f.exactly = { r in onMain { field.accessibilityString(for: NSRange(location: r.location, length: r.length)) } }
        f.isSecure = { isSecure }
        let real = f
        return { real }
    }

    private static func wordsInTheText(_ app: AppDelegate) async {
        let pipeline = app.pipeline!, hud = app.hud!, words = pipeline.words, settings = Settings.shared
        let before = "前面的字。"
        let field = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 80))
        let window = KeyPanel(contentRect: field.frame, styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = field
        var menus: [NSMenu] = []
        let open = app.openRedoMenu
        app.openRedoMenu = { menu, _ in menus.append(menu) }
        pipeline.pastePid = getpid()
        pipeline.redoProblem = { nil }
        pipeline.pasteField = access(field)
        pipeline.pasteWatch.step = 0.1
        // A locked screen has a password field of its own, and then nothing is read.
        print("note secure input is \(pipeline.pasteWatch.isSecure() ? "on" : "off")")
        let isSecure = pipeline.pasteWatch.isSecure
        pipeline.pasteWatch.isSecure = { false }
        settings.sawWordsNews()
        defer {
            pipeline.pasteWatch.isSecure = isSecure
            app.openRedoMenu = open
            pipeline.pasteField = nil
            pipeline.pastePid = nil
            pipeline.pasteWatch.step = PasteWatch.every
            window.orderOut(nil)
        }

        let all = [("時光部", "拾光簿"), ("清盤計畫", "青磐計畫"), ("密等件", "冪等鍵"), ("New Vora", "Nuvora"), ("物領", "霧嶺"), ("燈和書屋", "燈河書屋")]
        _ = words.add(all.map(\.1).joined(separator: "、"))
        check("the words are there: \(words.rows.count)", all.allSatisfy { w in words.rows.contains { $0.text == w.1 } })

        func reset(_ swaps: [(String, String)], app id: String = "com.apple.TextEdit") async {
            let text = swaps.map(\.1).joined(separator: "和") + "明天要用。"
            pipeline.debugSet(state: .idle, finalText: "", volatileText: "")
            field.string = before + text
            window.makeKeyAndOrderFront(nil); window.makeFirstResponder(field)
            field.setSelectedRange(NSRange(location: (field.string as NSString).length, length: 0))
            let e = entry(text), v = Pasted.Version(tone: .general, base: text, text: text)
            History.shared.append(e)
            var r = PasteReport()
            r.showsWords = true
            pipeline.pasted = Pasted(raw: text, localeId: "zh_TW", bundleId: id, appName: nil, first: v, shown: v, historyId: e.id,
                                     words: MyWords.merged(swaps.filter { $0.0 != $0.1 }.map { .init(heard: $0.0, written: $0.1) }, []).map { WordLine(swap: $0) },
                                     said: swaps.map(\.0).joined(separator: "和") + "明天要用")
            pipeline.watchInput(in: NSRunningApplication.current)
            pipeline.debugSet(state: .done(text), finalText: "", volatileText: "", report: r)
            _ = await until { hud.panel.isVisible && hud.panel.alphaValue == 1 }
            await wait(0.65)        // no button for a word works sooner after the one before it
        }
        func settled() async { _ = await until(5) { pipeline.state.isFinished && !pipeline.isPasting }; await wait(0.25) }
        func kept(_ word: String) -> [String] { words.rows.first { $0.text == word }?.word?.keep ?? [] }

        // One word: back, and back again.
        await reset([all[0]])
        shot(hud.panel, "70-word")
        check("one word: the line is under the buttons, height \(hud.panel.frame.height)", hud.panel.frame.height > 40 && hud.frames["word:拾光簿"] != nil)
        await press(hud, "word:拾光簿")
        await settled()
        check("改回: \(field.string)", field.string == before + "時光部明天要用。" && kept("拾光簿") == ["時光部"])
        check("改回: history says the same", History.shared.recent(1).first?.output == "時光部明天要用。")
        shot(hud.panel, "71-word-back")
        await press(hud, "word:拾光簿")
        await settled()
        check("the second half of a double click does nothing: \(field.string)", field.string == before + "時光部明天要用。")
        await wait(0.5)
        await press(hud, "word:拾光簿")
        await settled()
        check("還是要換: \(field.string)", field.string == before + "拾光簿明天要用。" && kept("拾光簿").isEmpty)
        await press(hud, "word:拾光簿")
        await settled()
        check("nor does the second half of this one: \(field.string)", field.string == before + "拾光簿明天要用。" && kept("拾光簿").isEmpty)
        check("the line offers 改回 again", HUDContent(pipeline, settings: settings).words.first?.button == .takeBack("拾光簿"))

        // A click beside the buttons.
        await click(hud.panel, NSPoint(x: 60, y: 10))
        check("a click beside 改回 does not put it away", hud.panel.isVisible && pipeline.state.isFinished)

        // The word was said too: only the other one goes back.
        await reset([("拾光簿", "拾光簿"), all[0]])
        await press(hud, "word:拾光簿")
        await settled()
        check("said right once and misheard once: \(field.string)", field.string == before + "拾光簿和時光部明天要用。")
        words.learned.allow(heard: "時光部", written: "拾光簿")

        // Six words, the rest in a menu.
        await reset(all)
        shot(hud.panel, "72-six")
        menus = []
        await press(hud, "more")
        let titles = menus.first?.items.map(\.title) ?? []
        check("看其他的 lists the rest: \(titles)", titles.filter { $0.hasPrefix("把") }.count == 3 && titles.last == "全部改回")
        if let m = menus.first, let i = m.items.firstIndex(where: { $0.title.contains("霧嶺") }) { m.performActionForItem(at: i) }
        await settled()
        check("one from the menu: \(field.string)", field.string.contains("物領") && field.string.contains("拾光簿") && !field.string.contains("霧嶺"))
        check("and it comes up as a line", HUDContent(pipeline, settings: settings).words.contains { $0.button == .putBack("霧嶺") })
        shot(hud.panel, "73-six-one-back")
        menus = []
        await press(hud, "more")
        if let m = menus.first { m.performActionForItem(at: m.items.count - 1) }
        await settled()
        check("全部改回: \(field.string)", field.string == before + all.map(\.0).joined(separator: "和") + "明天要用。")
        shot(hud.panel, "74-six-all-back")

        // With the keyboard only.
        for w in all { words.learned.allow(heard: w.0, written: w.1) }
        await reset([all[0]])
        menus = []
        app.fixHotkey.pressed(FixHotkey.Key.redo.rawValue)
        _ = await until { !menus.isEmpty }
        let i = menus.first?.items.firstIndex { $0.title == "把「拾光簿」改回「時光部」" }
        check("⌃⌥⌘R has 改回", i != nil)
        if let i { menus.first?.performActionForItem(at: i) }
        await settled()
        check("改回 from ⌃⌥⌘R: \(field.string)", field.string == before + "時光部明天要用。")
        words.learned.allow(heard: "時光部", written: "拾光簿")

        // The user has written on: nothing is touched, and the text is on the clipboard.
        await reset([all[0]])
        field.insertText("後面", replacementRange: field.selectedRange())
        pipeline.userDidSomething(at: ProcessInfo.processInfo.systemUptime)
        let typed = field.string
        await press(hud, "word:拾光簿")
        await settled()
        check("written on: the document is left alone", field.string == typed && NSPasteboard.general.string(forType: .string) == "時光部明天要用。")
        shot(hud.panel, "75-cannot")
        words.learned.allow(heard: "時光部", written: "拾光簿")

        // Looking again: the user fixes a name in the document, twice.
        func fixInPlace(_ old: String, _ new: String, secure: Bool = false, _ then: () -> Void = {}) async {
            pipeline.pasteField = access(field, isSecure: secure)
            await reset([])
            let text = "\(old)那邊的合約明天要寄。"
            field.string = before + text
            field.setSelectedRange(NSRange(location: (field.string as NSString).length, length: 0))
            let v = Pasted.Version(tone: .general, base: text, text: text)
            pipeline.pasted = Pasted(raw: text, localeId: "zh_TW", bundleId: "com.apple.TextEdit", appName: nil, first: v, shown: v)
            pipeline.readBack()
            await wait(0.25)
            // A check that nothing was learned says nothing when nobody was looking.
            check("looking at the document: \(pipeline.pasteWatch.isWatching)", pipeline.pasteWatch.isWatching != secure)
            let at = (field.string as NSString).range(of: old)
            field.insertText(new, replacementRange: at)
            field.setSelectedRange(NSRange(location: at.location + 1, length: 0))
            await wait(0.3)
            then()
            pipeline.pasteWatch.stop()
            await wait(0.3)
        }
        func has(_ word: String, in list: [LearnedWord]) -> Bool { list.contains { $0.text == word } }
        await fixInPlace("晴川社", "青川舍", secure: true)
        check("a password field is not read", !has("青川舍", in: words.learned.pending))
        await fixInPlace("晴川社", "青川舍") { settings.readsBack = false }
        await wait(0.2)
        check("switched off while looking: nothing is kept", !has("青川舍", in: words.learned.pending))
        settings.readsBack = true
        await fixInPlace("晴川社", "青川舍")
        check("fixed once in the document: asked about, not used: \(field.string) \(words.learned.pending.map(\.text))",has("青川舍", in: words.learned.pending) && !has("青川舍", in: words.learned.known))
        await fixInPlace("晴川社", "青川舍")
        check("fixed twice: known", has("青川舍", in: words.learned.known))
        pipeline.pasted = nil
        pipeline.debugSet(state: .idle, finalText: "", volatileText: "")
    }

    private static func wordsNews(_ app: AppDelegate) async {
        let pipeline = app.pipeline!, hud = app.hud!, settings = Settings.shared
        func show() async {
            settings.learnsWords = true
            settings.readsBack = true
            await wait(0.1)
            var r = PasteReport()
            r.isWordsNews = true
            pipeline.debugSet(state: .done("明天要用。"), finalText: "", volatileText: "", report: r)
            _ = await until { hud.panel.isVisible && hud.panel.alphaValue == 1 }
            await wait(0.2)
        }
        await show()
        shot(hud.panel, "76-news")
        await click(hud.panel, NSPoint(x: 60, y: 8))
        check("the news stay when clicked beside the buttons", hud.panel.isVisible && pipeline.state.isFinished)
        await press(hud, "choice0")
        check("好: both stay on", settings.learnsWords && settings.readsBack && settings.wordsNewsSeen)
        await show()
        await press(hud, "choice1")
        check("不要回頭讀: only that is off", settings.learnsWords && !settings.readsBack)
        await wait(0.3)
        shot(hud.panel, "77-news-no-reading")
        await show()
        await press(hud, "choice2")
        check("都不要記: learning is off", !settings.learnsWords)
        settings.learnsWords = true
        settings.readsBack = true
        pipeline.debugSet(state: .idle, finalText: "", volatileText: "")
    }

    private static func wordsWindow(_ app: AppDelegate) async {
        let words = app.pipeline.words
        let enter: CGKeyCode = 36, esc: CGKeyCode = 53, tab: CGKeyCode = 48, down: CGKeyCode = 125, delete: CGKeyCode = 51
        _ = words.clear(.all)
        app.openWords()
        guard let m = app.wordsWindow.model, let w = app.wordsWindow.window else { return check("the window opens", false) }
        _ = await until { w.isVisible }
        check("opens with what is known when nothing waits", m.tab == .known)
        await wait(0.3)
        shot(w, "80-window-empty")

        // Typed with the keyboard: two words, one with what it is heard as.
        m.focus = .add
        await wait(0.3)
        for k in [45, 32, 9, 31, 15, 0] as [CGKeyCode] { await key(k) }       // nuvora
        check("typed into the field: \(m.newWord)", m.newWord == "nuvora")
        await key(enter)
        check("Enter adds it", await until { words.rows.map(\.text) == ["nuvora"] } && m.newWord.isEmpty)
        await key(6, .maskCommand)
        check("⌘Z right after takes the word out: \(words.rows.map(\.text)) field \(m.newWord)", await until { words.rows.isEmpty } && m.newWord.isEmpty)
        m.newWord = "nuvora"
        m.add()
        await wait(0.3)
        for k in [31, 15, 1, 8, 0] as [CGKeyCode] { await key(k) }            // orsca: the focus is still there
        await key(tab)
        for k in [31, 15, 40, 0] as [CGKeyCode] { await key(k) }              // orka
        await key(enter)
        check("Tab to the second field, and both are added", await until { words.rows.contains { $0.text == "orsca" && $0.heard.map(\.wrong) == ["orka"] } })
        m.newWord = "霧嶺、青磐計畫\n燈河書屋"
        m.add()
        check("a list adds them all", words.rows.count == 5)
        await wait(0.2)
        shot(w, "81-window-five")

        // The list with the keyboard.
        m.focus = .list
        await wait(0.2)
        await key(down)
        check("an arrow key selects a row: \(m.selected ?? "none")", m.selected != nil)
        let first = m.selected
        await key(enter)
        check("Enter opens the row", m.editing != nil && m.editing == first)
        await wait(0.2)
        shot(w, "82-window-edit")
        await key(esc)
        check("Esc closes the row and not the window", m.editing == nil && w.isVisible)
        await wait(0.3)
        print("note after Esc the keyboard is at \(w.firstResponder.map { String(describing: type(of: $0)) } ?? "nothing")")
        await key(enter)
        await wait(0.3)
        check("Enter opens it again: the keyboard went back to the list", m.editing == first)
        m.editText += "二"
        await key(enter)
        check("changed: \(m.selected ?? "none")", await until { m.editing == nil } && words.rows.contains { $0.text == (first ?? "") + "二" })
        await wait(0.2)
        let count = words.rows.count
        await key(delete)
        check("Delete takes it away", await until { words.rows.count == count - 1 })
        shot(w, "83-window-deleted")
        await key(6, .maskCommand)
        check("⌘Z brings it back", await until { words.rows.count == count })

        // Questions.
        for d in [3.0, 1, 0] { words.learned.said("物瓴的合約", app: "com.apple.Notes", now: Date().addingTimeInterval(-d * 86_400)) }
        for d in [3.0, 1, 0] { words.learned.said("磐析的合約", app: "com.apple.Notes", now: Date().addingTimeInterval(-d * 86_400)) }
        m.tab = .asked
        await wait(0.3)
        shot(w, "84-window-asked")
        check("two questions: \(words.toConfirm.map { $0.map(\.text) })", words.toConfirm.count == 2)
        if let g = words.toConfirm.first { m.answers[g[0].id] = "霧領"; m.answer(g, "霧領") }
        check("the answer that was typed is used", words.rows.contains { $0.text == "霧領" } && words.toConfirm.count == 1)
        if let g = words.toConfirm.first { m.dismiss(g) }
        check("不要記 takes the question away", words.toConfirm.isEmpty)

        await key(13, .maskCommand)
        check("⌘W closes the window", await until { !w.isVisible })
        app.openWords()
        _ = await until { w.isVisible }
        check("opened again: nothing to undo from before", !words.canUndo && m.result == nil)
        w.close()
    }
}
