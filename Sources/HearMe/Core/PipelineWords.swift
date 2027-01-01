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

    /// 還是要換 needs the text from before.
    var canPutBack: Bool { shown.language == .same && !pastedByHand && whole?.shown != nil }

    /// What every `written` of the sentence was, in the order they were said: one of the mishearings, or the word itself.
    /// With other capitals it is still the word itself.
    private func origins(_ s: MyWords.Swap) -> [String] {
        var out: [String] = [], rest = said[...]
        let forms = (s.heards + [s.written]).sorted { $0.count > $1.count }
        while !rest.isEmpty {
            if let (f, r) = forms.lazy.compactMap({ f in rest.range(of: f, options: [.caseInsensitive, .anchored]).map { (f, $0) } }).first {
                out.append(f == s.written ? f : String(rest[r]))
                rest = rest[r.upperBound...]
            } else { rest = rest.dropFirst() }
        }
        return out
    }

    /// `text` with what was heard instead of the word. nil: it cannot be told which of them were put in.
    private func asHeard(_ s: MyWords.Swap, in text: String) -> String? {
        let parts = text.components(separatedBy: s.written), from = origins(s)
        guard parts.count > 1 else { return text }
        // One mishearing, and either nothing else it can have been or only one place the user can mean.
        let isOne = s.heards.count == 1 && (!from.contains(s.written) || (parts.count == 2 && from.contains { $0 != s.written }))
        guard isOne || (from.count == parts.count - 1 && from.contains { $0 != s.written }) else { return nil }
        return parts.dropFirst().enumerated().reduce(parts[0]) { $0 + (isOne ? s.heard : from[$1.offset]) + $1.element }
    }

    /// How often the word was put in; nil when that cannot be told.
    func places(of s: MyWords.Swap) -> Int? {
        let from = origins(s), n = shown.text.occurrences(of: s.written)
        if s.heards.count == 1, !from.contains(s.written) { return n }
        return from.count == n ? from.count { $0 != s.written } : nil
    }

    /// With these lines as they are given, in every version, or another tone would bring the word back. Always made from
    /// the whole text: looking for 物領 to put 霧嶺 back would find it in 事物領域 too. nil: the text shown cannot be made.
    func exchanging(_ lines: [WordLine]) -> Pasted? {
        var new = self
        let whole = whole ?? Whole(raw: raw, first: first, shown: shown)
        for l in lines { if let i = new.words.firstIndex(where: { $0.id == l.id }) { new.words[i] = l } }
        let back = new.words.filter { $0.back != nil }.map(\.swap)
        func made(_ text: String, _ swaps: [MyWords.Swap]) -> String? { swaps.reduce(text) { t, s in t.flatMap { asHeard(s, in: $0) } } }
        func made(_ v: Version, _ swaps: [MyWords.Swap]) -> Version? {
            guard let text = made(v.text, swaps) else { return nil }
            return Version(tone: v.tone, language: v.language, base: v.base.map { made($0, swaps) ?? $0 }, text: text)
        }
        // A version made later has only the words that had not been taken back.
        guard let now = whole.shown.map({ made($0, back) }) ?? made(shown, lines.filter { $0.back != nil }.map(\.swap)) else { return nil }
        new.whole = whole
        new.shown = now
        new.raw = made(whole.raw, back) ?? raw
        new.first = made(whole.first, back) ?? first
        new.spare = nil
        return new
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
        let text = p.shown.text, swaps = p.replaceable.map(\.swap), app = p.bundleId, words = words, settings = settings
        pasteWatch.start(text, isInFront: { [weak self] in self?.pastePid != nil || NSWorkspace.shared.frontmostApplication?.processIdentifier == target },
                         in: pasteField ?? { PasteField.focused(in: target) }) {
            // Asked again here: the look may end before the watcher is told that it was switched off.
            guard settings.learnsWords, settings.readsBack, !Words.isPrivate($0) else { return }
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
        exchange(taken.map { WordLine(swap: $0.swap, back: $0) },
                 failed: "以後聽到" + taken.flatMap(\.swap.heards).map { "「\($0)」" }.joined() + "不會再換。")
    }

    /// 還是要換: the button was the wrong one.
    func putBack(_ line: WordLine) {
        guard let back = line.back, !isPasting, redoing == nil, pasted?.words.contains(line) == true, pasted?.canPutBack == true, state == .idle || state.isFinished else { return }
        EventLog.record("words-again")
        words.putBack(back)
        exchange([WordLine(swap: line.swap)], failed: nil)
    }

    private func exchange(_ lines: [WordLine], failed: String?) {
        guard let p = pasted else { return }
        guard var new = p.exchanging(lines) else {
            // The words are taken back; only the text has to be changed by the user.
            for l in lines { if let i = p.words.firstIndex(where: { $0.id == l.id }) { pasted?.words[i] = l } }
            let several = lines.filter { p.shown.text.occurrences(of: $0.swap.written) > 1 }
            func names(_ l: [WordLine]) -> String { l.map { "「\($0.swap.written)」" }.joined() }
            let n = HUDNotice(.info, title: several.isEmpty ? "沒改回，分不出原本是什麼" : "沒改回，分不出是哪一個",
                              detail: (several.isEmpty ? "不確定\(names(lines))原本是什麼，請直接改。" : "這段有好幾個\(names(several))，請直接改要改的那個。") + (failed.map { "\n" + $0 } ?? ""), seconds: 12)
            return finish(.notice(n), after: n.seconds)
        }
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
