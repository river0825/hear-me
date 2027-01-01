import CryptoKit
import Foundation

/// A name or term the user says, and the little that tells when it is meant. No sentence and no sound is kept.
struct LearnedWord: Codable, Identifiable, Equatable {
    enum Source: String, Codable { case fixed, edited, said, added }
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

    init(text: String, source: Source, date: Date) { (self.text, self.source, used) = (text, source, date) }

    static let mostApps = 5, mostNear = 8

    mutating func seen(app: String?, near topics: [String], now: Date) {
        if !Calendar.current.isDate(now, inSameDayAs: used) { days += 1 }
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

    static func apply(_ text: String, words: [LearnedWord], app: String?, now: Date = Date()) -> (text: String, swaps: [Swap]) {
        guard !words.isEmpty, !text.isEmpty else { return (text, []) }
        let chars = Array(text)
        let known = Set(words.map(\.text))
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
                guard !cuts, let need = need(w.text, h.differences, isWords: isWords), evidence >= need else { continue }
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
    static let mostKnown = 300, mostPending = 100
    static let keepKnown: TimeInterval = 180 * 86_400, keepPending: TimeInterval = 30 * 86_400
    static let editsNeeded = 2, askAfter = 3, askAfterDays = 2

    @Published private(set) var known: [LearnedWord] = []
    @Published private(set) var pending: [LearnedWord] = []
    /// Salted hashes of words the user deleted.
    private var forgotten: Set<String> = []
    private var salt = UUID().uuidString
    let url: URL

    private struct File: Codable { var known: [LearnedWord], pending: [LearnedWord], forgotten: [String], salt: String }

    init(url: URL? = nil) {
        if let url { self.url = url } else {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("HearMe", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.url = dir.appendingPathComponent("learned.json")
        }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: self.url), let f = try? dec.decode(File.self, from: data) else { return }
        (known, pending, forgotten, salt) = (f.known, f.pending, Set(f.forgotten), f.salt)
    }

    private func save() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(File(known: known, pending: pending, forgotten: forgotten.sorted(), salt: salt)) else { return }
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func hash(_ word: String) -> String {
        SHA256.hash(data: Data((salt + word.lowercased()).utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: learning

    /// The user said so in "改這句": known at once. Returns the words that are new.
    @discardableResult
    func fixed(old: String, new: String, app: String?, now: Date = Date()) -> [String] {
        learn(Words.learnable(old: old, new: new), in: new, app, .fixed, now)
    }

    /// The user changed the pasted text in the app. Input methods offer wrong characters too, so once is not enough.
    @discardableResult
    func edited(old: String, new: String, app: String?, now: Date = Date()) -> [String] {
        learn(Words.learnable(old: old, new: new), in: new, app, .edited, now)
    }

    private func learn(_ edits: [Words.Edit], in sentence: String, _ app: String?, _ source: LearnedWord.Source, _ now: Date) -> [String] {
        var new: [String] = []
        let topics = Words.topics(of: sentence)
        for e in edits where !forgotten.contains(hash(e.word)) {
            if let i = known.firstIndex(where: { $0.text == e.word }) {
                known[i].seen(app: app, near: topics, now: now)
                // Heard that way again, and it was this word after all.
                known[i].keep.removeAll { $0 == e.heard }
                continue
            }
            let at = pending.firstIndex { $0.text == e.word }
            let before = at.map { pending[$0] }
            var w = before ?? LearnedWord(text: e.word, source: source, date: now)
            if before != nil { w.seen(app: app, near: topics, now: now) } else { w.remember(app: app, near: topics) }
            w.keep.removeAll { $0 == e.heard }
            let sure = source == .fixed || before?.source == .edited
            w.source = source
            if sure {
                if let at { pending.remove(at: at) }
                known.append(w)
                new.append(w.text)
            } else if let at { pending[at] = w } else { pending.append(w) }
        }
        trim()
        save()
        return new
    }

    /// A dictation as it was pasted. Known words learn where they are used; unknown ones are counted, no more.
    func said(_ text: String, app: String?, now: Date = Date()) {
        guard !Words.isPrivate(text) else { return }
        let topics = Words.topics(of: text)
        var changed = false
        for i in known.indices where text.contains(known[i].text) {
            known[i].seen(app: app, near: topics, now: now)
            changed = true
        }
        for w in Words.unknown(in: text) where !known.contains(where: { $0.text.contains(w) || w.contains($0.text) }) && !forgotten.contains(hash(w)) {
            if let i = pending.firstIndex(where: { $0.text == w }) { pending[i].seen(app: app, near: topics, now: now) } else {
                var new = LearnedWord(text: w, source: .said, date: now)
                new.remember(app: app, near: topics)
                pending.append(new)
            }
            changed = true
        }
        guard changed else { return }
        trim()
        save()
    }

    // MARK: asking

    /// Words the user should look at, those that sound the same together, the most used first.
    func toConfirm(now: Date = Date()) -> [[LearnedWord]] {
        var groups: [[LearnedWord]] = []
        for w in pending.sorted(by: { ($0.count, $1.text) > ($1.count, $0.text) }) {
            if let i = groups.firstIndex(where: { Sound.differences($0[0].text, w.text) == 0 }) { groups[i].append(w) } else { groups.append([w]) }
        }
        return groups.filter { g in
            g.contains { $0.source != .said } || (g.map(\.count).reduce(0, +) >= Self.askAfter && g.map(\.days).max()! >= Self.askAfterDays)
        }
    }

    /// The user says how it is spelled: one of the group, or something else.
    @discardableResult
    func confirm(_ group: [LearnedWord], as text: String, now: Date = Date()) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Words.canLearn(text) else { return false }
        var w = known.first { $0.text == text } ?? LearnedWord(text: text, source: .added, date: now)
        for g in group {
            for (app, n) in g.apps { w.apps[app, default: 0] += n }
            w.remember(app: nil, near: Array(g.near.keys))
        }
        (w.source, w.used, w.keep) = (.added, now, [])
        let ids = Set(group.map(\.id))
        pending.removeAll { ids.contains($0.id) || $0.text == text }
        known.removeAll { $0.text == text }
        known.append(w)
        forgotten.remove(hash(text))
        trim()
        save()
        return true
    }

    @discardableResult
    func add(_ text: String, now: Date = Date()) -> Bool { confirm([], as: text, now: now) }

    /// Another spelling for a word that is known.
    @discardableResult
    func rename(_ id: UUID, to text: String, now: Date = Date()) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let old = known.first(where: { $0.id == id }), Words.canLearn(text) else { return false }
        guard old.text != text else { return true }
        known.removeAll { $0.id == id }
        return confirm([old], as: text, now: now)
    }

    // MARK: forgetting

    /// 改回: this spelling is left alone from now on, and after the second time so is the word.
    func takenBack(_ swaps: [LearnedRules.Swap]) {
        for s in swaps {
            guard let i = known.firstIndex(where: { $0.text == s.written }) else { continue }
            if !known[i].keep.contains(s.heard) { known[i].keep.append(s.heard) }
            guard known[i].keep.count >= 2 else { continue }
            var w = known.remove(at: i)
            w.source = .fixed       // so that it is asked about, not just counted
            pending.append(w)
        }
        save()
    }

    /// Deleted by the user, so it is not learned again by itself.
    func remove(_ id: UUID) {
        for w in known + pending where w.id == id { forgotten.insert(hash(w.text)) }
        known.removeAll { $0.id == id }
        pending.removeAll { $0.id == id }
        save()
    }

    func removeAll() {
        (known, pending, forgotten, salt) = ([], [], [], UUID().uuidString)
        save()
    }

    func forgetOld(now: Date = Date()) {
        let k = known.count, p = pending.count
        known.removeAll { now.timeIntervalSince($0.used) > Self.keepKnown }
        pending.removeAll { now.timeIntervalSince($0.used) > Self.keepPending }
        if known.count != k || pending.count != p { save() }
    }

    private func trim() {
        if known.count > Self.mostKnown { known = Array(known.sorted { $0.used > $1.used }.prefix(Self.mostKnown)) }
        if pending.count > Self.mostPending { pending = Array(pending.sorted { $0.used > $1.used }.prefix(Self.mostPending)) }
    }
}
