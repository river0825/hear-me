import CryptoKit
import Foundation

/// A name or term the user says, and the little that tells when it is meant. No sentence and no sound is kept.
struct LearnedWord: Codable, Identifiable, Equatable {
    /// `fixed`: in "改這句". `edited`: in the app, after the paste. `added`: typed, it is in the dictionary too.
    /// `confirmed`: the answer to a question.
    enum Source: String, Codable { case fixed, edited, said, added, confirmed }
    var id = UUID()
    var text: String
    var source: Source
    /// How often it was seen, and on how many days.
    var count = 1
    var days = 1
    var used: Date
    /// Bundle id → times.
    var apps: [String: Int] = [:]
    /// Words it was seen with → times.
    var near: [String: Int] = [:]
    /// What was heard when the user took this word back: never replaced again.
    var keep: [String] = []
    /// What the user changed into this word → times. The same change twice is the user's own rule, so it needs no more.
    /// nil in files from before.
    var corrected: [String: Int]?
    static let mostCorrected = 5, usual = 2
    func isUsual(_ heard: String) -> Bool { corrected?[heard, default: 0] ?? 0 >= Self.usual }

    mutating func wasCorrected(from heard: String) {
        var c = corrected ?? [:]
        c[heard, default: 0] += 1
        // The newest stays, or a full list would never take another one.
        if c.count > Self.mostCorrected, let least = c.filter({ $0.key != heard }).min(by: { ($0.value, $0.key) < ($1.value, $1.key) }) { c[least.key] = nil }
        corrected = c
    }

    /// What the first edit in an app replaced, until the second one.
    var heard: String?
    /// Taken back twice: not used until the user says so.
    var isStopped: Bool?

    /// Decided by the user and not by counting, so it is not forgotten, limited or switched off.
    var isYours: Bool { source != .edited && source != .said }

    init(text: String, source: Source, date: Date) { (self.text, self.source, used) = (text, source, date) }

    static let mostApps = 5, mostNear = 8

    mutating func seen(app: String?, near topics: [String], now: Date) {
        if count == 0 || !Calendar.current.isDate(now, inSameDayAs: used) { days += 1 }
        count += 1
        used = max(used, now)
        remember(app: app, near: topics)
    }

    mutating func remember(app: String?, near topics: [String]) {
        if let app { apps[app, default: 0] += 1 }
        for t in topics where !text.lowercased().contains(t) { near[t, default: 0] += 1 }
        apps = Self.most(apps, Self.mostApps)
        near = Self.most(near, Self.mostNear)
    }

    private static func most(_ d: [String: Int], _ n: Int) -> [String: Int] {
        guard d.count > n else { return d }
        return Dictionary(uniqueKeysWithValues: d.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(n).map { ($0.key, $0.value) })
    }
}

/// Puts learned words where they were said. The more ordinary what was heard looks, the more has to speak for the
/// learned word; in doubt the text stays as it is.
enum LearnedRules {
    struct Swap: Equatable { var heard: String, written: String }

    /// What speaks for a word in this sentence.
    private enum Evidence: Int, Comparable {
        case none, app, topic, topics
        static func < (a: Evidence, b: Evidence) -> Bool { a.rawValue < b.rawValue }
    }
    private static let recently: TimeInterval = 30 * 86_400

    private struct Candidate { var range: Range<Int>, heard: String, word: LearnedWord, differences: Int, evidence: Evidence }

    /// `right`: spellings that are right as they are, besides the words themselves.
    static func apply(_ text: String, words: [LearnedWord], right: Set<String> = [], app: String?, now: Date = Date()) -> (text: String, swaps: [Swap]) {
        guard !words.isEmpty, !text.isEmpty else { return (text, []) }
        let chars = Array(text)
        let known = right.union(words.map(\.text))
        let pieces = WordBreaker.words(chars), inside = Set(pieces.flatMap { $0.dropFirst() })
        let topics = Words.topics(of: text)
        let guarded = CodeTerms.protectedRanges(text).map { r -> Range<Int> in
            let u = text.utf16, lo = u.index(u.startIndex, offsetBy: r.location), hi = u.index(lo, offsetBy: r.length)
            return text.distance(from: text.startIndex, to: lo)..<text.distance(from: text.startIndex, to: hi)
        }
        // A word that is already there as it should be speaks for the others.
        var candidates: [Candidate] = []
        for w in words {
            for h in Sound.hits(of: w.text, in: chars) where h.heard != w.text && !known.contains(h.heard) && !w.keep.contains(h.heard) {
                guard !guarded.contains(where: { $0.overlaps(h.range) }) else { continue }
                let evidence = evidence(for: w, topics.filter { !h.heard.lowercased().contains($0) }, text, app, now)
                let cuts = inside.contains(h.range.lowerBound) || inside.contains(h.range.upperBound)
                let isWords = pieces.contains { $0.count > 1 && $0.overlaps(h.range) }
                // 執行|預先 is not 星域, whatever else is in the sentence.
                guard !cuts, let need = w.isUsual(h.heard) ? usualNeed(w.text, isWords: isWords) : need(w.text, h.differences, isWords: isWords), evidence >= need else { continue }
                candidates.append(Candidate(range: h.range, heard: h.heard, word: w, differences: h.differences, evidence: evidence))
            }
        }
        var chosen: [Candidate] = []
        func better(_ a: Candidate, _ b: Candidate) -> Bool {
            if a.differences != b.differences { return a.differences < b.differences }
            if a.evidence != b.evidence { return a.evidence > b.evidence }
            return a.range.count > b.range.count
        }
        for c in candidates.sorted(by: better) where !chosen.contains(where: { $0.range.overlaps(c.range) }) {
            // Two learned words fit equally well: nobody knows which one was meant.
            let tie = candidates.contains { $0.word.id != c.word.id && $0.range == c.range && !better(c, $0) && !better($0, c) }
            if !tie { chosen.append(c) }
        }
        guard !chosen.isEmpty else { return (text, []) }
        var out = chars, swaps: [Swap] = []
        for c in chosen.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
            out.replaceSubrange(c.range, with: Array(c.word.text))
            swaps.insert(Swap(heard: c.heard, written: c.word.text), at: 0)
        }
        return (String(out), swaps)
    }

    /// For what the user changed the same way twice. Words of their own are still said for themselves at times.
    private static func usualNeed(_ word: String, isWords: Bool) -> Evidence {
        if isWords { return word.count == 2 ? .topic : .app }
        return word.count == 2 ? .app : .none
    }

    /// nil: never.
    private static func need(_ word: String, _ differences: Int, isWords: Bool) -> Evidence? {
        guard word.allSatisfy(Sound.isHan) else {
            return differences == 0 ? Evidence.none : differences == 1 ? .app : differences == 2 ? .topic : nil
        }
        switch (word.count, differences) {
        case (3..., 0): return isWords || Words.isName(word) ? .app : Evidence.none
        case (3..., 1): return .topic
        case (2, 0): return isWords ? .topics : .topic       // 示範, 基於: most likely that is what was said
        default: return nil
        }
    }

    private static func evidence(for w: LearnedWord, _ topics: [String], _ text: String, _ app: String?, _ now: Date) -> Evidence {
        let lower = text.lowercased()
        let shared = w.near.keys.count { topics.contains($0) || ($0.count >= 3 && lower.contains($0)) }
        if shared > 0 { return shared > 1 ? .topics : .topic }
        if let app, w.apps[app] != nil, now.timeIntervalSince(w.used) < recently { return .app }
        return .none
    }
}

/// The learned words on disk, on this Mac only. Words wait in `pending` until something shows that they are spelled right:
/// the recogniser makes the same mistake every time and is sure of it, so being said often does not.
final class LearnedStore: ObservableObject {
    static let shared = LearnedStore()
    /// Both only for what was learned by itself: a word the user decided on never goes away by itself.
    static let mostKnown = 300, keepKnown: TimeInterval = 180 * 86_400
    static let mostPending = 100, keepPending: TimeInterval = 30 * 86_400
    static let askAfter = 3, askAfterDays = 2

    struct Content: Codable, Equatable {
        var known: [LearnedWord] = [], pending: [LearnedWord] = []
        /// Salted hashes of words the user deleted.
        var forgotten: Set<String> = []
        var salt = UUID().uuidString
    }
    @Published private(set) var content = Content()
    var known: [LearnedWord] { content.known }
    var pending: [LearnedWord] { content.pending }
    /// There is a file and it cannot be read. It is left as it is, so nothing is saved either.
    private(set) var isBroken = false
    let url: URL

    init(url: URL? = nil) {
        self.url = url ?? Self.folder().appendingPathComponent("learned.json")
        guard FileManager.default.fileExists(atPath: self.url.path) else { return }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: self.url), let c = try? dec.decode(Content.self, from: data) { content = c } else { isBroken = true }
    }

    static func folder() -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("HearMe", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Either in memory and on disk, or nowhere. False: not saved.
    @discardableResult
    func change(_ body: (inout Content) -> Void) -> Bool {
        guard !isBroken else { return false }
        var new = content
        body(&new)
        guard new != content else { return true }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(new), (try? data.write(to: url, options: .atomic)) != nil else { return false }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        content = new
        return true
    }

    // MARK: learning

    /// The user said so in "改這句": known at once, also when it was deleted before.
    @discardableResult
    func fixed(old: String, new: String, only right: Set<String>? = nil, app: String?, now: Date = Date()) -> Bool {
        learn(Words.learnable(old: old, new: new).filter { e in right?.contains { e.word.contains($0) || $0.contains(e.word) } ?? true }, in: new, app, .fixed, now)
    }

    /// The user changed the pasted text in the app. Input methods offer wrong characters too, so once is not enough.
    /// Of `new` only the word is kept: what else is in it, the user may have typed. `but`: words that are no news.
    @discardableResult
    func edited(old: String, new: String, but: Set<String> = [], app: String?, now: Date = Date()) -> Bool {
        learn(Words.learnable(old: old, new: new).filter { !but.contains($0.word) }, in: old, app, .edited, now)
    }

    private func learn(_ edits: [Words.Edit], in sentence: String, _ app: String?, _ source: LearnedWord.Source, _ now: Date) -> Bool {
        let topics = app == nil && source == .fixed ? [] : Words.topics(of: sentence).filter { t in !edits.contains { $0.heard.lowercased().contains(t) } }
        return change { c in
            for e in edits {
                if source == .fixed { c.forget(e.word, false) } else if c.isForgotten(e.word) { continue }
                if let i = c.known.firstIndex(where: { $0.text == e.word }) {
                    c.known[i].seen(app: app, near: topics, now: now)
                    // Heard that way again, and it was this word after all.
                    c.known[i].keep.removeAll { $0 == e.heard }
                    c.known[i].wasCorrected(from: e.heard)
                    if source == .fixed, c.known[i].source == .edited { c.known[i].source = .fixed }
                    continue
                }
                let at = c.pending.firstIndex { $0.text == e.word }
                let before = at.map { c.pending[$0] }
                var w = before ?? LearnedWord(text: e.word, source: source, date: now)
                if before != nil { w.seen(app: app, near: topics, now: now) } else { w.remember(app: app, near: topics) }
                w.keep.removeAll { $0 == e.heard }
                w.wasCorrected(from: e.heard)
                // The second edit, or one to a word that had been stopped: the user wrote it that way again.
                let sure = source == .fixed || before?.source == .edited || before?.isStopped == true
                if before?.isStopped != true { w.source = source }
                if sure {
                    w.isStopped = nil
                    w.heard = nil
                    if let at { c.pending.remove(at: at) }
                    c.known.append(w)
                } else {
                    w.heard = e.heard
                    if let at { c.pending[at] = w } else { c.pending.append(w) }
                }
            }
            c.trim(now)
        }
    }

    /// A dictation as it was pasted. Known words learn where they are used; unknown ones are counted, no more.
    func said(_ text: String, app: String?, now: Date = Date()) {
        guard !Words.isPrivate(text) else { return }
        let topics = Words.topics(of: text), unknown = Words.unknown(in: text)
        change { c in
            for i in c.known.indices where text.contains(c.known[i].text) { c.known[i].seen(app: app, near: topics, now: now) }
            for w in unknown where !c.known.contains(where: { $0.text.contains(w) || w.contains($0.text) }) && !c.isForgotten(w) {
                if let i = c.pending.firstIndex(where: { $0.text == w }) { c.pending[i].seen(app: app, near: topics, now: now) } else {
                    var new = LearnedWord(text: w, source: .said, date: now)
                    new.remember(app: app, near: topics)
                    c.pending.append(new)
                }
            }
            c.trim(now)
        }
    }

    // MARK: asking

    /// Words the user should look at, those that sound the same together, the most used first.
    var toConfirm: [[LearnedWord]] {
        var groups: [[LearnedWord]] = []
        for w in pending.sorted(by: { ($0.count, $1.text) > ($1.count, $0.text) }) {
            if let i = groups.firstIndex(where: { Sound.differences($0[0].text, w.text) == 0 }) { groups[i].append(w) } else { groups.append([w]) }
        }
        return groups.filter { g in
            g.contains { $0.source != .said || $0.isStopped == true } || (g.map(\.count).reduce(0, +) >= Self.askAfter && g.map(\.days).max()! >= Self.askAfterDays)
        }
    }

    /// Kept, but not said often enough to ask.
    var counting: [LearnedWord] {
        let asked = Set(toConfirm.joined().map(\.id))
        return pending.filter { !asked.contains($0.id) }.sorted { ($0.used, $1.text) > ($1.used, $0.text) }
    }

    /// The user says how it is spelled: one of the group, or something else.
    @discardableResult
    func confirm(_ group: [LearnedWord], as text: String, now: Date = Date()) -> Bool {
        guard Words.problem(with: text) == nil else { return false }
        return change { $0.know(text, .confirmed, from: group, now) }
    }

    /// 不要記: none of the spellings is asked about again.
    @discardableResult
    func dismiss(_ group: [LearnedWord]) -> Bool {
        change { c in
            for g in group { c.forget(g.text, true) }
            c.pending.removeAll { w in group.contains { $0.id == w.id } }
        }
    }

    /// Typed by the user.
    @discardableResult
    func add(_ text: String, now: Date = Date()) -> Bool {
        guard Words.problem(with: text) == nil else { return false }
        return change { $0.know(text, .added, from: [], now) }
    }

    /// The words of the dictionary, so that they can be found by sound too. An older version may have changed the list.
    func sync(added words: [String], now: Date = Date()) {
        change { c in
            c.known.removeAll { $0.source == .added && !words.contains($0.text) }
            c.pending.removeAll { $0.source == .added && !words.contains($0.text) }
            for w in words where Words.problem(with: w) == nil && !(c.known + c.pending).contains(where: { $0.text == w && ($0.source != .said || $0.isStopped == true) && $0.source != .edited }) {
                c.know(w, .added, from: [], now)
            }
        }
    }

    /// Another spelling for a word that is known.
    @discardableResult
    func rename(_ old: String, to text: String, now: Date = Date()) -> Bool {
        guard Words.problem(with: text) == nil else { return false }
        return change { c in
            guard old != text, let i = c.known.firstIndex(where: { $0.text == old }) else { return }
            let w = c.known.remove(at: i)
            c.know(text, w.source == .edited ? .fixed : w.source, from: [w], w.used)
        }
    }

    // MARK: forgetting

    /// 改回: this spelling is left alone from now on, and after the second time so is the word. True when it was stopped.
    @discardableResult
    func takenBack(heard: String, written: String) -> Bool { takenBack([heard], written: written) }

    /// Several mishearings of one sentence are one time.
    @discardableResult
    func takenBack(_ heards: [String], written: String) -> Bool {
        var stopped = false
        change { c in
            guard let i = c.known.firstIndex(where: { $0.text == written }) else { return }
            let isSecond = !c.known[i].keep.isEmpty, new = heards.filter { !c.known[i].keep.contains($0) }
            c.known[i].keep += new
            for h in heards { c.known[i].corrected?[h] = nil }
            guard isSecond, !new.isEmpty else { return }
            var w = c.known.remove(at: i)
            w.isStopped = true
            c.pending.append(w)
            stopped = true
        }
        return stopped
    }

    /// 還是要換: as if it had not been taken back.
    @discardableResult
    func allow(heard: String, written: String) -> Bool {
        change { c in
            if let i = c.pending.firstIndex(where: { $0.text == written && $0.isStopped == true }) {
                var w = c.pending.remove(at: i)
                w.isStopped = nil
                c.known.append(w)
            }
            guard let i = c.known.firstIndex(where: { $0.text == written }) else { return }
            c.known[i].keep.removeAll { $0 == heard }
        }
    }

    /// Deleted by the user, so it is not learned again by itself.
    @discardableResult
    func remove(_ text: String) -> Bool {
        change { c in
            c.forget(text, true)
            c.known.removeAll { $0.text == text }
            c.pending.removeAll { $0.text == text }
        }
    }

    /// A word the user typed waits there too when it was stopped; clearing the questions must not delete it.
    @discardableResult func removePending() -> Bool { change { $0.pending.removeAll { !$0.isYours } } }
    @discardableResult func removeAutomatic() -> Bool { change { $0.known.removeAll { !$0.isYours } } }
    @discardableResult func removeAll() -> Bool { change { $0 = Content() } }

    func forgetOld(now: Date = Date()) { change { $0.trim(now) } }

    /// Takes back one change and leaves alone what was learned since.
    @discardableResult
    func undo(from before: Content, to after: Content) -> Bool {
        change { c in
            c.known = undone(c.known, before.known, after.known)
            c.pending = undone(c.pending, before.pending, after.pending)
            c.forgotten.formSymmetricDifference(before.forgotten.symmetricDifference(after.forgotten))
        }
    }
}

/// `now` without what happened between `before` and `after`.
func undone<T: Identifiable & Equatable>(_ now: [T], _ before: [T], _ after: [T]) -> [T] {
    var out = now.filter { n in before.contains { $0.id == n.id } || !after.contains { $0.id == n.id } }
    for b in before {
        let a = after.first { $0.id == b.id }
        if a == b { continue }
        if let i = out.firstIndex(where: { $0.id == b.id }) { out[i] = b } else if a == nil { out.append(b) }
    }
    return out
}

private extension LearnedStore.Content {
    func hash(_ word: String) -> String {
        SHA256.hash(data: Data((salt + word.lowercased()).utf8)).map { String(format: "%02x", $0) }.joined()
    }
    func isForgotten(_ word: String) -> Bool { !forgotten.isEmpty && forgotten.contains(hash(word)) }
    mutating func forget(_ word: String, _ on: Bool) { if on { forgotten.insert(hash(word)) } else if !forgotten.isEmpty { forgotten.remove(hash(word)) } }

    /// The user decided on this spelling. What was seen of the words in `group` counts for it.
    mutating func know(_ text: String, _ source: LearnedWord.Source, from group: [LearnedWord], _ now: Date) {
        let same = (known + pending).first { $0.text == text }
        var w = same ?? LearnedWord(text: text, source: source, date: now)
        if same == nil { (w.count, w.days) = (0, 0) }
        for g in group where g.id != w.id {
            w.count += g.count
            w.days = max(w.days, g.days)
            for (app, n) in g.apps { w.apps[app, default: 0] += n }
            w.remember(app: nil, near: Array(g.near.keys))
            if let c = g.corrected { w.corrected = (w.corrected ?? [:]).merging(c, uniquingKeysWith: +) }
        }
        // The dictionary goes by `.added`, so a word in it stays that.
        if same?.source != .added { w.source = source }
        (w.used, w.keep, w.isStopped, w.heard) = (same == nil ? now : max(now, w.used), [], nil, nil)
        known.removeAll { $0.text == text }
        pending.removeAll { p in p.text == text || group.contains { $0.id == p.id } }
        known.append(w)
        forget(text, false)
    }

    mutating func trim(_ now: Date) {
        known.removeAll { !$0.isYours && now.timeIntervalSince($0.used) > LearnedStore.keepKnown }
        pending.removeAll { !$0.isYours && now.timeIntervalSince($0.used) > LearnedStore.keepPending }
        Self.limit(&known, LearnedStore.mostKnown)
        Self.limit(&pending, LearnedStore.mostPending)
    }

    private static func limit(_ words: inout [LearnedWord], _ most: Int) {
        let automatic = words.filter { !$0.isYours }
        guard automatic.count > most else { return }
        let gone = Set(automatic.sorted { $0.used > $1.used }.dropFirst(most).map(\.id))
        words.removeAll { gone.contains($0.id) }
    }
}
