import Foundation
import NaturalLanguage

/// One learned correction: the recognizer wrote `wrong`, the user meant `right`.
struct Correction: Codable, Identifiable, Equatable {
    var id = UUID()
    var wrong: String
    var right: String
    var count: Int = 1
    var date: Date = Date()
}

/// Pure helpers so the behaviour is unit-testable.
enum CorrectionRules {
    /// Single CJK characters or very short ASCII fragments are too dangerous to replace globally.
    static func isSafe(wrong: String) -> Bool {
        let w = wrong.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty else { return false }
        let ascii = w.allSatisfy { $0.isASCII }
        return ascii ? w.count >= 3 : w.count >= 2
    }

    /// Longest `wrong` first so "登入業面" wins over "登入業". Exact, case-sensitive, and never cutting through a
    /// word: "上麵→上面" must not touch "早上麵店", "以貼上→已貼上" must not touch "可以貼上".
    static func apply(_ text: String, corrections: [Correction]) -> (String, [Correction]) {
        var out = text
        var used: [Correction] = []
        for c in corrections.sorted(by: { $0.wrong.count > $1.wrong.count }) {
            guard isSafe(wrong: c.wrong), c.wrong != c.right, out.contains(c.wrong) else { continue }
            let next = replaceWholeWords(out, wrong: Array(c.wrong), right: Array(c.right))
            guard next != out else { continue }
            out = next
            used.append(c)
        }
        return (out, used)
    }

    private static func replaceWholeWords(_ text: String, wrong: [Character], right: [Character]) -> String {
        let t = Array(text)
        let inside = WordBreaker.insideWord(t)
        // When `right` contains `wrong` (登入→登入頁), text that is already right must stay as it is.
        let offsets = right.count > wrong.count
            ? (0...(right.count - wrong.count)).filter { Array(right[$0..<$0 + wrong.count]) == wrong } : []
        func alreadyRight(_ i: Int) -> Bool {
            offsets.contains { o in
                let s = i - o
                return s >= 0 && s + right.count <= t.count && Array(t[s..<s + right.count]) == right
            }
        }
        var out: [Character] = []
        var i = 0
        while i < t.count {
            let e = i + wrong.count
            if e <= t.count, t[i] == wrong[0], Array(t[i..<e]) == wrong, !inside.contains(i), !inside.contains(e), !alreadyRight(i) {
                out += right
                i = e
            } else {
                out.append(t[i])
                i += 1
            }
        }
        return String(out)
    }
}

/// Word segmentation with the system tokenizer, in character offsets. Punctuation and spaces are not words.
enum WordBreaker {
    static func words(_ chars: [Character]) -> [Range<Int>] {
        let s = String(chars)
        let t = NLTokenizer(unit: .word)
        t.string = s
        t.setLanguage(.traditionalChinese)
        var out: [Range<Int>] = []
        var pos = 0, idx = s.startIndex
        for r in t.tokens(for: s.startIndex..<s.endIndex) {
            let lo = pos + s.distance(from: idx, to: r.lowerBound)
            let hi = lo + s.distance(from: r.lowerBound, to: r.upperBound)
            pos = hi; idx = r.upperBound
            out.append(lo..<hi)
        }
        return out
    }

    /// Offsets that fall strictly inside a word.
    static func insideWord(_ chars: [Character]) -> Set<Int> {
        Set(words(chars).flatMap { $0.dropFirst() })
    }
}

/// Character-level diff that turns "what was pasted" vs "what the user fixed it to" into corrections.
enum TextDiff {
    struct Replacement: Equatable {
        var wrong: String
        var right: String
        /// Set when both characters are everyday words and only the sentence tells which one is meant.
        var contextual: Swap?
    }
    struct Swap: Equatable { var from: Character; var to: Character }

    /// Learning 他說→她說 would spoil every later sentence about a him.
    private static let soundAlikes: [Set<Character>] = ["他她它牠祂", "你妳", "在再", "的得地", "做作", "那哪", "有又", "帶戴", "是事", "會回", "買賣"].map(Set.init)

    private static func contextualSwap(_ a: ArraySlice<Character>, _ b: ArraySlice<Character>) -> Swap? {
        guard a.count == b.count else { return nil }
        return zip(a, b).first { x, y in x != y && soundAlikes.contains { $0.contains(x) && $0.contains(y) } }.map { Swap(from: $0, to: $1) }
    }

    enum Outcome: Equatable {
        case same
        case tooLong
        /// Words were only added or removed; that is not a recognition error.
        case onlyInsertDelete
        case onlyPunctuation
        /// Something was replaced, but it is too short to replace everywhere.
        case tooShort(String)
        case replacements([Replacement])
    }

    static let maxLength = 600

    static func replacements(old: String, new: String) -> [Replacement] {
        if case .replacements(let r) = compare(old: old, new: new) { return r.filter { $0.contextual == nil } }
        return []
    }

    /// One edit: a[del] became b[ins]. Either side may be empty.
    private struct Run { var del: Range<Int>; var ins: Range<Int> }

    static func compare(old: String, new: String) -> Outcome {
        let a = Array(old), b = Array(new)
        guard a != b else { return .same }
        guard a.count <= maxLength, b.count <= maxLength else { return .tooLong }
        let runs = editRuns(a, b)
        let real = runs.filter { !$0.del.isEmpty && !$0.ins.isEmpty }
        guard !real.isEmpty else { return .onlyInsertDelete }
        func hasWord(_ c: ArraySlice<Character>) -> Bool { c.contains { $0.isLetter || $0.isNumber } }
        let seeds = real.filter { hasWord(a[$0.del]) && hasWord(b[$0.ins]) }
        guard !seeds.isEmpty else { return .onlyPunctuation }

        // Grow every edit to whole words of the corrected sentence, so the pair works in other sentences too:
        // 的界麵→的介面 becomes 界麵→介面.
        let words = WordBreaker.words(b)
        var spans: [Range<Int>] = []
        for s in seeds {
            var span = s.ins
            for w in words where w.overlaps(s.ins) { span = min(span.lowerBound, w.lowerBound)..<max(span.upperBound, w.upperBound) }
            span = absorb(runs, into: wholeAsciiWord(b, span))
            if isSingleCJK(b[span]) || isSingleCJK(a[source(of: span, runs)]) { span = absorb(runs, into: withNeighbour(span, words)) }
            if let last = spans.last, span.lowerBound < last.upperBound {
                spans[spans.count - 1] = absorb(runs, into: min(last.lowerBound, span.lowerBound)..<max(last.upperBound, span.upperBound))
            } else {
                spans.append(span)
            }
        }
        var out: [Replacement] = []
        var short: String?
        for span in spans {
            var wrong = String(a[source(of: span, runs)]).trimmingCharacters(in: .whitespacesAndNewlines)
            var right = String(b[span]).trimmingCharacters(in: .whitespacesAndNewlines)
            // The tokenizer sometimes glues 的 to the next word; the pair would then only work after 的.
            if wrong.hasPrefix("的"), right.hasPrefix("的"), wrong.count >= 3, right.count >= 3 {
                wrong.removeFirst()
                right.removeFirst()
            }
            guard wrong != right, !right.isEmpty, wrong.count <= 30, right.count <= 30 else { continue }
            guard CorrectionRules.isSafe(wrong: wrong) else { short = short ?? wrong; continue }
            let swap = seeds.lazy.filter { belongs($0, span) }.compactMap { contextualSwap(a[$0.del], b[$0.ins]) }.first
            let r = Replacement(wrong: wrong, right: right, contextual: swap)
            if !out.contains(r) { out.append(r) }
        }
        if out.isEmpty { return short.map { .tooShort($0) } ?? .onlyInsertDelete }
        return .replacements(out)
    }

    private static func editRuns(_ a: [Character], _ b: [Character]) -> [Run] {
        var dp = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                dp[i][j] = a[i] == b[j] ? dp[i + 1][j + 1] + 1 : max(dp[i + 1][j], dp[i][j + 1])
            }
        }
        var i = 0, j = 0
        var runs: [Run] = []
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, a[i] == b[j] { i += 1; j += 1; continue }
            let i0 = i, j0 = j
            while i < a.count || j < b.count {
                if i < a.count, j < b.count, a[i] == b[j] { break }
                if j < b.count, i >= a.count || dp[i][j + 1] >= dp[i + 1][j] { j += 1 } else { i += 1 }
            }
            runs.append(Run(del: i0..<i, ins: j0..<j))
        }
        return runs
    }

    /// Runs that belong to a span of b: overlapping it, or a pure deletion strictly inside it.
    private static func belongs(_ r: Run, _ span: Range<Int>) -> Bool {
        r.ins.isEmpty ? span.lowerBound < r.ins.lowerBound && r.ins.lowerBound < span.upperBound : r.ins.overlaps(span)
    }

    private static func absorb(_ runs: [Run], into span: Range<Int>) -> Range<Int> {
        runs.filter { belongs($0, span) }.reduce(span) { min($0.lowerBound, $1.ins.lowerBound)..<max($0.upperBound, $1.ins.upperBound) }
    }

    /// The part of a that became b[span]. `span` must already contain every run it touches.
    private static func source(of span: Range<Int>, _ runs: [Run]) -> Range<Int> {
        let before = runs.last { $0.ins.upperBound <= span.lowerBound && !belongs($0, span) }
        let lo = (before?.del.upperBound ?? 0) + span.lowerBound - (before?.ins.upperBound ?? 0)
        guard let last = runs.last(where: { belongs($0, span) }) else { return lo..<(lo + span.count) }
        return lo..<(last.del.upperBound + span.upperBound - last.ins.upperBound)
    }

    private static func wholeAsciiWord(_ b: [Character], _ span: Range<Int>) -> Range<Int> {
        func isWordChar(_ c: Character) -> Bool { c.isASCII && (c.isLetter || c.isNumber) }
        var lo = span.lowerBound, hi = span.upperBound
        while lo > 0, isWordChar(b[lo]), isWordChar(b[lo - 1]) { lo -= 1 }
        while hi < b.count, isWordChar(b[hi - 1]), isWordChar(b[hi]) { hi += 1 }
        return lo..<hi
    }

    private static func isSingleCJK(_ s: ArraySlice<Character>) -> Bool {
        let w = s.filter { !$0.isWhitespace }
        return w.count == 1 && !w[0].isASCII
    }

    /// A one-character word is joined with the longer word next to it (left on a tie); with both when both are
    /// one character long.
    private static func withNeighbour(_ span: Range<Int>, _ words: [Range<Int>]) -> Range<Int> {
        let left = words.last { $0.upperBound == span.lowerBound }
        let right = words.first { $0.lowerBound == span.upperBound }
        let l = left?.count ?? 0, r = right?.count ?? 0
        if max(l, r) >= 2 {
            return l >= r ? left!.lowerBound..<span.upperBound : span.lowerBound..<right!.upperBound
        }
        return (left?.lowerBound ?? span.lowerBound)..<(right?.upperBound ?? span.upperBound)
    }
}

/// What the "改上一句" panel can do with the user's edit.
enum FixPlan: Equatable {
    struct Item: Equatable {
        var wrong: String
        var right: String
        /// Set when the edit undoes something learned earlier: remember nothing, drop that one.
        var forget: Correction?
    }
    case unchanged, empty, tooLong, onlyInsertDelete, onlyPunctuation, tooMany
    /// Only the prompt titles changed, or the sentence is a translation: neither is a misheard word.
    case onlyTitles, translation
    case tooShort(String)
    case contextual(TextDiff.Swap)
    case items([Item])

    static let maxItems = 5

    static func make(old: String, new: String, known: [Correction], translated: Bool = false) -> FixPlan {
        if new.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .empty }
        if translated, old != new { return .translation }
        // Moving a sentence from 背景 to 限制 must not teach "背景 → 限制".
        let edited = old != new
        let old = PromptText.withoutTitles(old), new = PromptText.withoutTitles(new)
        if edited, old == new { return .onlyTitles }
        switch TextDiff.compare(old: old, new: new) {
        case .same: return .unchanged
        case .tooLong: return .tooLong
        case .onlyInsertDelete: return .onlyInsertDelete
        case .onlyPunctuation: return .onlyPunctuation
        case .tooShort(let w): return .tooShort(w)
        case .replacements(let r):
            let items = r.compactMap { pair -> Item? in
                let undone = known.first { k in
                    pair.wrong.contains(k.right) && pair.wrong.replacingOccurrences(of: k.right, with: k.wrong) == pair.right
                }
                if undone == nil, pair.contextual != nil { return nil }
                return Item(wrong: pair.wrong, right: pair.right, forget: undone)
            }
            if items.isEmpty, let swap = r.first?.contextual { return .contextual(swap) }
            return items.count > maxItems ? .tooMany : .items(items)
        }
    }

    var hint: String {
        switch self {
        case .unchanged: return "直接改上面的錯字，以後會自動換掉。已貼上的那句不會變。"
        case .empty: return "沒有文字。按 ⌘Z 復原。"
        case .tooLong: return "這句太長，不會記住，仍可複製整句。"
        case .onlyInsertDelete: return "只加字或刪字不會記住，仍可複製整句。"
        case .onlyPunctuation: return "只改標點不會記住，仍可複製整句。"
        case .onlyTitles: return "只改標題不會記住，仍可複製整句。"
        case .translation: return "這是翻譯，改了不會記住，仍可複製整句。"
        case .tooMany: return "改動太多，不會記住，仍可複製整句。"
        case .tooShort(let w): return "「\(w)」太短，記了會誤改別的地方，所以不會記。"
        case .contextual(let s): return "「\(s.from)」和「\(s.to)」記了會誤改別的句子，所以不會記，仍可複製整句。"
        case .items: return ""
        }
    }

    var items: [Item] { if case .items(let i) = self { return i } else { return [] } }
    var canSubmit: Bool { self != .unchanged && self != .empty }
}

/// Persistent store, JSON on disk next to the history file.
final class CorrectionStore: ObservableObject {
    static let shared = CorrectionStore()
    @Published private(set) var items: [Correction] = []
    let url: URL

    init(url: URL? = nil) {
        if let url {
            self.url = url
        } else {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("HearMe", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.url = dir.appendingPathComponent("corrections.json")
        }
        load()
    }

    /// There is a file and it cannot be read. It is left as it is: saving would put an almost empty list over it.
    private(set) var isBroken = false

    func load() {
        isBroken = false
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url), let saved = try? dec.decode([Correction].self, from: data) else { isBroken = true; return }
        items = saved
    }

    /// Either in memory and on disk, or nowhere. False: not saved.
    @discardableResult
    func change(_ body: (inout [Correction]) -> Void) -> Bool {
        guard !isBroken else { return false }
        var new = items
        body(&new)
        guard new != items else { return true }
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.prettyPrinted]
        guard let data = try? enc.encode(new), (try? data.write(to: url, options: .atomic)) != nil else { return false }
        items = new
        return true
    }

    /// Returns false when the pair is rejected as unsafe, or could not be saved.
    @discardableResult
    func learn(wrong: String, right: String) -> Bool {
        let w = wrong.trimmingCharacters(in: .whitespacesAndNewlines)
        let r = right.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CorrectionRules.isSafe(wrong: w), !r.isEmpty, w != r else { return false }
        return change { items in
            if let i = items.firstIndex(where: { $0.wrong == w }) {
                items[i].right = r; items[i].count += 1; items[i].date = Date()
            } else {
                items.append(Correction(wrong: w, right: r))
            }
        }
    }

    /// False: at least one was not saved.
    @discardableResult
    func commit(_ items: [FixPlan.Item]) -> Bool {
        items.reduce(true) { ok, i in
            (i.forget.map { remove(id: $0.id) } ?? learn(wrong: i.wrong, right: i.right)) && ok
        }
    }

    @discardableResult
    func remove(id: UUID) -> Bool { change { $0.removeAll { $0.id == id } } }

    func apply(_ text: String) -> (String, [Correction]) { CorrectionRules.apply(text, corrections: items) }

    /// Words worth biasing the recognizer toward.
    var rightSides: [String] { Array(Set(items.map(\.right))) }
}
