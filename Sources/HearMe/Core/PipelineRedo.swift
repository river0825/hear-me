import AppKit

/// After the paste: another language or tone for the text that was just pasted.
extension Pipeline {
    enum RedoBlock: Equatable { case busy, nothing, notPasted, model(HUDNotice) }

    /// Why the choices cannot be offered now; nil when they can.
    /// `restoreOnly`: without the model the way back still works.
    var redoBlock: RedoBlock? {
        guard !isPasting, state == .idle || state.isFinished else { return .busy }
        guard let pasted else { return .nothing }
        guard pasted.isPasted else { return .notPasted }
        if !pasted.canRestore, pasted.replaceable.isEmpty, let problem = redoProblem() { return .model(problem) }
        return nil
    }

    func redo(_ choice: RedoChoice) {
        guard !isPasting, state == .idle || state.isFinished, let p = pasted, p.isPasted else { return }
        let instant = Redo.isInstant(choice, on: p)
        if !instant, let problem = redoProblem() {
            if Polisher.watchStatus == .preparing { onModelPreparing() }
            return notify(problem)
        }
        let mine = beginRedo(choice, showsProgress: !instant)
        var maker = makeRedo()
        pasteWatch.stop()
        maker.dictionary = words.dictionary(for: p.raw)
        maker.corrections = words.corrections.items
        // Another tone may write the word wrong again. What was taken back stays as it was heard.
        maker.fix = { [words] in words.apply($0, app: p.bundleId).text }
        if instant { isPasting = true }
        let ready = maker
        let work = Task { await ready.run(choice, on: p) }
        redoTask = work
        Task {
            let started = Date()
            let outcome = await withTimeout(20) { await work.value } ?? .failed
            guard session == mine else { return }
            redoTask = nil
            EventLog.record("redo", seconds: Date().timeIntervalSince(started), app: p.bundleId, detail: outcome.eventName)
            switch outcome {
            case .failed:
                work.cancel()
                redoing = nil
                finishRedo(.redoFailed(choice))
            case .same(let version):
                // The text did not change, so the tick moves and nothing else.
                shows(version)
                redoing = nil
                finishRedo(.redoSame(choice))
            case .made(let version, let left):
                await put(version, left, choice, mine)
            }
        }
    }

    private func put(_ version: Pasted.Version, _ left: [String], _ choice: RedoChoice, _ mine: Int) async {
        guard let p = pasted else { return }
        let outcome = await replaceShown(with: version.text) { [weak self] in self?.pastedByHand(version, left, choice, mine) }
        EventLog.record("redo-paste", chars: version.text.count, app: p.bundleId, detail: outcome.eventName)
        guard session == mine else { return }
        (redoing, isPasting) = (nil, false)
        guard outcome == .replaced else {
            pasted?.spare = .init(choice: choice, version: version, untranslated: left)
            return finishRedo(.redoOnClipboard(choice, name: choice.name(of: version, first: p.first, compact: true), outcome))
        }
        settle(on: version)
        show(report(choice, version, left), of: version.text)
    }

    /// Puts `text` over the version in the document, when that is certain to be still there.
    func replaceShown(with text: String, onLateRead: @escaping () -> Void) async -> Replacer.Outcome {
        guard let p = pasted else { return .moved }
        isPasting = true
        let target = pastedApp, before = isTouched
        (isTouched, pastedAt) = (false, ProcessInfo.processInfo.systemUptime)
        inputWatch.start { [weak self] in self?.appChanged(to: $0) }
        let outcome = await Replacer.replace(
            p.shown.text, with: text, bundleId: p.bundleId, target: target?.processIdentifier,
            isUntouched: { [weak self] in !before && self?.isTouched == false },
            isInFront: { [weak self] in self?.pastePid != nil || (target != nil && NSWorkspace.shared.frontmostApplication?.processIdentifier == target?.processIdentifier) },
            restoreClipboard: settings.restoreClipboard, pid: pastePid, field: pasteField, onLateRead: onLateRead)
        if outcome != .replaced { isTouched = isTouched || before }
        return outcome
    }

    private func shows(_ version: Pasted.Version) {
        pasted?.whole?.shown = version == pasted?.first ? pasted?.whole?.first : nil
        pasted?.shown = version
        pasted?.spare = nil
    }

    /// `version` is in the document now.
    private func settle(on version: Pasted.Version) {
        shows(version)
        (fixedCopy, remembered) = (nil, nil)
        guard let id = pasted?.historyId else { return }
        History.shared.update(id) {
            ($0.output, $0.tone, $0.translated) = (version.text, version.tone.rawValue, version.language != .same)
        }
    }

    /// The version waited on the clipboard and the user pressed ⌘V.
    private func pastedByHand(_ version: Pasted.Version, _ left: [String], _ choice: RedoChoice, _ mine: Int) {
        // A dictation, or another version, came after it.
        guard session == mine, pasted != nil else { return }
        EventLog.record("redo-pasted-by-hand")
        let first = pasted!.first
        settle(on: version)
        pasted?.pastedByHand = true
        watchInput(in: Self.frontApp())
        guard state == .idle || state.isFinished else { return }
        var r = PasteReport()
        r.changed = "已貼上\(choice.name(of: version, first: first, compact: true))\(choice == .restore ? "的文字" : "版")"
        r.pastedByHand = true
        r.hint = "如果原本那段還在，記得刪掉。"
        r.translated = version.language != .same
        r.untranslated = left
        show(r, of: version.text)
    }

    private func report(_ choice: RedoChoice, _ version: Pasted.Version, _ left: [String]) -> PasteReport {
        var r = PasteReport()
        r.changed = choice == .restore ? "已還原" : "已換成" + (version.tone == .aiPrompt && choice == .tone(.aiPrompt) ? " " : "") + choice.name(of: version, first: pasted?.first ?? version)
        r.translated = version.language != .same && choice != .restore
        r.untranslated = left
        r.showsWords = choice == .restore
        return r
    }

    private func finishRedo(_ notice: HUDNotice) { finish(.notice(notice), after: notice.seconds) }

    /// The HUD is gone, or says something else: bring the text back, so that the menu always opens at the same place.
    func showPasted() {
        guard let p = pasted, p.isPasted, state == .idle || state.isFinished else { return }
        var r = PasteReport()
        r.showsWords = true
        show(r, of: p.shown.text)
    }

    func stopRedo() {
        redoTask?.cancel()
        (redoTask, redoing) = (nil, nil)
    }

    /// The next dictation began, or the user copied a corrected sentence and nobody knows what is in the document.
    func forgetPasted() {
        stopRedo()
        pasteWatch.stop()
        (pasted, pastedApp, isTouched) = (nil, nil, false)
        inputWatch.stop()
    }

    // MARK: whether the text is still where it was pasted

    func watchInput(in app: NSRunningApplication?) {
        (pastedApp, isTouched, pastedAt) = (app, false, ProcessInfo.processInfo.systemUptime)
        inputWatch.start { [weak self] in self?.appChanged(to: $0) }
    }

    private func appChanged(to pid: pid_t) { if pid != pastedApp?.processIdentifier { isTouched = true } }

    func userDidSomething(at time: TimeInterval) {
        guard time > pastedAt, !isMenuOpen() else { return }
        isTouched = true
        // The user went on: the line is in the way. A card is not put away, it says something that has to be read.
        // A word that was put in has to be seen first.
        let least = report.showsWords && pasted?.words.isEmpty == false ? 5 : 0.5
        if case .done = state, report.isOneLine, Date().timeIntervalSince(shownAt) > least, !isPasting, !isHovered(), !NSWorkspace.shared.isVoiceOverEnabled {
            dismissResult()
        }
        stopWatchingIfUseless()
    }

    /// Once something was done, only a line that is still on the screen needs to know more.
    func stopWatchingIfUseless() {
        if isTouched, !state.isFinished, !isPasting, redoing == nil { inputWatch.stop() }
    }
}

extension Redo.Outcome {
    var eventName: StaticString {
        switch self {
        case .made: return "made"
        case .same: return "same"
        case .failed: return "failed"
        }
    }
}

extension HUDNotice {
    static let redoCancelled = HUDNotice(.info, title: "已取消，已貼上的沒有變", seconds: 3)
    static func nothingToRedo(hotkey: String) -> HUDNotice {
        HUDNotice(.info, title: "沒有可以換的文字", detail: "先按住 \(hotkey)說一段、貼上之後，再翻譯或換語氣。", seconds: 5)
    }
    static func notPastedYet(noPermission: Bool) -> HUDNotice {
        noPermission
            ? HUDNotice(.permission, title: "還沒貼上，不能換", detail: "文字還在剪貼簿。允許「輔助使用」後才能換。", seconds: 15, action: .openPermission)
            : HUDNotice(.warning, title: "還沒貼上，不能換", detail: "文字還在剪貼簿。先按 ⌘V 貼上，再翻譯或換語氣。", seconds: 8)
    }
    static func redoFailed(_ choice: RedoChoice) -> HUDNotice {
        HUDNotice(.warning, title: "這次沒\(choice.verb)", detail: "已貼上的沒有變。可以再試一次。", seconds: 8, offersRedo: true)
    }
    static func redoSame(_ choice: RedoChoice) -> HUDNotice {
        var name = choice.verb.dropFirst(2)
        while name.first == " " { name = name.dropFirst() }
        return HUDNotice(.info, title: "結果一樣，沒有換", detail: "「\(name)」的版本和現在一樣。", seconds: 6, offersRedo: true)
    }
    /// The new version could not be put over the old one.
    static func redoOnClipboard(_ choice: RedoChoice, name: String, _ why: Replacer.Outcome) -> HUDNotice {
        let title = choice == .restore ? "沒還原，第一次的文字在剪貼簿" : "沒換掉，\(name)版在剪貼簿"
        switch why {
        case .terminal:
            return HUDNotice(.info, title: title, detail: "終端機裡不能直接換。先刪掉剛貼上的，再按 ⌘V。", seconds: 12, offersRedo: true)
        case .notRead:
            return HUDNotice(.warning, title: title, detail: "這個 App 沒有貼上新的那段。先選取剛貼上的那段，再按 ⌘V。", seconds: 12, offersRedo: true)
        case .noPermission:
            return HUDNotice(.permission, title: title, detail: "允許「輔助使用」後才能直接換。先選取剛貼上的那段，再按 ⌘V。", seconds: 15, action: .openPermission)
        case .unsure:
            return HUDNotice(.info, title: title, detail: "這裡不能確定要換的是哪一段，所以沒有動它。先選取剛貼上的那段，再按 ⌘V。", seconds: 12, offersRedo: true)
        case .moved, .replaced:
            return HUDNotice(.warning, title: title, detail: "游標動過、換過 App，或那段已經改過、送出了，所以沒有動它。要\(choice == .restore ? "還原" : "換掉")，先選取那段，再按 ⌘V。", seconds: 12, offersRedo: true)
        }
    }
}
