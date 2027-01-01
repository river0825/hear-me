import Combine
import Foundation

extension String {
    func occurrences(of s: String) -> Int { s.isEmpty ? 0 : components(separatedBy: s).count - 1 }
}

/// 我的詞: for the user there is one list. It is kept in three places, so that an older version still finds its own: the
/// dictionary in the settings, the corrections, and what was learned.
@MainActor
final class MyWords: ObservableObject {
    /// A word of the user's that was put in for something else.
    struct Swap: Equatable, Identifiable {
        var heard: String, written: String
        /// What else was heard for it in the same sentence.
        var others: [String] = []
        var heards: [String] { [heard] + others }
        var id: String { written }
    }

    /// 改回, with what it changed, for 還是要換.
    struct TakenBack: Equatable {
        var swap: Swap
        /// The second time: the word is not used at all any more.
        var stopped: Bool
        var corrections: [Correction] = []
        /// It had nothing but those corrections, so it was put in the dictionary to stay in the list.
        var wasAdded = false
    }

    let settings: Settings, corrections: CorrectionStore, learned: LearnedStore
    private var watching = Set<AnyCancellable>()

    /// At launch. Not in `init`: tests and the other ways to start must not change the user's files.
    func start(now: Date = Date()) {
        learned.forgetOld(now: now)
        learned.sync(added: settings.dictionary, now: now)
    }

    init(settings: Settings, corrections: CorrectionStore = .shared, learned: LearnedStore = .shared) {
        (self.settings, self.corrections, self.learned) = (settings, corrections, learned)
        for p in [settings.objectWillChange, corrections.objectWillChange, learned.objectWillChange] {
            p.sink { [weak self] in self?.objectWillChange.send() }.store(in: &watching)
        }
    }

    // MARK: in a dictation

    /// What may be put in by sound. Words that came by themselves wait while the switch is off.
    var inUse: [LearnedWord] { learned.known.filter { $0.isYours || settings.learnsWords } }

    private var stopped: Set<String> { Set(learned.pending.filter { $0.isStopped == true }.map(\.text)) }

    /// The dictionary for a sentence: without what the user took back, or the model would write it all the same.
    func dictionary(for raw: String) -> [String] {
        let out = stopped.union(learned.known.filter { w in w.keep.contains { raw.contains($0) } }.map(\.text))
        return settings.dictionary.filter { !out.contains($0) }
    }

    /// A transcript before the model sees it. Of the English repair only the user's own words are worth a line.
    func prepare(_ raw: String, localeId: String, app: String?) -> (text: String, swaps: [Swap]) {
        var swaps: [Swap] = []
        let mine = Set(settings.dictionary + corrections.rightSides)
        let terms = settings.devVocabulary ? dictionary(for: raw) + DevVocabulary.terms : nil
        let text = TextRules.prepare(raw, localeId: localeId, store: corrections, terms: terms, learned: { s in
            let r = LearnedRules.apply(s, words: self.inUse, right: Set(self.corrections.rightSides), app: app)
            swaps += r.swaps.map { Swap(heard: $0.heard, written: $0.written) }
            return r.text
        }, onSwap: { if mine.contains($1) { swaps.append(Swap(heard: $0, written: $1)) } })
        return (text, Self.merged(swaps, []))
    }

    /// Corrections first: they say exactly what to replace.
    func apply(_ text: String, app: String?, now: Date = Date()) -> (text: String, swaps: [Swap]) {
        let (corrected, used) = corrections.apply(text)
        let found = LearnedRules.apply(corrected, words: inUse, right: Set(corrections.rightSides), app: app, now: now)
        return (found.text, Self.merged(used.map { Swap(heard: $0.wrong, written: $0.right) }, found.swaps.map { Swap(heard: $0.heard, written: $0.written) }))
    }

    /// One line for a word, with everything that was heard for it. Capital letters alone are not worth a line.
    static func merged(_ a: [Swap], _ b: [Swap]) -> [Swap] {
        (a + b).reduce(into: []) { out, s in
            guard s.heard.caseInsensitiveCompare(s.written) != .orderedSame else { return }
            guard let i = out.firstIndex(where: { $0.written == s.written }) else { out.append(s); return }
            for h in s.heards where !out[i].heards.contains(h) { out[i].others.append(h) }
        }
    }

    // MARK: taking back

    func takeBack(_ s: Swap) -> TakenBack {
        let gone = corrections.items.filter { s.heards.contains($0.wrong) && $0.right == s.written }
        for c in gone { corrections.remove(id: c.id) }
        // A mishearing was taken back, not the word.
        let isLast = !gone.isEmpty && !rows.contains { $0.text == s.written } && !learned.pending.contains { $0.text == s.written }
        let wasAdded = isLast && put(inDictionary: [s.written])
        return TakenBack(swap: s, stopped: learned.takenBack(s.heards, written: s.written), corrections: gone, wasAdded: wasAdded)
    }

    func putBack(_ t: TakenBack) {
        if !t.corrections.isEmpty { corrections.change { list in list += t.corrections.filter { c in !list.contains { $0.wrong == c.wrong } } } }
        for h in t.swap.heards { learned.allow(heard: h, written: t.swap.written) }
        guard t.wasAdded else { return }
        settings.dictionary.removeAll { $0 == t.swap.written }
        learned.sync(added: settings.dictionary)
    }

    /// Heard for a word the last time it was put in; only in memory. For 以後不要換, when the HUD is long gone.
    @Published private(set) var lastHeard: [String: String] = [:]
    func wasPut(_ swaps: [Swap]) { for s in swaps { lastHeard[s.written] = s.heard } }

    func neverAgain(_ row: Row) -> Result {
        guard let heard = lastHeard[row.text] else { return .same }
        return change(.notAgain(heard)) {
            let ok = corrections.change { $0.removeAll { $0.wrong == heard && $0.right == row.text } }
            if row.word == nil, !row.inDictionary, row.heard.count == 1, !put(inDictionary: [row.text]) { return false }
            learned.takenBack(heard: heard, written: row.text)
            lastHeard[row.text] = nil
            return ok
        }
    }

    // MARK: what the user changed in the text

    /// A word that was put in was taken back by hand when what was heard stands there now, or something else that sounds
    /// like it. Anything else is another word: the user changed their mind, and Hear Me had been right.
    private func takenBackByHand(_ swaps: [Swap], old: String, new: String) -> Set<String> {
        let a = Array(old), b = Array(new)
        let gone = swaps.filter { s in
            guard new.occurrences(of: s.written) < old.occurrences(of: s.written) else { return false }
            if s.heards.contains(where: { new.occurrences(of: $0) > old.occurrences(of: $0) }) { return true }
            let w = Array(s.written)
            return a.indices.contains { i in
                guard i + w.count <= min(a.count, b.count), Array(a[i..<i + w.count]) == w else { return false }
                let now = String(b[i..<i + w.count])
                return now != s.written && Sound.differences(s.written, now).map { $0 <= 2 } ?? false
            }
        }
        for s in gone { _ = takeBack(s) }
        return Set(gone.flatMap(\.heards))
    }

    /// What 改這句 compares with. A word put in by sound counts as a correction there: changing it back means that it
    /// was wrong, not that 時光部 is a new word.
    func undoable(_ swaps: [Swap]) -> [Correction] {
        corrections.items + swaps.filter { s in !corrections.items.contains { $0.wrong == s.heard && $0.right == s.written } }.map { Correction(wrong: $0.heard, right: $0.written) }
    }

    /// `new`: the piece as the user left it in the app.
    func noticed(old: String, new: String, swaps: [Swap], app: String?, now: Date = Date()) {
        let back = takenBackByHand(swaps, old: old, new: new)
        learned.edited(old: old, new: new, but: back, app: app, now: now)
    }

    /// The user ticked these in the panel. False: not everything was saved.
    @discardableResult
    func remember(_ items: [FixPlan.Item], old: String, new: String, app: String?, now: Date = Date()) -> Bool {
        var ok = corrections.commit(items)
        for c in items.compactMap(\.forget) {
            if !rows.contains(where: { $0.text == c.right }), !learned.pending.contains(where: { $0.text == c.right }) { ok = put(inDictionary: [c.right]) && ok }
            learned.takenBack(heard: c.wrong, written: c.right)
        }
        let right = Set(items.filter { $0.forget == nil }.map(\.right))
        guard !right.isEmpty else { return ok }
        // Where and with what it was said is noticed by itself, so not while that is off.
        return learned.fixed(old: old, new: new, only: right, app: settings.learnsWords ? app : nil, now: now) && ok
    }

    // MARK: the list

    struct Row: Identifiable, Equatable {
        var text: String
        /// Heard as one of these, it is always replaced.
        var heard: [Correction] = []
        var word: LearnedWord?
        var inDictionary = false
        var id: String { text }

        var isYours: Bool { inDictionary || !heard.isEmpty || word?.isYours == true }
        var lastUsed: Date? { word.flatMap { $0.count > 0 ? $0.used : nil } }
        fileprivate var order: Date { max(word?.used ?? .distantPast, heard.map(\.date).max() ?? .distantPast) }
    }

    var isBroken: Bool { corrections.isBroken || learned.isBroken }
    var brokenFile: URL? { learned.isBroken ? learned.url : corrections.isBroken ? corrections.url : nil }

    /// The last used first.
    var rows: [Row] {
        let stopped = stopped
        var byText: [String: Row] = [:], order: [String] = []
        func edit(_ text: String, _ body: (inout Row) -> Void) {
            if byText[text] == nil { byText[text] = Row(text: text); order.append(text) }
            body(&byText[text]!)
        }
        for w in learned.known { edit(w.text) { $0.word = w } }
        for c in corrections.items { edit(c.right) { $0.heard.append(c) } }
        for d in settings.dictionary where !stopped.contains(d) { edit(d) { $0.inDictionary = true } }
        return order.enumerated().map { ($0.offset, byText[$0.element]!) }
            .sorted { ($0.1.lastUsed != nil ? 1 : 0, $0.1.order, $1.0) > ($1.1.lastUsed != nil ? 1 : 0, $1.1.order, $0.0) }.map(\.1)
    }

    var toConfirm: [[LearnedWord]] { learned.toConfirm }
    var counting: [LearnedWord] { learned.counting }

    // MARK: changing it

    /// What a change did or why it did nothing, for the line under the list.
    enum Result: Equatable {
        case added(String), addedButReplaced(String, by: String), addedPair(heard: String, right: String), addedMany(Int, skipped: Int)
        case renamed(String, String), deleted(String), noLongerAlways(String), allowedAgain(String), notAgain(String)
        case confirmed(String), dismissed(String), cleared(Clear)
        case undone, empty, tooShort(String), tooLong, known(String), same, notSaved

        var isProblem: Bool {
            switch self {
            case .empty, .tooShort, .tooLong, .known, .same, .notSaved: return true
            default: return false
            }
        }
        var canUndo: Bool {
            switch self {
            case .undone, .cleared: return false
            default: return !isProblem
            }
        }
    }
    enum Clear: Equatable { case pending, automatic, all }

    private struct State { var dictionary: [String], corrections: [Correction], learned: LearnedStore.Content }
    private var state: State { State(dictionary: settings.dictionary, corrections: corrections.items, learned: learned.content) }
    private var lastChange: (before: State, after: State)?
    var canUndo: Bool { lastChange != nil }
    func forgetUndo() { lastChange = nil }

    /// All of it or nothing: when a file cannot be written the others go back to what they were.
    private func change(_ result: Result, _ body: () -> Bool) -> Result {
        let before = state
        guard !isBroken, body() else { putBack(before, state); return .notSaved }
        lastChange = result.canUndo ? (before, state) : nil
        objectWillChange.send()
        return result
    }

    @discardableResult
    private func putBack(_ before: State, _ after: State) -> Bool {
        if before.dictionary != after.dictionary {
            let added = after.dictionary.filter { !before.dictionary.contains($0) }
            var list = settings.dictionary.filter { !added.contains($0) }
            for (i, w) in before.dictionary.enumerated() where !after.dictionary.contains(w) && !list.contains(w) { list.insert(w, at: min(i, list.count)) }
            settings.dictionary = list
        }
        let a = corrections.change { $0 = HearMe.undone($0, before.corrections, after.corrections) }
        return learned.undo(from: before.learned, to: after.learned) && a
    }

    func undo() -> Result {
        guard let (before, after) = lastChange else { return .undone }
        guard putBack(before, after) else { return .notSaved }
        lastChange = nil
        return .undone
    }

    private static func result(_ p: Words.Problem, _ text: String) -> Result {
        switch p {
        case .empty: return .empty
        case .tooShort: return .tooShort(text)
        case .tooLong: return .tooLong
        }
    }

    private func put(inDictionary words: [String]) -> Bool {
        settings.dictionary += words.filter { !settings.dictionary.contains($0) }
        return words.reduce(true) { learned.add($1) && $0 }
    }

    static func split(_ typed: String) -> [String] {
        typed.components(separatedBy: CharacterSet(charactersIn: "、,，\n\r\u{2028}")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// `heard`: what it is often heard as; then it is always replaced.
    func add(_ typed: String, heard: String = "") -> Result {
        let words = Self.split(typed).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        let heard = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = words.first else { return .empty }
        let have = Set(rows.map(\.text))
        if words.count > 1, heard.isEmpty {
            let good = words.filter { Words.problem(with: $0) == nil && !have.contains($0) }
            guard !good.isEmpty else { return Words.problem(with: first).map { Self.result($0, first) } ?? .known(first) }
            return change(.addedMany(good.count, skipped: words.count - good.count)) { put(inDictionary: good) }
        }
        let text = words.joined(separator: "、")
        if let p = Words.problem(with: text) { return Self.result(p, text) }
        guard !heard.isEmpty else {
            if have.contains(text) { return .known(text) }
            let by = corrections.items.first { $0.wrong == text }?.right
            return change(by.map { .addedButReplaced(text, by: $0) } ?? .added(text)) { put(inDictionary: [text]) }
        }
        if heard == text { return .same }
        if let p = Words.problem(with: heard) { return Self.result(p, heard) }
        if corrections.items.contains(where: { $0.wrong == heard && $0.right == text }) { return .known(text) }
        return change(.addedPair(heard: heard, right: text)) {
            learned.allow(heard: heard, written: text)
            return corrections.learn(wrong: heard, right: text)
        }
    }

    func rename(_ row: Row, to typed: String) -> Result {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if let p = Words.problem(with: text) { return Self.result(p, text) }
        guard text != row.text else { return .same }
        if rows.contains(where: { $0.text == text }) { return .known(text) }
        return change(.renamed(row.text, text)) {
            if let i = settings.dictionary.firstIndex(of: row.text) { settings.dictionary[i] = text }
            let ok = corrections.change { items in
                items.removeAll { $0.right == row.text && $0.wrong == text }
                for i in items.indices where items[i].right == row.text { items[i].right = text }
            }
            return learned.rename(row.text, to: text) && ok
        }
    }

    func delete(_ row: Row) -> Result {
        change(.deleted(row.text)) {
            settings.dictionary.removeAll { $0 == row.text }
            return corrections.change { $0.removeAll { $0.right == row.text } } && learned.remove(row.text)
        }
    }

    /// 聽到就換 no more. A word that has nothing else stays as one that sounds like it.
    func dropHeard(_ c: Correction) -> Result {
        change(.noLongerAlways(c.wrong)) {
            let isLast = rows.first { $0.text == c.right }.map { $0.heard.count == 1 && !$0.inDictionary && $0.word == nil } ?? false
            return corrections.remove(id: c.id) && (!isLast || put(inDictionary: [c.right]))
        }
    }

    func dropKept(_ heard: String, of text: String) -> Result { change(.allowedAgain(heard)) { learned.allow(heard: heard, written: text) } }

    func confirm(_ group: [LearnedWord], as typed: String) -> Result {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if let p = Words.problem(with: text) { return Self.result(p, text) }
        return change(.confirmed(text)) { learned.confirm(group, as: text) }
    }

    func dismiss(_ group: [LearnedWord]) -> Result {
        change(.dismissed(group.first?.text ?? "")) {
            settings.dictionary.removeAll { d in group.contains { $0.text == d } }
            return learned.dismiss(group)
        }
    }

    func clear(_ what: Clear) -> Result {
        change(.cleared(what)) {
            switch what {
            case .pending: return learned.removePending()
            case .automatic: return learned.removeAutomatic()
            case .all:
                settings.dictionary = []
                return corrections.change { $0 = [] } && learned.removeAll()
            }
        }
    }
}
