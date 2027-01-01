import AppKit
import Carbon.HIToolbox

/// A word of the user's in the pasted text, and whether it was taken back.
struct WordLine: Equatable, Identifiable {
    var swap: MyWords.Swap
    var back: MyWords.TakenBack?
    var id: String { swap.written }
}

extension Pasted {
    /// What can still be taken back: words that are in the text as it stands. Not in a translation, where the word may
    /// stand in another form.
    var replaceable: [WordLine] { shown.language == .same && !pastedByHand ? words.filter { $0.back == nil && shown.text.contains($0.swap.written) } : [] }

    /// The same in every version, or another tone would bring the word back.
    mutating func replace(_ old: String, _ new: String) {
        func r(_ s: String) -> String { s.replacingOccurrences(of: old, with: new) }
        raw = r(raw)
        for v in [\Pasted.first, \Pasted.shown] {
            self[keyPath: v].text = r(self[keyPath: v].text)
            self[keyPath: v].base = self[keyPath: v].base.map(r)
        }
        spare = nil
    }
}

/// The user's own words in a dictation: what was put in, taking it back, and learning from what became of it.
extension Pipeline {
    // MARK: learning

    /// After a paste that arrived. Nothing is counted or read before the user was told.
    func learn(from output: String, isTranslated: Bool, isPrompt: Bool) {
        guard let p = pasted, settings.learnsWords, settings.wordsNewsSeen, !isTranslated, !IsSecureEventInputEnabled() else { return }
        words.learned.said(isPrompt ? p.raw : output, app: p.bundleId)
        readBack()
    }

    /// Looks again at the text in the document, when that is what the user agreed to.
    func readBack() {
        guard let p = pasted, p.isPasted, settings.learnsWords, settings.readsBack, settings.wordsNewsSeen, !p.isTerminal, !Settings.hasTerminalInside(p.bundleId),
              p.shown.tone != .aiPrompt, p.shown.language == .same, !Words.isPrivate(p.shown.text), let target = pastedApp?.processIdentifier ?? pastePid else { return }
        let text = p.shown.text, swaps = p.replaceable.map(\.swap), app = p.bundleId, words = words
        pasteWatch.start(text, isInFront: { [weak self] in self?.pastePid != nil || NSWorkspace.shared.frontmostApplication?.processIdentifier == target },
                         in: pasteField ?? { PasteField.focused(in: target) }) {
            guard !Words.isPrivate($0) else { return }
            EventLog.record("words-noticed")
            words.noticed(old: text, new: $0, swaps: swaps, app: app)
        }
    }

    // MARK: 改回

    /// Puts back what was heard, in the document or on the clipboard, and stops replacing it from now on.
    func takeBack(_ lines: [WordLine]) {
        guard let p = pasted, !isPasting, redoing == nil, state == .idle || state.isFinished else { return }
        let lines = lines.filter { l in p.words.contains { $0.id == l.id && $0.back == nil } }
        guard !lines.isEmpty else { return }
        EventLog.record("words-back", chars: lines.count)
        pasteWatch.stop()
        let taken = lines.map { words.takeBack($0.swap) }
        exchange(taken.map { ($0.swap.written, $0.swap.heard) }, lines: taken.map { WordLine(swap: $0.swap, back: $0) },
                 failed: "以後聽到" + taken.map { "「\($0.swap.heard)」" }.joined(separator: "、") + "不會再換。")
    }

    /// 還是要換: the button was the wrong one.
    func putBack(_ line: WordLine) {
        guard let back = line.back, !isPasting, redoing == nil, pasted?.words.contains(line) == true, state == .idle || state.isFinished else { return }
        EventLog.record("words-again")
        words.putBack(back)
        exchange([(line.swap.heard, line.swap.written)], lines: [WordLine(swap: line.swap)], failed: nil)
    }

    private func exchange(_ pairs: [(old: String, new: String)], lines: [WordLine], failed: String?) {
        guard let p = pasted else { return }
        var new = p
        for (a, b) in pairs { new.replace(a, b) }
        for l in lines { if let i = new.words.firstIndex(where: { $0.id == l.id }) { new.words[i] = l } }
        // Only on the clipboard: change it there. There is nothing in the document yet.
        guard p.isPasted else {
            let text = new.shown.text
            pasted = new
            unpastedText = text
            fixedCopy = nil
            keepInHistory(new)
            TextInjector.offerOnClipboard(text) { [weak self] in self?.pastedLate(text) }
            if case .notPasted(_, let noPermission) = state { finish(.notPasted(text, noPermission: noPermission), after: noPermission ? 15 : 12) }
            return
        }
        guard new.shown.text != p.shown.text else { pasted = new; return showWords() }
        let mine = beginQuiet()
        Task {
            // Usually over before anybody could read it.
            try? await Task.sleep(nanoseconds: 300_000_000)
            if session == mine, isPasting { exchanging = Set(lines.map(\.id)) }
        }
        Task {
            defer { if session == mine { exchanging = [] } }
            let outcome = await replaceShown(with: new.shown.text) { [weak self] in
                // The user pasted it: now that is what the document says.
                guard let self, self.session == mine else { return }
                new.pastedByHand = true
                self.pasted = new
                self.keepInHistory(new)
            }
            guard session == mine else { return }
            EventLog.record("words-exchanged", chars: new.shown.text.count, app: p.bundleId, detail: outcome.eventName)
            (isPasting, exchanging) = (false, [])
            guard outcome == .replaced else {
                let n = HUDNotice.wordsOnClipboard(outcome, back: failed != nil, then: failed)
                return finish(.notice(n), after: n.seconds)
            }
            pasted = new
            (fixedCopy, remembered) = (nil, nil)
            keepInHistory(new)
            showWords()
        }
    }

    private func keepInHistory(_ p: Pasted) {
        guard let id = p.historyId else { return }
        History.shared.update(id) { ($0.raw, $0.output) = (p.raw, p.shown.text) }
    }

    /// The result again, with the lines as they are now.
    private func showWords() {
        guard let p = pasted else { return }
        var r = PasteReport()
        r.showsWords = true
        show(r, of: p.shown.text)
    }
}

extension HUDNotice {
    /// The text with the words changed could not be put over the one that was pasted.
    static func wordsOnClipboard(_ why: Replacer.Outcome, back: Bool, then: String?) -> HUDNotice {
        let way: String
        switch why {
        case .terminal: way = "終端機裡不能直接換。先刪掉剛貼上的，再按 ⌘V。"
        case .notRead: way = "這個 App 沒有貼上新的那段。先選取剛貼上的那段，再按 ⌘V。"
        case .noPermission: way = "允許「輔助使用」後才能直接換。先選取剛貼上的那段，再按 ⌘V。"
        case .unsure: way = "這裡不能確定要換的是哪一段，所以沒有動它。先選取剛貼上的那段，再按 ⌘V。"
        case .moved, .replaced: way = "游標動過、換過 App，或那段已經改過、送出了，所以沒有動它。要\(back ? "改回" : "換掉")，先選取那段，再按 ⌘V。"
        }
        return HUDNotice(why == .noPermission ? .permission : why == .terminal || why == .unsure ? .info : .warning,
                         title: back ? "沒改回，改回的版本在剪貼簿" : "沒換掉，換好的版本在剪貼簿", detail: way + (then.map { "\n" + $0 } ?? ""),
                         seconds: why == .noPermission ? 15 : 12, action: why == .noPermission ? .openPermission : nil)
    }
}
