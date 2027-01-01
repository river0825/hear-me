import Foundation

/// What a word sounds like. The recogniser writes names it does not know with other characters of the same sound
/// (霧嶺 → 物領), so names are looked for by sound and not by spelling. No model and no word list are involved.
enum Sound {
    struct Syllable: Hashable { var initial: Substring, final: Substring }

    struct Hit: Equatable {
        /// In characters of the text.
        var range: Range<Int>
        var heard: String
        /// 0: the same sound. Otherwise how many sounds differ, each by a pair that speech merges; for Latin letters how
        /// many letters.
        var differences: Int
    }

    // MARK: Chinese

    private static let initials = ["zh", "ch", "sh", "b", "p", "m", "f", "d", "t", "n", "l", "g", "k", "h", "j", "q", "x", "r", "z", "c", "s", "y", "w"]
    /// Characters whose other reading is common in names and everyday speech. The system only gives one.
    private static let otherReadings: [Character: [String]] = [
        "重": ["chong", "zhong"], "行": ["hang", "xing"], "樂": ["le", "yue"], "長": ["chang", "zhang"], "曾": ["zeng", "ceng"], "單": ["dan", "shan"],
        "會": ["hui", "kuai"], "調": ["diao", "tiao"], "傳": ["chuan", "zhuan"], "朝": ["chao", "zhao"], "藏": ["cang", "zang"], "解": ["jie", "xie"],
        "仇": ["chou", "qiu"], "葉": ["ye", "she"], "盛": ["sheng", "cheng"], "沈": ["shen", "chen"], "參": ["can", "shen"], "覺": ["jue", "jiao"],
    ]
    private static let lock = NSLock()
    private static var cache: [Character: [Syllable]] = [:]

    static func isHan(_ c: Character) -> Bool { c.unicodeScalars.allSatisfy { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) } }

    /// Every reading without its tone; empty when it is not a Chinese character.
    static func syllables(_ c: Character) -> [Syllable] {
        guard isHan(c) else { return [] }
        if let known = lock.withLock({ cache[c] }) { return known }
        let found = (otherReadings[c] ?? [latin(c)]).filter { !$0.isEmpty }.map { s -> Syllable in
            let n = initials.first { s.hasPrefix($0) }?.count ?? 0
            return Syllable(initial: s.prefix(n), final: s.dropFirst(n))
        }
        lock.withLock { cache[c] = found }
        return found
    }

    private static func latin(_ c: Character) -> String {
        let m = NSMutableString(string: String(c))
        guard CFStringTransform(m, nil, kCFStringTransformMandarinLatin, false) else { return "" }
        // Only the tone goes: ü is another vowel, not u with a mark.
        let plain = (m as String).lowercased().decomposedStringWithCanonicalMapping.unicodeScalars.filter { ![0x300, 0x301, 0x304, 0x30C].contains($0.value) }
        let s = String(String.UnicodeScalarView(plain)).precomposedStringWithCanonicalMapping.replacingOccurrences(of: "ü", with: "v")
        return s.allSatisfy { $0.isASCII && $0.isLetter } ? s : ""
    }

    private static let mergedInitials: [Set<Substring>] = [["zh", "z"], ["ch", "c"], ["sh", "s"], ["l", "n"]]
    private static let mergedFinals: [Set<Substring>] = [["in", "ing"], ["en", "eng"]]

    /// nil: another sound.
    private static func differences(_ a: Syllable, _ b: Syllable) -> Int? {
        var n = 0
        if a.initial != b.initial { guard mergedInitials.contains([a.initial, b.initial]) else { return nil }; n += 1 }
        if a.final != b.final { guard mergedFinals.contains([a.final, b.final]) else { return nil }; n += 1 }
        return n
    }

    static func differences(_ a: Character, _ b: Character) -> Int? {
        if a == b { return 0 }
        var best: Int?
        for x in syllables(a) { for y in syllables(b) { if let d = differences(x, y) { best = min(best ?? d, d) } } }
        return best
    }

    /// Two spellings of the same length that could be the same word; nil when they cannot.
    static func differences(_ a: String, _ b: String) -> Int? {
        let x = Array(a), y = Array(b)
        if x.allSatisfy(isHan), y.allSatisfy(isHan) {
            guard x.count == y.count, !x.isEmpty else { return nil }
            var n = 0
            for (p, q) in zip(x, y) { guard let d = differences(p, q) else { return nil }; n += d }
            return n
        }
        return latinDifferences(letters(a), letters(b))
    }

    private static func chineseHits(_ term: [Character], _ text: [Character]) -> [Hit] {
        guard !term.isEmpty, text.count >= term.count else { return [] }
        var out: [Hit] = [], i = 0
        while i + term.count <= text.count {
            var n: Int? = 0
            for (k, c) in term.enumerated() {
                guard let d = differences(c, text[i + k]) else { n = nil; break }
                n! += d
            }
            if let n { out.append(Hit(range: i..<i + term.count, heard: String(text[i..<i + term.count]), differences: n)); i += term.count } else { i += 1 }
        }
        return out
    }

    // MARK: Latin letters

    private static func isLatin(_ c: Character) -> Bool { c.isASCII && (c.isLetter || c.isNumber) }
    private static func letters(_ s: String) -> [Character] { Array(s.lowercased().filter(isLatin)) }

    /// A name may come out as two or three words, and with a few other letters: New Vora, Brandble.
    private static func latinDifferences(_ a: [Character], _ b: [Character]) -> Int? {
        if a == b { return a.isEmpty ? nil : 0 }
        // Another number is another thing: GPT 4 is not GPT 5.
        guard a.count >= 4, b.count >= 4, a[0] == b[0], a.filter(\.isNumber) == b.filter(\.isNumber) else { return nil }
        let d = TextRules.levenshtein(a, b)
        if CodeTerms.soundKey(String(a)) == CodeTerms.soundKey(String(b)), d <= 2 { return 1 }
        return d * 2 <= a.count ? max(d - 1, 1) : nil
    }

    private static func latinHits(_ term: String, _ text: [Character]) -> [Hit] {
        let want = letters(term)
        guard !want.isEmpty else { return [] }
        var words: [Range<Int>] = [], i = 0
        while i < text.count {
            guard isLatin(text[i]) else { i += 1; continue }
            let s = i
            while i < text.count, isLatin(text[i]) { i += 1 }
            words.append(s..<i)
        }
        var out: [Hit] = [], w = 0
        while w < words.count {
            var best: (Hit, Int)?
            for n in 1...3 where w + n <= words.count {
                let r = words[w].lowerBound..<words[w + n - 1].upperBound
                guard !text[r].contains(where: { !isLatin($0) && $0 != " " && $0 != "-" }) else { break }
                let heard = String(text[r])
                // Words that are all ordinary English were meant as they are.
                guard let d = latinDifferences(want, letters(heard)), d == 0 || words[w..<w + n].contains(where: { !CodeTerms.isEnglishWord(String(text[$0])) }) else { continue }
                if d < best?.0.differences ?? .max { best = (Hit(range: r, heard: heard, differences: d), n) }
            }
            if let (h, n) = best { out.append(h); w += n } else { w += 1 }
        }
        return out
    }

    // MARK: both

    /// Where `term` was said, whatever the characters. Chinese and Latin words; a mix only as it is written.
    static func hits(of term: String, in text: [Character]) -> [Hit] {
        let t = Array(term)
        if t.allSatisfy(isHan) { return chineseHits(t, text) }
        // With any other sign the letters alone are not the word: C++ is not c.
        return t.allSatisfy { isLatin($0) || $0 == " " || $0 == "-" || ($0.isLetter && !isHan($0)) } && t.contains(where: \.isLetter) ? latinHits(term, text) : []
    }

    /// The words of the dictionary that this sentence may contain.
    static func heard(_ words: [String], in text: String) -> [String] {
        let chars = Array(text)
        return words.filter { word in
            if text.range(of: word, options: .caseInsensitive) != nil { return true }
            let parts = runs(word)
            return !parts.isEmpty && parts.allSatisfy { !hits(of: $0, in: chars).isEmpty }
        }
    }

    /// "Kestrel 後台" → Kestrel, 後台.
    private static func runs(_ word: String) -> [String] {
        var out: [String] = [], last: Bool?
        for c in word {
            guard isHan(c) || c.isLetter || c.isNumber || (last == false && c == " ") else { last = nil; continue }
            let han = isHan(c)
            if han == last { out[out.count - 1].append(c) } else { out.append(String(c)) }
            last = han
        }
        return out.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

extension PolishRequest {
    /// The small model puts words from its prompt into sentences that have nothing to do with them, so it only gets
    /// those that sound like something in this one.
    var onlyHeard: PolishRequest {
        var r = self
        r.dictionary = Sound.heard(dictionary, in: raw)
        r.corrections = corrections.filter { !Sound.heard([$0.wrong, $0.right], in: raw).isEmpty }
        return r
    }
}
