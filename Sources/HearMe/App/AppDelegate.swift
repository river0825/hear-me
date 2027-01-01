import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = Settings.shared
    private(set) var pipeline: Pipeline!
    private var statusItem: NSStatusItem!
    private(set) var hud: HUDPanel!
    private let hotkey = HotkeyMonitor()
    private var ptt = PushToTalkMachine()
    private let settingsWindow = SettingsWindowController()
    let wordsWindow = MyWordsWindowController()
    var words: MyWords { pipeline.words }
    private var cancellables = Set<AnyCancellable>()
    let fixHotkey = FixHotkey()
    private(set) var fixPanel: FixPanelController!
    let answerPanel = AnswerPanelController()
    let escape = EscapeKey()
    private(set) var modelWatch: ModelWatch!
    private var endedBadly = false
    private var isRedoMenuOpen = false
    /// Tests: look at the menu instead of opening it.
    var openRedoMenu: (NSMenu, (view: NSView, point: NSPoint)) -> Void = { RedoMenu.open($0, at: $1) }
    private var availableUpdate: ReleaseInfo?
    private var updateStatus: String?   // non-nil while an install is running
    private var updateTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NSApp.mainMenu = Self.editMenu()
        Log.retireUnredactedLog()
        EventLog.enabled = true
        EventLog.record("launch")
        if let stage = RunMarker.begin() {
            endedBadly = true
            Log.warn("previous run did not end normally; it was: \(stage)")
            switch stage {
            case "listening": EventLog.record("previous-run-died", detail: "listening")
            case "polishing": EventLog.record("previous-run-died", detail: "polishing")
            case "pasting": EventLog.record("previous-run-died", detail: "pasting")
            default: EventLog.record("previous-run-died", detail: "idle")
            }
        }
        // Before anything can change a word. Not for a build that is no app.
        if Updater.installedAppURL != nil, let v = Updater.currentVersion, !WordsBackup.make(before: v.description, dictionary: settings.dictionary) {
            Log.warn("the words could not be backed up")
        }
        pipeline = Pipeline(settings: settings)
        pipeline.words.start()
        hud = HUDPanel(pipeline: pipeline, settings: settings,
                       onAction: { [weak self] in self?.act($0) }, onCancel: { [weak self] in self?.cancelByUser() })
        hud.escCancels = { [weak self] in self?.escape.canCancel ?? false }
        escape.onCancel = { [weak self] in self?.cancelByUser() }
        escape.onDismiss = { [weak self] in self?.pipeline.dismissResult() }
        modelWatch = ModelWatch(status: { Polisher.watchStatus },
                                canTell: { [weak self] in self?.pipeline.state == .idle && self?.fixPanel.isOpen == false && self?.answerPanel.isOpen == false && ModelWatch.someoneIsHere() },
                                tell: { [weak self] in if let self { self.pipeline.notify(.modelReady(hotkey: self.settings.hotkey.label)) } })
        modelWatch.onChange = { [weak self] in self?.rebuildMenu() }
        pipeline.onModelPreparing = { [weak self] in self?.modelWatch.wait() }
        answerPanel.onPreparing = { [weak self] in self?.modelWatch.wait() }
        pipeline.onQuestion = { [weak self] in self?.answerPanel.open($0, takeKeyboard: Self.isIdle(since: $0.asked)) }
        answerPanel.onReplace = { [weak self] q in Task { await self?.pipeline.replaceSelection(q) } }
        pipeline.isHovered = { [weak self] in self?.hud.isHovered ?? false }
        pipeline.isMenuOpen = { [weak self] in self?.isRedoMenuOpen ?? false }
        pipeline.inputWatch.isOurs = { [weak self] in self?.statusItem.button?.window?.frame.contains($0) ?? false }
        fixPanel = FixPanelController(known: { [weak self] in
            guard let self else { return [] }
            return self.words.undoable(self.fixedPaste?.words.filter { $0.back == nil }.map(\.swap) ?? [])
        }, remember: { [weak self] items, old, new in
            guard let self else { return false }
            return self.words.remember(items, old: old, new: new, app: self.fixedPaste?.bundleId)
        })
        fixPanel.onDone = { [weak self] in self?.fixed($0, $1) }
        setupStatusItem()
        bindPipeline()
        setupHotkey()
        fixHotkey.onPress = { [weak self] in self?.fixLast() }
        fixHotkey.onRedo = { [weak self] in self?.redoLast() }
        modelWatch.resume()
        warmUp()
        Log.info("launched \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") on \(ProcessInfo.processInfo.operatingSystemVersionString); ax=\(Permissions.accessibilityTrusted(prompt: false)) mic=\(Permissions.microphoneStatus) model=\(Polisher.availabilityCode)")
        scheduleUpdateChecks()
        if ProcessInfo.processInfo.environment["HEARME_UPDATE_NOW"] == "1" {
            // Headless end-to-end test of the updater (check → download → verify → swap → relaunch).
            Task { await checkForUpdate(interactive: false); if availableUpdate != nil { installUpdate() } }
        }
        if let dir = CLI.value("--ui-test", in: CommandLine.arguments) { UITest.run(self, to: dir) }
        if ProcessInfo.processInfo.environment["HEARME_DEMO"] == "1" {
            // Used to screenshot the HUD on a machine without a microphone.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [self] in pipeline.start(mode: .dictate) }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        TextInjector.settle()
        EventLog.record("quit")
        _ = EventLog.contents()     // wait for the write
        RunMarker.end()
    }

    /// A menu-bar app shows no menu, but ⌘A／⌘C／⌘V／⌘Z in our windows only work when one exists.
    private static func editMenu() -> NSMenu {
        let edit = NSMenu(title: "編輯")
        edit.addItem(withTitle: "還原", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "剪下", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "拷貝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "貼上", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全選", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        edit.addItem(withTitle: "關閉視窗", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        main.addItem(NSMenuItem())      // the application menu slot
        let item = NSMenuItem()
        item.submenu = edit
        main.addItem(item)
        return main
    }

    // MARK: status item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        updateIcon()
        rebuildMenu()
    }

    private func updateIcon() {
        guard let button = statusItem.button else { return }
        let (name, tint): (String, NSColor?) = {
            switch pipeline.state {
            case .idle: return ("mic", nil)
            case .listening: return ("mic.fill", .systemRed)
            case .polishing: return ("sparkles", .systemOrange)
            case .done: return ("checkmark.circle", .systemGreen)
            case .notPasted: return ("exclamationmark.triangle", .systemOrange)
            case .error: return ("exclamationmark.triangle", .systemYellow)
            case .notice: return ("mic", nil)
            }
        }()
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Hear Me")
        image?.isTemplate = tint == nil
        button.image = image
        button.contentTintColor = tint
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        if let status = updateStatus {
            let item = NSMenuItem(title: "更新中：\(status)", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
            menu.addItem(.separator())
        } else if let update = availableUpdate {
            let item = NSMenuItem(title: "有新版本 \(update.tag)，下載並安裝…", action: #selector(installUpdateClicked), keyEquivalent: "")
            item.image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil)
            menu.addItem(item)
            menu.addItem(.separator())
        }
        if endedBadly {
            menu.addItem(NSMenuItem(title: "上次沒有正常結束，匯出診斷資料…", action: #selector(exportDiagnostics), keyEquivalent: ""))
            menu.addItem(.separator())
        }
        let stateItem = NSMenuItem(title: stateLabel(), action: nil, keyEquivalent: "")
        stateItem.isEnabled = false
        if !Permissions.accessibilityTrusted(prompt: false), pipeline.state == .idle || pipeline.state.isFinished {
            stateItem.title = "沒有輔助使用權限，打開設定…"
            stateItem.action = #selector(openPermission)
            stateItem.isEnabled = true
        }
        menu.addItem(stateItem)
        menu.addItem(NSMenuItem(title: pipeline.isListening ? "停止聽寫" : "開始聽寫（按住 \(settings.hotkey.label) 也可以）", action: #selector(toggleDictation), keyEquivalent: ""))
        if pipeline.undo != nil {
            menu.addItem(NSMenuItem(title: "還是要貼上", action: #selector(pasteAnyway), keyEquivalent: ""))
        }
        // The HUD does not take the keyboard. Until the next dictation the answers are here too.
        if pipeline.report.isWordsNews, settings.learnsWords, settings.readsBack {
            menu.addItem(ActionItem("不要回頭讀我改了哪些字") { [weak self] in self?.answerNews(.learnWithoutReading) })
            menu.addItem(ActionItem("都不要記我的詞") { [weak self] in self?.answerNews(.learnNothing) })
        }
        if pipeline.state != .idle {
            menu.addItem(NSMenuItem(title: pipeline.state.isFinished ? "關閉提示" : "取消（強制回到待命）", action: #selector(cancelDictation), keyEquivalent: "."))
        }
        if modelWatch.isWaiting {
            menu.addItem(.separator())
            let item = NSMenuItem(title: Polisher.languageMismatch == nil ? "Apple Intelligence 還在準備" : "Siri 語言和 Mac 不一樣，AI 還不能用", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
            menu.addItem(NSMenuItem(title: "打開 Apple Intelligence 設定…", action: #selector(openModelSettings), keyEquivalent: ""))
        }
        menu.addItem(.separator())

        let polish = NSMenuItem(title: "用 AI 整理", action: #selector(togglePolish), keyEquivalent: "")
        polish.state = settings.polishEnabled ? .on : .off
        menu.addItem(polish)

        let toneMenu = NSMenu()
        for tone in Tone.forEveryApp {
            let item = NSMenuItem(title: tone.label, action: #selector(pickTone(_:)), keyEquivalent: "")
            item.representedObject = tone.rawValue
            item.state = settings.defaultTone == tone ? .on : .off
            toneMenu.addItem(item)
        }
        let toneItem = NSMenuItem(title: "預設語氣", action: nil, keyEquivalent: "")
        toneItem.submenu = toneMenu
        menu.addItem(toneItem)

        let langMenu = NSMenu()
        for lang in OutputLanguage.allCases {
            let item = NSMenuItem(title: lang.label, action: #selector(pickOutputLanguage(_:)), keyEquivalent: "")
            item.representedObject = lang.rawValue
            item.state = settings.outputLanguage == lang ? .on : .off
            langMenu.addItem(item)
        }
        let langItem = NSMenuItem(title: "輸出語言", action: nil, keyEquivalent: "")
        langItem.submenu = langMenu
        menu.addItem(langItem)
        menu.addItem(.separator())

        let recent = History.shared.recent(5)
        if !recent.isEmpty {
            let recentMenu = NSMenu()
            for e in recent {
                let title = String(e.output.replacingOccurrences(of: "\n", with: " ").prefix(48))
                let item = NSMenuItem(title: title, action: #selector(copyHistory(_:)), keyEquivalent: "")
                item.representedObject = e.output
                item.toolTip = "原始逐字稿：\(e.raw)"
                recentMenu.addItem(item)
            }
            let recentItem = NSMenuItem(title: "最近（點一下複製）", action: nil, keyEquivalent: "")
            recentItem.submenu = recentMenu
            menu.addItem(recentItem)
        }

        if let pasted = pipeline.pasted, !pasted.replaceable.isEmpty {
            let items = MyWordsText.items(pasted.replaceable, short: true) { [weak self] in self?.takeBack($0) }
            if items.count == 1 { menu.addItem(items[0]) } else {
                let item = NSMenuItem(title: "改回換過的詞", action: nil, keyEquivalent: ""), sub = NSMenu()
                items.forEach(sub.addItem)
                item.submenu = sub
                menu.addItem(item)
            }
        }
        if let pasted = pipeline.pasted, pasted.isPasted {
            let title = "翻譯／換語氣", keys = settings.redoKeys.map { "（\($0)）" } ?? ""
            let problem = pipeline.redoProblem()
            if problem != nil, !pasted.canRestore {
                menu.addItem(NSMenuItem(title: "\(title)…", action: #selector(redoLast), keyEquivalent: ""))
            } else {
                // A submenu cannot show a shortcut of its own.
                let item = NSMenuItem(title: title + keys, action: nil, keyEquivalent: "")
                item.submenu = RedoMenu.make(pasted, restoreOnly: problem != nil) { [weak self] in self?.redo($0) }
                menu.addItem(item)
            }
        }
        let fix = NSMenuItem(title: "改上一句…",action: #selector(fixLast), keyEquivalent: "")
        if settings.fixHotkey != .off, !settings.fixHotkeyTaken {
            fix.keyEquivalent = "e"
            fix.keyEquivalentModifierMask = settings.fixHotkey == .controlCommandE ? [.control, .command] : [.control, .option, .command]
        }
        menu.addItem(fix)
        let asked = words.toConfirm.count
        menu.addItem(NSMenuItem(title: asked > 0 ? "我的詞（\(asked) 個待確認）…" : "我的詞…", action: #selector(openWords), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "設定…", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "檢查權限…", action: #selector(checkPermissions), keyEquivalent: ""))
        if Updater.installedAppURL != nil, updateStatus == nil, availableUpdate == nil {
            menu.addItem(NSMenuItem(title: "檢查更新…", action: #selector(checkUpdateClicked), keyEquivalent: ""))
        }
        if !endedBadly {
            menu.addItem(NSMenuItem(title: "匯出診斷資料…", action: #selector(exportDiagnostics), keyEquivalent: ""))
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "結束 Hear Me", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    private func stateLabel() -> String {
        switch pipeline.state {
        case .idle: return "Hear Me：待命"
        case .listening: return "Hear Me：聽寫中"
        case .polishing: return "Hear Me：" + (pipeline.redoing.map { "正在\($0.verb)" } ?? "整理中")
        case .done: return "Hear Me：已貼上"
        case .notPasted: return "Hear Me：沒貼上，文字在剪貼簿"
        case .error(let n): return "Hear Me：\(n.title)"
        case .notice: return "Hear Me：待命"
        }
    }

    // MARK: bindings

    private func bindPipeline() {
        pipeline.$state.receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self else { return }
            self.updateIcon()
            self.useEscape()
            self.rebuildMenu()
            // Delivery is delayed, so look at the state now: an old "idle" used to hide the next dictation's HUD.
            switch self.pipeline.state {
            case .idle:
                self.hud.hide()
                self.ptt.reset()
            case .listening, .polishing:
                self.hud.show()
                // The microphone is closed, so this is not heard as dictation.
                if let choice = self.pipeline.redoing { announce("正在\(choice.verb)。") }
            case .done, .notPasted, .notice:
                self.hud.show()
                self.announceState()
            case .error(let notice):
                self.ptt.reset()
                self.hud.show()
                announce(notice.spoken + (notice.action == .openMicrophone ? "可以從選單列的 Hear Me 選檢查權限。" : ""))
            }
        }.store(in: &cancellables)
        pipeline.$undo.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.rebuildMenu() }.store(in: &cancellables)
        pipeline.$pasted.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.rebuildMenu() }.store(in: &cancellables)
        pipeline.$isRecording.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.hud.relayout() }.store(in: &cancellables)
        pipeline.$isPasting.receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.useEscape()
            self?.hud.relayout()
        }.store(in: &cancellables)
        Publishers.Merge3(pipeline.$volatileText.map { _ in }, pipeline.$finalText.map { _ in }, pipeline.$level.map { _ in }).receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.hud.relayout()
        }.store(in: &cancellables)
        settings.$hotkey.receive(on: DispatchQueue.main).sink { [weak self] choice in
            self?.hotkey.choice = choice
            self?.rebuildMenu()
        }.store(in: &cancellables)
        settings.$fixHotkey.receive(on: DispatchQueue.main).sink { [weak self] choice in
            guard let self else { return }
            let ok = self.fixHotkey.register(choice)
            if self.settings.fixHotkeyTaken == ok.fix { self.settings.fixHotkeyTaken = !ok.fix }
            if self.settings.redoHotkeyTaken == ok.redo { self.settings.redoHotkeyTaken = !ok.redo }
        }.store(in: &cancellables)
        // The settings are part of it.
        words.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            DispatchQueue.main.async { self?.rebuildMenu() }
        }.store(in: &cancellables)
        pipeline.$exchanging.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.hud.relayout() }.store(in: &cancellables)
        // Whoever uses one of the switches knows about them. Off means now, not from the next paste on.
        Publishers.Merge(settings.$learnsWords.dropFirst(), settings.$readsBack.dropFirst()).receive(on: DispatchQueue.main).sink { [weak self] on in
            self?.settings.sawWordsNews()
            if !on { self?.pipeline.pasteWatch.drop() }
        }.store(in: &cancellables)
    }

    /// Bound to the state and nothing else, so that Esc is never left taken from the whole Mac.
    private func useEscape() {
        escape.use(pipeline.canCancel ? .cancel : pipeline.state.isFinished ? .dismiss : .none)
    }

    private func setupHotkey() {
        hotkey.choice = settings.hotkey
        hotkey.onPress = { [weak self] shift in
            guard let self else { return }
            switch ptt.press(at: Date().timeIntervalSinceReferenceDate) {
            case .start: startDictation(shift ? .command : .dictate)
            case .stop: pipeline.stop()
            case .none: break
            }
        }
        hotkey.onRelease = { [weak self] in
            guard let self else { return }
            if ptt.release(at: Date().timeIntervalSinceReferenceDate) == .stop { pipeline.stop() }
        }
        if !Permissions.accessibilityTrusted(prompt: true) {
            Log.warn("Accessibility not granted yet; hotkey and paste will not work until it is.")
        }
        if !hotkey.start() {
            Log.warn("Could not install the hotkey monitor.")
        }
    }

    /// Download the speech model for the chosen language ahead of time so the first dictation is not slow.
    private func warmUp() {
        let locale = settings.speechLocale
        Task.detached {
            do { _ = try await Transcriber.makeModule(localeId: locale, progressive: true) }
            catch { Log.warn("warm-up failed: \(error)") }
        }
    }

    // MARK: actions

    @objc private func toggleDictation() {
        if pipeline.isListening { ptt.reset(); pipeline.stop() } else { ptt.reset(); startDictation(.dictate) }
    }

    func hotkeyPressedForTest() { hotkey.onPress?(false); hotkey.onRelease?() }
    func commandPressedForTest() { hotkey.onPress?(true); hotkey.onRelease?() }

    private func startDictation(_ mode: DictationMode) {
        if fixPanel.isOpen, fixPanel.hasEdits {
            ptt.reset()
            fixPanel.refuseDictation()
            return
        }
        if mode == .command, Polisher.waiting != nil, pipeline.state == .idle || pipeline.state.isFinished {
            // Said before the microphone opens: nobody should speak a request that cannot be done.
            ptt.reset()
            fixPanel.close()
            pipeline.notify(.modelPreparing)
            if Polisher.watchStatus == .preparing { modelWatch.wait() }
            return
        }
        fixPanel.close()
        answerPanel.close()     // ⌘C and ⌘V would land in it
        if !pipeline.start(mode: mode) {
            ptt.reset()     // otherwise the next press counts as "stop"
        }
    }
    @objc private func cancelDictation() { ptt.reset(); pipeline.cancelByUser() }
    /// Esc or the close button: too late once the text is being pasted.
    private func cancelByUser() { if pipeline.canCancel { cancelDictation() } }
    @objc private func pasteAnyway() {
        // ⌘V must not land in our own windows.
        if fixPanel.isOpen, fixPanel.hasEdits { return fixPanel.refuseDictation(then: "再從選單列選「還是要貼上」") }
        fixPanel.close()
        answerPanel.close()
        pipeline.pasteAnyway()
    }
    @objc private func openModelSettings() { Permissions.openModelSettings() }

    private func act(_ action: HUDAction) {
        switch action {
        case .fix: fixLast()
        case .openPermission: openPermission()
        case .openMicrophone: Permissions.openMicrophoneSettings()
        case .openModelSettings: openModelSettings()
        case .revert: revertPrompts()
        case .pasteAnyway: pasteAnyway()
        case .restore: redo(.restore)
        case .redo: redoLast()
        // Each comes up where the other was: the second half of a double click is not meant for it.
        case .takeBack(let id): if Date().timeIntervalSince(pipeline.shownAt) > 0.6, let l = line(id) { takeBack([l]) }
        case .putBack(let id): if Date().timeIntervalSince(pipeline.shownAt) > 0.6, let l = line(id), closePanelsForRedo() { pipeline.putBack(l) }
        case .moreWords: openMoreWords()
        case .learn, .learnWithoutReading, .learnNothing: answerNews(action)
        }
    }

    // MARK: 翻譯／換語氣

    /// The button, ⌃⌥⌘R, or the menu bar while there is no model.
    @objc private func redoLast() {
        guard !isRedoMenuOpen, closePanelsForRedo() else { return }
        switch pipeline.redoBlock {
        case .busy: return
        case .nothing: pipeline.notify(.nothingToRedo(hotkey: settings.hotkey.label))
        case .notPasted: pipeline.notify(.notPastedYet(noPermission: !TextInjector.canPostKeys))
        case .model(let problem):
            pipeline.notify(problem)
            if Polisher.watchStatus == .preparing { modelWatch.wait() }
        case nil:
            // Always from the button, also when the HUD is gone or says something else.
            if hud.menuPlace == nil { pipeline.showPasted() }
            isRedoMenuOpen = true
            Task {
                defer { isRedoMenuOpen = false }
                let end = Date().addingTimeInterval(1)
                while hud.menuPlace == nil, Date() < end { try? await Task.sleep(nanoseconds: 20_000_000) }
                guard let place = hud.menuPlace, let pasted = pipeline.pasted, pipeline.redoBlock == nil else { return }
                EventLog.record("redo-menu")
                openRedoMenu(RedoMenu.make(pasted, restoreOnly: pipeline.redoProblem() != nil, onBack: { [weak self] in self?.takeBack($0) }) { [weak self] in self?.redo($0) }, place)
            }
        }
    }

    private func redo(_ choice: RedoChoice) {
        guard closePanelsForRedo() else { return }
        pipeline.redo(choice)
    }

    /// ⌘V must not land in our own windows. False when there is an unsaved fix.
    private func closePanelsForRedo() -> Bool {
        if fixPanel.isOpen, fixPanel.hasEdits { fixPanel.refuseDictation(then: "再翻譯或換語氣"); return false }
        fixPanel.close()
        answerPanel.close()
        return true
    }
    @objc private func togglePolish() { settings.polishEnabled.toggle() }
    @objc private func pickTone(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let t = Tone(rawValue: raw) { settings.defaultTone = t }
    }
    @objc private func pickOutputLanguage(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let l = OutputLanguage(rawValue: raw) { settings.outputLanguage = l }
    }
    @objc private func copyHistory(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    @objc private func openSettings() { settingsWindow.show(words) { [weak self] in if let self { self.wordsWindow.show(self.words, tab: $0, always: true) } } }

    /// The menu says how many wait, so that is what it opens.
    @objc func openWords() { wordsWindow.show(words, tab: words.toConfirm.isEmpty ? .known : .asked) }

    // MARK: 我的詞

    private func takeBack(_ lines: [WordLine]) { if closePanelsForRedo() { pipeline.takeBack(lines) } }

    private func line(_ id: String) -> WordLine? { pipeline.pasted?.words.first { $0.id == id } }

    private func openMoreWords() {
        guard !isRedoMenuOpen, let p = pipeline.pasted, let place = hud.moreWordsPlace else { return }
        let rest = HUDContent.split(p.words, most: hud.linesForWords).rest
        let menu = NSMenu()
        MyWordsText.items(rest, { [weak self] in self?.takeBack($0) }, all: p.replaceable).forEach(menu.addItem)
        isRedoMenuOpen = true
        openRedoMenu(menu, place)
        isRedoMenuOpen = false
    }

    private func answerNews(_ a: HUDAction) {
        settings.sawWordsNews()
        switch a {
        case .learnWithoutReading:
            settings.readsBack = false
            pipeline.notify(HUDNotice(title: "不會回頭讀", detail: "在「改這句」改的照樣會記住。想打開：設定 →「我的詞」。", seconds: 5))
        case .learnNothing:
            settings.learnsWords = false
            pipeline.notify(HUDNotice(title: "不會自動記了", detail: "想再打開：設定 →「我的詞」。", seconds: 5))
        default: pipeline.dismissResult()
        }
        EventLog.record("words-news", detail: a == .learn ? "yes" : a == .learnNothing ? "no" : "no-reading")
    }

    @objc private func openPermission() {
        // Asking also puts Hear Me in the list, so the user only has to flip the switch.
        _ = Permissions.accessibilityTrusted(prompt: true)
        Permissions.openAccessibilitySettings()
    }

    private func revertPrompts() {
        settings.revertPromptNews()
        EventLog.record("prompt-reverted")
        pipeline.notify(HUDNotice(title: "改回更新前的方式了", detail: "已貼上的不會變。想再打開：設定 →「每個 App 的語氣」。", seconds: 5))
    }

    /// No key and no click since the user let go of the dictation key.
    private static func isIdle(since date: Date) -> Bool {
        let gone = Date().timeIntervalSince(date)
        return [CGEventType.keyDown, .leftMouseDown, .rightMouseDown].allSatisfy {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) > gone
        }
    }

    // MARK: 改上一句

    @objc private func fixLast() {
        guard pipeline.state == .idle || pipeline.state.isFinished else { return }
        guard let last = History.shared.recent(20).first(where: { $0.mode == DictationMode.dictate.rawValue }) else {
            pipeline.notify(HUDNotice(.info, title: "還沒有聽寫記錄", detail: "按住 \(settings.hotkey.label)說一句話，再回來改。", seconds: 5))
            return
        }
        EventLog.record("fix-open")
        answerPanel.close()
        let onlyOnClipboard = pipeline.unpastedText == last.output
        pipeline.dismissResult()
        fixing = last.id        // before the panel opens: it asks which words were put in
        // Fixed and copied before: go on from there, or the first fix would be lost.
        if let copy = pipeline.fixedCopy { fixPanel.open(copy, origin: .copied, translated: last.translated ?? false) }
        // Remembered but not copied: the fix must not come undone when the whole sentence is copied next time.
        else {
            let kept = pipeline.remembered.flatMap { $0.entry == last.id ? $0.text : nil }
            let sentence = kept ?? words.corrections.apply(last.output).0
            fixPanel.open(sentence, origin: onlyOnClipboard ? .unpasted : .pasted,
                          shows: sentence == last.output ? .asPasted : kept == nil ? .corrected : .fixed, translated: last.translated ?? false)
        }
    }

    /// The history line in the panel.
    private var fixing: UUID?
    /// The same as it was pasted, when it is still the last one.
    private var fixedPaste: Pasted? { pipeline.pasted.flatMap { $0.historyId == (fixing ?? $0.historyId) ? $0 : nil } }

    private func fixed(_ result: FixPanelController.Result, _ sentence: String) {
        // Asked now, not when the panel opened: the user may have pasted the old sentence meanwhile.
        let howTo = pipeline.fixedCopy != nil ? "如果已經貼過，先選取那句，再按 ⌘V。"
            : pipeline.unpastedText != nil ? "先點一下要輸入的位置，再按 ⌘V。" : "要換掉原本那句，先選取它再按 ⌘V。"
        if case .remembered(_, copied: false) = result {
            pipeline.remembered = fixing.map { ($0, sentence) }
        } else {
            pipeline.unpastedText = nil     // the clipboard holds the fixed sentence from here on
            pipeline.fixedCopy = sentence
            pipeline.forgetPasted()         // which text is in the document now, nobody knows
        }
        switch result {
        case .copied:
            pipeline.notify(HUDNotice(title: "整句已複製", detail: howTo, seconds: 5))
        case .remembered(let items, let copied):
            EventLog.record("fix-remembered")
            let forgotten = items.compactMap(\.forget)
            let learned = items.filter { $0.forget == nil }
            let title = learned.isEmpty ? "忘掉了" : "記住了"
            let detail = learned.isEmpty
                ? "以後不再把" + forgotten.map { "「\($0.wrong)」換成「\($0.right)」" }.joined(separator: "、") + "。"
                : "已貼上的那句不會變。" + learned.map { "\($0.wrong) → \($0.right)" }.joined(separator: "、")
            pipeline.notify(copied ? HUDNotice(title: "\(title)，整句已複製", detail: howTo, seconds: 5)
                                   : HUDNotice(title: title, detail: detail, seconds: 5))
        }
    }

    private func announceState() {
        switch pipeline.state {
        case .done:
            let canFix = pipeline.mode == .dictate && settings.fixHotkey != .off && !settings.fixHotkeyTaken
            if pipeline.report.isWordsNews { return announce(HUDContent.newsTitle + "。" + HUDContent.news.joined() + "不要回頭讀，或都不要記，也可以從選單列的 Hear Me 選。") }
            if pipeline.report.showsWords, let p = pipeline.pasted, !p.words.isEmpty {
                // The two words sound the same, so reading them out tells nothing.
                let back = p.words.filter { $0.back != nil }, left = p.replaceable
                let how = left.isEmpty ? "" : settings.redoKeys != nil ? "要改回，按 Control Option Command R。" : "要改回，可以從選單列的 Hear Me 選。"
                return announce(back.isEmpty ? pipeline.report.title + "。有 \(p.words.count) 個詞換成「我的詞」的寫法。" + (pipeline.report.caution ?? "") + how
                                : MyWordsText.line(back.last!, in: p) + how)
            }
            announce(pipeline.report.title + "。" + ModelLanguages.spoken(pipeline.report.note ?? "")
                + (!pipeline.report.opensSystemSettings ? "" : Polisher.waiting != nil ? "可以從選單列的 Hear Me 打開設定。" : "到系統設定的 Apple Intelligence 與 Siri 打開。") + (pipeline.report.caution ?? "") + (pipeline.report.isNews ? "這次更新後，在終端機和寫程式的 App 會先整理再貼上。可以到設定的「每個 App 的語氣」改回原來的方式。" : "") + spokenKeys(canFix: canFix))
        case .notPasted(_, let noPermission):
            announce("沒貼上。文字在剪貼簿，請按 Command V。"
                + (noPermission ? "允許輔助使用後會自動貼上，可從選單列的 Hear Me 打開設定。" : ""))
        case .notice(let n): announce(n.spoken + (n.action == .pasteAnyway ? "還是要貼上，可以從選單列的 Hear Me 選。" : ""))
        default: break
        }
    }

    /// After a paste. In full the first few times, then only what happened.
    private func spokenKeys(canFix: Bool) -> String {
        // The count of the first few times is for people who hear it.
        guard pipeline.mode == .dictate, NSWorkspace.shared.isVoiceOverEnabled else { return "" }
        if pipeline.report.changed != nil {
            guard pipeline.pasted?.canRestore == true else { return "" }
            return settings.redoKeys == nil ? "要還原，可以從選單列的 Hear Me 選。" : "要還原，按 Control Option Command R，選最後一項。"
        }
        guard settings.shouldSpellOutKeys() else { return "" }
        let canRedo = HUDAction.canRedo(pipeline)
        guard canFix || settings.redoKeys != nil else { return canRedo ? "翻譯或換語氣，可以從選單列的 Hear Me 選。" : "" }
        return [canFix ? "改字按 \(settings.fixHotkey.spoken)" : nil,
                canRedo && settings.redoKeys != nil ? "翻譯或換語氣按 Control Option Command R" : nil].compactMap { $0 }.joined(separator: "，") + "。"
    }

    // MARK: diagnostics

    @objc private func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = Diagnostics.fileName()
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        panel.message = "內容有版本、系統、權限狀態、貼上時所在的 App、事件時間與錯誤代碼。不含你說的話、剪貼簿和「我的詞」。檔案只存在這台電腦，要不要傳給開發者由你決定。"
        panel.prompt = "匯出"
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(Diagnostics.report(summary: Self.systemSummary(settings)).utf8).write(to: url)
            endedBadly = false
            rebuildMenu()
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            alert("沒有存成功：\(error.localizedDescription)。請換一個位置再試。")
        }
    }

    static func systemSummary(_ settings: Settings) -> [String] {
        ["版本：\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "開發版")",
         "macOS：\(ProcessInfo.processInfo.operatingSystemVersionString)",
         "輔助使用：\(Permissions.accessibilityTrusted(prompt: false) ? "已允許" : "未允許")",
         "麥克風：\(Permissions.microphoneStatus)，輸入裝置：\(AudioCapture.hasInputDevice() ? "有" : "沒有")",
         "整理模型：\(Polisher.availabilityCode)",
         "辨識語言：\(settings.speechLocale)＋\(settings.secondaryLocale.isEmpty ? "無" : settings.secondaryLocale)",
         "快捷鍵：\(settings.hotkey.label)，改上一句：\(settings.fixHotkey.label)\(settings.fixHotkeyTaken ? "（被占用）" : "")"]
    }

    // MARK: updates

    private func scheduleUpdateChecks() {
        guard Updater.installedAppURL != nil, Updater.currentVersion != nil else { return }
        let fire = { [weak self] in
            guard let self, self.settings.autoCheckUpdates, self.updateStatus == nil else { return }
            Task { await self.checkForUpdate(interactive: false) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { fire() }
        updateTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in DispatchQueue.main.async { fire() } }
    }

    private func checkForUpdate(interactive: Bool) async {
        do {
            let found = try await Updater.check()
            availableUpdate = found
            rebuildMenu()
            if interactive, found == nil {
                alert("已是最新版本 \(Updater.currentVersion?.description ?? "")。")
            }
        } catch {
            Log.warn("update: check failed: \(error.localizedDescription)")
            if interactive { alert("檢查更新失敗：\(error.localizedDescription)") }
        }
    }

    @objc private func checkUpdateClicked() { Task { await checkForUpdate(interactive: true) } }

    @objc private func installUpdateClicked() { installUpdate() }

    private func installUpdate() {
        guard let release = availableUpdate, updateStatus == nil else { return }
        if pipeline.isListening { pipeline.cancel() }
        updateStatus = "準備中…"
        rebuildMenu()
        Task {
            do {
                let target = try await Updater.install(release) { [weak self] s in
                    DispatchQueue.main.async { self?.updateStatus = s; self?.rebuildMenu() }
                }
                Log.info("update: relaunching \(release.tag)")
                Updater.relaunchAfterExit(target)
                NSApp.terminate(nil)
            } catch {
                Log.warn("update: install failed: \(error.localizedDescription)")
                updateStatus = nil
                rebuildMenu()
                alert("更新失敗：\(error.localizedDescription)\n可以到 \(release.pageURL.absoluteString) 手動下載。")
            }
        }
    }

    private func alert(_ text: String) {
        let a = NSAlert(); a.messageText = "Hear Me"; a.informativeText = text
        NSApp.activate(); a.runModal()
    }

    @objc private func checkPermissions() {
        let ax = Permissions.accessibilityTrusted(prompt: false)
        let lines = [
            "輔助使用（快捷鍵與貼上）：\(ax ? "已允許" : "未允許")",
            "麥克風：\(Permissions.microphoneStatus)\(AudioCapture.hasInputDevice() ? "" : "（這台電腦沒有輸入裝置）")",
            "裝置端整理模型：\(Polisher.availability)",
            "辨識語言：\(settings.speechLocale)",
        ]
        let alert = NSAlert()
        alert.messageText = "Hear Me 權限檢查"
        alert.informativeText = lines.joined(separator: "\n")
        alert.addButton(withTitle: "好")
        if !ax { alert.addButton(withTitle: "打開輔助使用設定") }
        NSApp.activate()
        if alert.runModal() == .alertSecondButtonReturn { Permissions.openAccessibilitySettings() }
    }
}
