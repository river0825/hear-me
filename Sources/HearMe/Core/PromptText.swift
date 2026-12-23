import Foundation

enum PromptSection: String, CaseIterable {
    case goal, context, constraint, verify

    func title(english: Bool) -> String {
        switch self {
        case .goal: return english ? "Goal: " : "目標："
        case .context: return english ? "Context: " : "背景："
        case .constraint: return english ? "Constraints: " : "限制："
        case .verify: return english ? "Verify: " : "驗收："
        }
    }
}

struct PromptLine: Equatable {
    var text: String
    var section: PromptSection?
    /// English was asked for, but this sentence stayed as it was said.
    var untranslated = false
}

/// A dictated request to a coding assistant, sentence by sentence. Every sentence is the speaker's own.
struct PromptDraft: Equatable {
    var lines: [PromptLine]
    /// English was asked for.
    var english = false
    var usedModel = true
    /// Which language the titles are in.
    var englishTitles = false

    /// Titles are only worth their space with two sentences of two kinds.
    var isSectioned: Bool {
        lines.count >= 2 && lines.allSatisfy { $0.section != nil } && Set(lines.map(\.section)).count >= 2
    }

    /// One entry per section with its title, or a single entry.
    var rows: [String] {
        guard isSectioned else { return [PromptText.join(lines.map(\.text))] }
        return PromptSection.allCases.compactMap { section in
            let mine = lines.filter { $0.section == section }.map(\.text)
            return mine.isEmpty ? nil : section.title(english: englishTitles) + PromptText.join(mine)
        }
    }

    /// Terminals get one line: Claude Code folds a paste of several lines, and a shell might run them.
    func text(oneLine: Bool) -> String { rows.joined(separator: oneLine ? " | " : "\n") }

    var untranslated: [String] { lines.filter(\.untranslated).map(\.text) }

    func mapText(_ f: (String) -> String) -> PromptDraft {
        var d = self
        for i in d.lines.indices { d.lines[i].text = f(d.lines[i].text) }
        return d
    }
}

/// The parts of prompt building that need no model, so they can be tested exactly.
enum PromptText {
    static func hasHan(_ s: String) -> Bool { s.range(of: "\\p{Han}", options: .regularExpression) != nil }
    static func content(_ s: String) -> [Character] { s.filter { $0.isLetter || $0.isNumber }.map { Character($0.lowercased()) } }

    /// "git status" or "yes, go on": no sentence to build, and a full stop would break a command.
    static func isShortCommand(_ s: String) -> Bool {
        !hasHan(s) && s.split(whereSeparator: \.isWhitespace).count <= 8
    }

    static func join(_ sentences: [String]) -> String {
        sentences.reduce(into: "") { out, s in
            if let a = out.last, let b = s.first, a.isASCII || b.isASCII, !"。？！；：，".contains(a) { out += " " }
            out += s
        }
    }

    // MARK: fillers

    /// Only what is certainly not content, because nothing after this step puts a word back.
    static func tidy(_ raw: String) -> String {
        var s = TextRules.basicCleanup(raw)
        guard hasHan(s) else { return s }
        s = s.replacingOccurrences(of: "[，,、\\s]*[呃嗯]+[，,、\\s]*", with: " ", options: .regularExpression)
        for w in ["我們", "那個", "這個", "就是", "然後", "因為", "所以", "可以", "我想"] {
            s = s.replacingOccurrences(of: "\(w)(?:[，,、\\s]*\(w))+", with: w, options: .regularExpression)
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 那個 in front of a noun points at something (那個按鈕), so it only goes before a pronoun or a pause.
    static func dropLeadIn(_ sentence: String) -> String {
        if !hasHan(sentence) { return sentence.replacingOccurrences(of: "^(?i:(?:and |so )?then |and |so )(?=\\S)", with: "", options: .regularExpression) }
        var s = sentence
        while true {
            let next = s.replacingOccurrences(of: "^(?:[，,、。\\s]+|那個(?=[，,、\\s]*(?:我|你|就是|幫))|那個[，,、\\s]+(?=\\p{Han})|然後(?!再)|(?:就是說|所以說)(?=[，,、\\s]))",
                                              with: "", options: .regularExpression)
            guard next != s, !content(next).isEmpty else { return s }
            s = next
        }
    }

    // MARK: sentences

    /// Long dictations go to the model in parts; in one piece it silently leaves sentences out.
    static func chunks(_ text: String, limit: Int = 220) -> [String] {
        guard text.count > limit else { return [text] }
        var out: [String] = [], rest = Substring(text)
        while rest.count > limit {
            let window = rest.prefix(limit)
            let cut = ["。？！?!\n", "，；,;", " "].lazy.compactMap { marks in
                window.lastIndex { marks.contains($0) }.flatMap { rest.distance(from: rest.startIndex, to: $0) >= limit / 4 ? $0 : nil }
            }.first
            guard let cut else { break }
            out.append(String(rest[...cut]))
            rest = rest[rest.index(after: cut)...]
        }
        if !content(String(rest)).isEmpty { out.append(String(rest)) }
        return out
    }

    /// Cuts `raw` where the model put sentence breaks. The words always come from `raw`: a sentence the model
    /// dropped or changed stays, as a sentence of its own.
    static func split(_ raw: String, proposed: [String]) -> [String] {
        let chars = Array(raw)
        let at = chars.indices.filter { chars[$0].isLetter || chars[$0].isNumber }
        let key = at.map { Character(chars[$0].lowercased()) }
        guard !key.isEmpty else { return [] }

        var pieces: [(range: Range<Int>, model: String?)] = []
        var cursor = 0
        for p in proposed {
            let want = content(p)
            guard !want.isEmpty, want.count <= key.count - cursor,
                  let hit = (cursor...(key.count - want.count)).first(where: { Array(key[$0..<$0 + want.count]) == want }) else { continue }
            if hit > cursor { pieces.append((cursor..<hit, nil)) }
            pieces.append((hit..<hit + want.count, p))
            cursor = hit + want.count
        }
        if cursor < key.count { pieces.append((cursor..<key.count, nil)) }

        // One or two stray characters are not a sentence.
        var merged: [(range: Range<Int>, model: String?)] = []
        for p in pieces {
            if p.model == nil, p.range.count < 3, let last = merged.popLast() {
                merged.append((last.range.lowerBound..<p.range.upperBound, nil))
            } else { merged.append(p) }
        }
        return merged.flatMap { piece -> [String] in
            var lo = at[piece.range.lowerBound], hi = at[piece.range.upperBound - 1]
            // Symbols that belong to the first and last word: --verbose, ./run.sh, C++.
            let floor = piece.range.lowerBound == 0 ? 0 : at[piece.range.lowerBound - 1] + 1
            while lo > floor, "-./~$@#_`\"'「『（(<[{".contains(chars[lo - 1]) { lo -= 1 }
            let ceiling = piece.range.upperBound == at.count ? chars.count : at[piece.range.upperBound]
            while hi + 1 < ceiling, "。？！?!.+#%`\"'」』）)>]}".contains(chars[hi + 1]) { hi += 1 }
            let slice = String(chars[lo...hi])
            if let model = piece.model { return clauses(punctuate(slice, like: model)).map(finish).map { capitalized($0, like: model) } }
            return sentencesByPunctuation(slice)
        }
    }

    /// The model tends to leave two requests in one sentence. A clause that opens like a request is its own.
    static func clauses(_ sentence: String) -> [String] {
        let cue = "還有|但是?|先不要|不要|別|不能|不准|不可以|只能|最後|改完|做完|然後(?:再)?(?:跑|確認|檢查|測)|記得|我想要?|我希望|幫我|請"
        return sentence.replacingOccurrences(of: "(?<=[，,；;])\\s*(?=(?:\(cue)))|(?<=[\\p{Han}A-Za-z0-9]{4})\\s*(?=先不要)|(?<=好了)[，,\\s]*(?=還有|不要|最後|然後)", with: "\u{0}", options: .regularExpression)
            .split(separator: "\u{0}").map(String.init).filter { !content($0).isEmpty }
    }

    private static func capitalized(_ s: String, like model: String) -> String {
        guard !hasHan(s), let first = s.first, first.isLowercase, model.first?.isUppercase == true else { return s }
        let word = String(s.prefix { $0.isLetter })
        guard word != "git", !CodeTerms.hasInnerCapital(word), CodeTerms.isEnglishWord(word) else { return s }
        return first.uppercased() + s.dropFirst()
    }

    /// For text the model did not split: only its own punctuation counts.
    static func sentencesByPunctuation(_ s: String) -> [String] {
        s.replacingOccurrences(of: "(?<=[。？！])|(?<=[?!.])\\s+(?=[A-Z])|\\n+", with: "\u{0}", options: .regularExpression)
            .split(separator: "\u{0}").map(String.init).filter { !content($0).isEmpty }.map(finish)
    }

    /// Takes only punctuation from the model's version, and only where the speaker's text has none.
    static func punctuate(_ raw: String, like model: String) -> String {
        func gaps(_ s: String) -> (letters: [Character], after: [String]) {
            var letters: [Character] = [], after = [""]
            for c in s { if c.isLetter || c.isNumber { letters.append(c); after.append("") } else { after[after.count - 1].append(c) } }
            return (letters, after)
        }
        let r = gaps(raw), m = gaps(model)
        guard r.letters.count == m.letters.count else { return raw }
        var out = r.after[0]
        for i in r.letters.indices {
            out.append(r.letters[i])
            let mine = r.after[i + 1]
            let next = i + 1 < r.letters.count ? r.letters[i + 1] : nil
            if mine.contains(where: { !$0.isWhitespace }) { out += mine }
            else if let mark = m.after[i + 1].first(where: { "，、：；？！。".contains($0) }), hasHan(raw) { out.append(mark) }
            else if let mark = m.after[i + 1].first(where: { ",;:?!".contains($0) }), !hasHan(raw) { out.append(mark); out += mine }
            else if let next, !r.letters[i].isASCII, !next.isASCII { continue }     // the recognizer's pause
            else { out += mine }
        }
        return out
    }

    /// Ends with a full stop unless it already ends with something.
    static func finish(_ sentence: String) -> String {
        var s = dropLeadIn(sentence.trimmingCharacters(in: .whitespacesAndNewlines))
        while let c = s.last, "，,、；;：:".contains(c) || c.isWhitespace { s.removeLast() }
        guard let last = s.last, !"。？！?!….".contains(last) else { return s }
        return s + (hasHan(s) ? "。" : ".")
    }

    // MARK: sections

    /// Wording that settles the section. The model is only asked about the rest: it called "我現在在做…" a goal.
    static func section(of sentence: String) -> PromptSection? {
        var s = sentence.lowercased()
        s = s.replacingOccurrences(of: "^(?:還有|但是?|而且|另外|最後|然後|再|記得|改完|做完|之後|and |but |then |also |finally |after that |[，,、\\s])+", with: "", options: .regularExpression)
        func opens(_ p: String) -> Bool { s.range(of: "^(?:\(p))", options: .regularExpression) != nil }
        func has(_ p: String) -> Bool { s.range(of: p, options: .regularExpression) != nil }
        if opens("(?:請|先|千萬)*(?:不要|別(?!的|人)|不能|不准|不可以|只能|禁止)|(?:please )?(?:don'?t|do not|never|only use|must not|avoid)\\b") { return .constraint }
        if has("(?:不要|不能|不准|不可以)(?:改|動|加|刪|碰|升級)") && !has("為什麼|幫我") { return .constraint }
        if !has("為什麼|why"), opens("(?:要|幫我|請)*(?:再)?(?:確認|驗證|跑(?:一下|一次|過)?\\s*(?:測試|[a-z./])|測試一下|測一下)|(?:please )?(?:run|verify|make sure|confirm|check that)\\b") { return .verify }
        if opens("(?:請|麻煩|幫我|我想要?|我要|我希望|希望|我需要|需要|把|加(?:一個|上)|新增|修掉|修好)|i(?: want| need|'d like| would like)|(?:please|can you|could you|help me|add|fix|change|create|implement)\\b") { return .goal }
        if opens("(?:是不是|為什麼|怎麼|有沒有|能不能|why|what|how|is it|does it)") { return .goal }
        // How it misbehaves now.
        if !has("幫我|想要?|希望|為什麼|不要|不能|如果|確認|want|should"),
           has("(?:卡住|閃退|當掉|當機|很慢|變慢|失敗|壞了|壞掉|沒反應|沒有反應|跑不起來|不見了?|報錯|出錯|不對)了?。?$|(?:does nothing|crashe?s|freezes|is slow|fails|is broken|(?:doesn't|does not) work)\\.?$") { return .context }
        if !has("幫我|想要|希望"), opens("(?:我)?(?:現在|目前|正在)|剛剛|昨天|今天|因為|原本|之前|i'?m |i am |currently|right now|at the moment") { return .context }
        return nil
    }

    // MARK: self-corrections

    static let correctionMarker = "(?:說錯了?|講錯了?|更正|不對)"
    private static let numerals = "0-9零一二兩三四五六七八九十百千半"

    /// Where the speaker takes something back: "三點不對四點". "金額不對" is a bug report, not a correction.
    static func correction(in s: String) -> (before: String, after: String)? {
        guard let m = s.range(of: "[，,、\\s啊]*\(correctionMarker)[，,、。\\s啊]*", options: .regularExpression) else { return nil }
        let before = String(s[..<m.lowerBound]), after = String(s[m.upperBound...])
        let b = content(before), a = content(after)
        guard b.count >= 2, a.count >= 2 else { return nil }
        let restarts = after.range(of: "^(?:改成|應該|是|我是說|[\(numerals)])", options: .regularExpression) != nil
            || String(b).contains(String(a.prefix(2)))
            || (after.first!.isASCII && before.last!.isASCII)
        return restarts ? (before, after) : nil
    }

    static func startsWithCorrection(_ s: String) -> Bool {
        s.range(of: "^[，,、\\s]*(?:啊[，,、\\s]*)?\(correctionMarker)", options: .regularExpression) != nil
    }

    /// The rewrite may only leave words out, and must keep what was said after the correction.
    static func acceptsCorrection(_ original: String, _ rewritten: String) -> Bool {
        guard let c = correction(in: original) else { return false }
        var pool: [Character: Int] = [:]
        for ch in content(original) { pool[ch, default: 0] += 1 }
        for ch in content(rewritten) {
            guard let n = pool[ch], n > 0 else { return false }
            pool[ch] = n - 1
        }
        guard rewritten.range(of: correctionMarker, options: .regularExpression) == nil else { return false }
        let core = c.after.replacingOccurrences(of: "^(?:改成|應該是|應該|我是說|是)+", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?:好了|吧|啦|喔)?[。！？.]*$", with: "", options: .regularExpression)
        guard String(content(rewritten)).contains(String(content(core))) else { return false }
        // What was taken back is short. Losing more than that means losing part of the request.
        let kept = content(rewritten).count, whole = content(original).count
        return whole - kept <= content(core).count + 6
    }

    // MARK: translation

    static func number(_ han: String) -> Int? {
        let digits: [Character: Int] = ["零": 0, "一": 1, "二": 2, "兩": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        if han.count == 1, let d = digits[han.first!] { return d }
        let p = han.split(separator: "十", omittingEmptySubsequences: false)
        guard p.count == 2, p[0].count <= 1, p[1].count <= 1 else { return nil }
        guard let tens = p[0].isEmpty ? 1 : digits[p[0].first!], let ones = p[1].isEmpty ? 0 : digits[p[1].first!] else { return nil }
        return tens * 10 + ones
    }

    /// What has to be in the translation: names, commands, digits and quantities.
    static func mustKeep(_ line: String) -> [[String]] {
        var out = CodeTerms.latinTokens(line).map { [$0.lowercased()] }
        let words = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
        let ns = line as NSString
        let regex = try! NSRegularExpression(pattern: "([二兩三四五六七八九十]{1,3})(?=[個次秒天週頁筆行種倍位]|分鐘|小時|個月)")
        for m in regex.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
            guard let n = number(ns.substring(with: m.range)) else { continue }
            out.append(["\(n)"] + (n < words.count ? [words[n]] : []) + (n == 2 ? ["both", "twice"] : []))
        }
        return out
    }

    static func missing(in translation: String, from line: String) -> [String] {
        let t = translation.lowercased()
        return mustKeep(line).filter { options in !options.contains { t.contains($0) } }.map { $0[0] }
    }

    static func acceptsTranslation(_ english: String, of line: String) -> Bool {
        !english.isEmpty && !hasHan(english) && !english.contains("\n") && missing(in: english, from: line).isEmpty
            && english.range(of: "\\b(?:Line|Kind|Translation|Message):", options: .regularExpression) == nil
            && english.count <= line.count * 6 + 60
    }

    // MARK: titles

    private static let titleRegex: NSRegularExpression = {
        let titles = PromptSection.allCases.flatMap { [$0.title(english: false), $0.title(english: true).trimmingCharacters(in: .whitespaces)] }
        return try! NSRegularExpression(pattern: "(?:^| \\| )(?:\(titles.joined(separator: "|"))) ?", options: .anchorsMatchLines)
    }()

    /// The user's own words without the titles, so moving a sentence to another section teaches nothing.
    static func withoutTitles(_ text: String) -> String {
        titleRegex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "")
    }
}
