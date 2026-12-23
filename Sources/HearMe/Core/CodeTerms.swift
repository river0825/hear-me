import Foundation

/// Keeps file names, identifiers and commands exactly as spoken, and turns the way people say them
/// ("order underscore id", "index 點 ts", "get user profile") into the way they are written.
enum CodeTerms {
    // MARK: spoken symbols

    private static let extensions = "tsx|ts|jsx|json|js|py|swift|md|yaml|yml|css|html"
    /// Only heard with the English word: in Chinese 點 also means "click" (在 console 點 log).
    private static let dotOnlyExtensions = "log|lock|env|go|sh|rs|java|kt|sql|txt|toml|plist|csv|vue|png|svg"

    static func spokenSymbols(_ text: String) -> String {
        guard text.contains(where: { $0.isASCII && $0.isLetter }) else { return text }
        var s = text
        s = s.replacingOccurrences(of: "(?i)(?<=[A-Za-z0-9])\\s*(?:\\bunderscore\\b|底線)\\s*(?=[A-Za-z0-9])", with: "_", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)\\bdash[\\s-]+dash\\s+(?=[a-z])", with: "--", options: .regularExpression)
        s = lowercasedExtension(s, "(?i)(?<=[A-Za-z_])\\s*\\bdot\\s+(\(extensions)|\(dotOnlyExtensions))(?![A-Za-z0-9])")
        // "Chrome 點 CSS" is a click; "App 點 tsx" and "index 點 ts" are files.
        s = lowercasedExtension(s, "(?i)(?<=[A-Za-z_])\\s*點\\s*(tsx|jsx|swift|md)(?![A-Za-z0-9])")
        s = lowercasedExtension(s, "(?<=(?<![A-Za-z0-9_])[a-z][A-Za-z0-9_]{0,40})\\s*點\\s*((?i:\(extensions)))(?![A-Za-z0-9])")
        // The recognizer hears npm as MPM.
        s = s.replacingOccurrences(of: "(?i)\\bmpm(?=\\s+(?:run|install|test|ci|start|publish|audit|update)\\b)", with: "npm", options: .regularExpression)
        return s
    }

    private static func lowercasedExtension(_ s: String, _ pattern: String) -> String {
        let regex = try! NSRegularExpression(pattern: pattern)
        let out = NSMutableString(string: s)
        for m in regex.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)).reversed() {
            out.replaceCharacters(in: m.range, with: "." + (s as NSString).substring(with: m.range(at: 1)).lowercased())
        }
        return out as String
    }

    /// "get user profile" → "getUserProfile" when that identifier is a known term.
    static func joinIdentifiers(_ text: String, terms: [String]) -> String {
        var s = text
        for term in terms {
            let parts = words(of: term)
            guard parts.count >= 2, parts.allSatisfy({ $0.count >= 3 }) || parts.count >= 3, parts[0].count >= 2 else { continue }
            let body = parts.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "[\\s_.-]*")
            s = s.replacingOccurrences(of: "(?i)(?<![A-Za-z0-9_./-])\(body)(?![A-Za-z0-9_/-])",
                                       with: NSRegularExpression.escapedTemplate(for: term), options: .regularExpression)
        }
        return s
    }

    /// The words inside an identifier: getUserProfile → get, User, Profile. Empty when it is an ordinary word.
    static func words(of term: String) -> [String] {
        guard term.allSatisfy({ $0.isASCII && !$0.isWhitespace }) else { return [] }
        let split = term.replacingOccurrences(of: "(?<=[a-z0-9])(?=[A-Z])", with: " ", options: .regularExpression)
        return split.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    // MARK: protection

    private static let tokenRegex = try! NSRegularExpression(pattern: "(?:[-@$~./\\\\]+)?[A-Za-z0-9_]+(?:[-._/\\\\:@]+[A-Za-z0-9_]+)*")

    /// Ranges of file names, paths, flags and snake_case names. Nothing inside them may be "corrected".
    static func protectedRanges(_ text: String) -> [NSRange] {
        let ns = text as NSString
        return tokenRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map(\.range).filter {
            let t = ns.substring(with: $0)
            return t.contains(where: { "_./\\@$~".contains($0) }) || t.hasPrefix("-")
        }
    }

    static func hasInnerCapital(_ word: String) -> Bool {
        word.range(of: "[a-z0-9][A-Z]", options: .regularExpression) != nil
    }

    /// Every Latin word, name, path or number in the text, as it has to survive a rewrite or a translation.
    static func latinTokens(_ text: String) -> [String] {
        let ns = text as NSString
        return tokenRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    // MARK: sound

    /// Consonants with the pairs Chinese speech merges (b/p, d/t, l/r) folded together.
    static func soundKey(_ word: String) -> [Character] {
        var out: [Character] = []
        for c in word.lowercased() {
            let k: Character
            switch c {
            case "a", "e", "i", "o", "u", "y", "h", "w": continue
            case "p": k = "b"
            case "t": k = "d"
            case "l": k = "r"
            case "k", "q": k = "c"
            case "z": k = "s"
            case let c where c.isLetter: k = c
            default: continue
            }
            if out.last != k { out.append(k) }
        }
        return out
    }

    /// Same consonants, or only the last d/t swallowed: dashball and dishbal are both "dashboard".
    static func soundsLike(_ word: String, _ term: String) -> Bool {
        let t = soundKey(term), w = soundKey(word)
        guard word.count >= 6, t.count >= 4, word.lowercased().first == term.lowercased().first else { return false }
        return w == t || (w.count >= 4 && t.last == "d" && w == Array(t.dropLast()))
    }

    // MARK: real words

    private static let wordList: Data = {
        (try? Data(contentsOf: URL(fileURLWithPath: "/usr/share/dict/words"), options: .mappedIfSafe)) ?? Data()
    }()

    /// A correctly spelled English word is what was said, not a misspelled technical term (text is not test).
    static func isEnglishWord(_ word: String) -> Bool {
        let w = word.lowercased()
        var forms = [w]
        for suffix in ["s", "es", "ed", "d", "ing"] where w.count > suffix.count + 2 && w.hasSuffix(suffix) {
            forms.append(String(w.dropLast(suffix.count)))
            if suffix == "ing" { forms.append(String(w.dropLast(3)) + "e") }
        }
        return wordList.withUnsafeBytes { list in
            guard let base = list.baseAddress else { return false }
            return forms.contains { form in
                let needle = Array("\n\(form)\n".utf8)
                return memmem(base, list.count, needle, needle.count) != nil
            }
        }
    }
}
