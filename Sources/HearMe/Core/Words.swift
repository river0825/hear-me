import Foundation

/// Which words of a sentence are worth remembering, and which must never be.
enum Words {
    static let longest = 20

    // MARK: never

    /// Said in the sentence, they keep all of it from being learned.
    private static let privateCues = [
        "密碼", "驗證碼", "認證碼", "通行碼", "身分證", "身份證", "證件", "護照", "健保卡", "駕照", "卡號", "信用卡", "金融卡", "安全碼", "帳號", "戶頭", "電話", "手機", "分機", "統編", "病歷",
        "password", "passcode", "passphrase", "pin", "otp", "cvv", "credit card", "card number", "account number", "phone number", "social security", "passport", "secret", "token", "api key",
    ]
    private static let spokenDigits = Set("零〇一二三四五六七八九兩")

    static func isPrivate(_ sentence: String) -> Bool {
        let s = sentence.lowercased()
        if privateCues.contains(where: { cue in
            cue.first!.isASCII ? s.range(of: "(?<![a-z])\(cue)(?![a-z])", options: .regularExpression) != nil : s.contains(cue)
        }) { return true }
        // A number of any kind that is long enough to belong to somebody.
        var run = 0
        for c in s where !" -－.（）()".contains(c) {
            run = c.isNumber || spokenDigits.contains(c) ? run + 1 : 0
            if run >= 6 { return true }
        }
        return false
    }

    /// Letters, and single spaces between words. So no numbers, addresses, paths, punctuation or second line.
    static func canLearn(_ word: String) -> Bool {
        guard (2...longest).contains(word.count), word == word.trimmingCharacters(in: .whitespacesAndNewlines), !word.contains("  ") else { return false }
        guard word.allSatisfy({ $0 == " " || Sound.isHan($0) || ($0.isLetter && ($0.isASCII || $0.unicodeScalars.allSatisfy { $0.value < 0x250 })) }) else { return false }
        if word.allSatisfy({ !Sound.isHan($0) }), word.count < 3 { return false }
        return !word.allSatisfy { spokenDigits.contains($0) }
    }

    enum Problem: Equatable { case empty, tooShort, tooLong }

    /// A word the user types may have numbers and signs (GPT 5, C++). Only its length can be wrong.
    static func problem(with word: String) -> Problem? {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
        if w.isEmpty { return .empty }
        if w.count > longest || w.contains(where: \.isNewline) { return .tooLong }
        return CorrectionRules.isSafe(wrong: w) ? nil : .tooShort
    }

    // MARK: everyday words

    /// Characters that are words of their own in nearly every sentence. They end a name.
    private static let glue = Set("我你妳他她它牠您咱的了在是有和與跟及或說講會不沒很就都也還又再才只把被給讓叫請對從到向往於為以比這那哪每某個些次件位下上中裡內外前後去來回要想能可該應得著過嗎呢吧啊喔耶嘛唷嗯呃欸做用看問找寄改換加打開關等先後早晚今明昨天年月日時分秒點半多少大小新舊好壞一二三四五六七八九十兩幾第跟拿放送收買賣吃喝走跑坐站住睡寫讀聽見傳發貼按選交記")
    private static let everyday: Set<String> = [
        "今天", "明天", "昨天", "後天", "現在", "剛剛", "剛才", "等等", "等一下", "一下", "一個", "一些", "一點", "一樣", "這個", "那個", "這些", "那些", "這邊", "那邊", "這裡", "那裡", "哪裡", "這樣", "那樣", "怎麼",
        "怎麼樣", "什麼", "為什麼", "我們", "你們", "他們", "她們", "大家", "自己", "可以", "可能", "應該", "需要", "不要", "不是", "不會", "不能", "沒有", "還有", "已經", "還是", "或是", "或者", "但是", "所以", "因為",
        "如果", "然後", "不然", "而且", "就是", "其實", "覺得", "知道", "時候", "上午", "下午", "早上", "晚上", "中午", "星期", "禮拜", "東西", "事情", "問題", "有點", "非常", "真的", "一直", "一起", "看看", "幫我", "幫忙", "麻煩", "謝謝",
        "the", "and", "for", "with", "that", "this", "you", "are", "was", "have", "has", "not", "but", "can", "will", "would", "should", "about", "from", "they", "what", "when", "where", "how", "please", "just",
    ]
    private static let surnames = Set("陳林黃張李王吳劉蔡楊許鄭謝郭洪邱曾廖賴徐周葉蘇莊江呂何羅高蕭潘簡朱鍾彭游詹胡施沈余趙盧梁顏柯翁魏孫戴范方宋鄧杜侯傅曹薛丁卓馬董溫唐藍蔣石古紀姚連馮歐程湯田康姜汪白鄒尤巫鐘黎凃涂龔嚴韓袁金童陸夏柳邵錢伍倪溫于譚駱熊任甘秦顧毛章史官萬俞雷粘饒闕凌崔尹孔辛武辜陶段龍韋葛池孟褚殷麥賀賈莫文管關向包丘梅華裴樊房霍")

    static func isName(_ word: String) -> Bool {
        (3...4).contains(word.count) && word.allSatisfy(Sound.isHan) && surnames.contains(word.first!)
    }

    /// The system's word breaker keeps it in one piece, so it is in its word list.
    static func isOrdinary(_ word: String) -> Bool {
        let c = Array(word)
        if c.allSatisfy(Sound.isHan) { return WordBreaker.words(c).contains(0..<c.count) }
        return !c.contains(where: Sound.isHan) && word.split(separator: " ").allSatisfy { CodeTerms.isEnglishWord(String($0)) || $0.count < 3 }
    }

    // MARK: in a sentence

    /// The words that say what the sentence is about, without the everyday ones.
    static func topics(of text: String) -> [String] {
        let c = Array(text)
        var out: [String] = []
        for r in WordBreaker.words(c) {
            let w = String(c[r]).lowercased()
            guard w.count >= 2, canLearn(w), !everyday.contains(w), !w.allSatisfy(glue.contains), !(w.first!.isASCII && w.count < 3), !out.contains(w) else { continue }
            out.append(w)
        }
        return out
    }

    /// Words the system does not know: names, projects, and whatever the recogniser made of them.
    static func unknown(in text: String) -> [String] {
        let c = Array(text)
        let isProtected = CodeTerms.protectedRanges(text).map { r -> Range<Int> in
            let lo = text.utf16.index(text.utf16.startIndex, offsetBy: r.location), hi = text.utf16.index(lo, offsetBy: r.length)
            return text.distance(from: text.startIndex, to: lo)..<text.distance(from: text.startIndex, to: hi)
        }
        var out: [String] = [], run = ""
        func end() {
            if (2...4).contains(run.count), canLearn(run), !out.contains(run) { out.append(run) }
            run = ""
        }
        var last = 0
        for r in WordBreaker.words(c) {
            if r.lowerBound != last { end() }
            last = r.upperBound
            if r.count == 1, Sound.isHan(c[r.lowerBound]), !glue.contains(c[r.lowerBound]) { run.append(c[r.lowerBound]); continue }
            end()
            let w = String(c[r])
            guard w.count >= 4, w.allSatisfy({ $0.isASCII && $0.isLetter }), !CodeTerms.isEnglishWord(w), !isProtected.contains(where: { $0.overlaps(r) }),
                  !DevVocabulary.terms.contains(where: { $0.caseInsensitiveCompare(w) == .orderedSame }), !out.contains(w) else { continue }
            out.append(w)
        }
        end()
        return out
    }

    struct Edit: Equatable { var word: String, heard: String }

    /// They come before a name and are never its first character.
    private static let particles = Set("給在的了是和跟與把被讓叫請對從到向往於為找")

    /// 晴川社 → 青川舍 comes as two pieces, and neither is the name. Where one of them is a single character they are one
    /// word. Two longer ones side by side could be cut anywhere, so nothing is learned from them, unless one is a word
    /// of its own.
    private static func joined(_ pieces: [Edit], old: String, new: String) -> [Edit] {
        var out: [Edit] = [], unclear = Set<Int>()
        for p in pieces {
            guard let last = out.last, (last.word + p.word).allSatisfy(Sound.isHan), let gap = between(last, p, old: old, new: new),
                  !(last.word.count > 1 && isOrdinary(last.word)), !(p.word.count > 1 && isOrdinary(p.word)) else { out.append(p); continue }
            if last.word.count + gap.count + p.word.count <= 4, last.word.count == 1 || p.word.count == 1 {
                out[out.count - 1] = Edit(word: last.word + gap + p.word, heard: last.heard + gap + p.heard)
            } else if !gap.isEmpty {
                out.append(p)
            } else {
                unclear.formUnion([out.count - 1, out.count])
                out.append(p)
            }
        }
        return out.enumerated().filter { !unclear.contains($0.offset) }.map(\.element)
    }

    /// What stands between two pieces when it is nothing, or one character that may belong to a name. nil: they are apart.
    private static func between(_ a: Edit, _ b: Edit, old: String, new: String) -> String? {
        if new.contains(a.word + b.word), old.contains(a.heard + b.heard) { return "" }
        guard let r = new.range(of: a.word), let c = new[r.upperBound...].first, Sound.isHan(c), !glue.contains(c),
              new[r.upperBound...].dropFirst().hasPrefix(b.word), old.contains(a.heard + String(c) + b.heard) else { return nil }
        return String(c)
    }

    /// What the user's change says about a word that was misheard. Another meaning (星期四 → 星期五) says nothing.
    static func learnable(old: String, new: String) -> [Edit] {
        guard !isPrivate(old), !isPrivate(new) else { return [] }
        let pieces = TextDiff.replacements(old: old, new: new).map { r -> Edit in
            var wrong = r.wrong, right = r.right
            for w in everyday where right.count > w.count && right.hasSuffix(w) && wrong.count > w.count && wrong.hasSuffix(w) { right.removeLast(w.count); wrong.removeLast(w.count) }
            // The word breaker joins 的 to a name it does not know.
            while right.count > 2, wrong.count > 2, let c = right.last, c == wrong.last, glue.contains(c) { right.removeLast(); wrong.removeLast() }
            while right.count > 2, wrong.count > 2, let c = right.first, c == wrong.first, glue.contains(c) { right.removeFirst(); wrong.removeFirst() }
            if right.count == 2, wrong.count == 2, let c = right.first, c == wrong.first, particles.contains(c) { right.removeFirst(); wrong.removeFirst() }
            return Edit(word: right, heard: wrong)
        }
        return joined(pieces, old: old, new: new).compactMap { r in
            let wrong = r.heard, right = r.word
            guard let d = Sound.differences(wrong, right), d <= 2 else { return nil }
            var edit = Edit(word: right, heard: wrong)
            // One character was changed (時光簿 → 拾光簿): the word is all of the run nobody knows, not 拾光.
            if right.allSatisfy(Sound.isHan), let run = unknown(in: new).first(where: { $0.count > right.count && $0.contains(right) }) {
                let heard = run.replacingOccurrences(of: right, with: wrong)
                if old.contains(heard) { edit = Edit(word: run, heard: heard) }
            }
            // 霍宇真 → 霍雨蓁 differs in the last two characters only, and the name is the three of them.
            if right.count == 2, right.allSatisfy(Sound.isHan), let at = new.range(of: right), at.lowerBound > new.startIndex {
                let before = new[new.index(before: at.lowerBound)]
                if surnames.contains(before), old.contains("\(before)\(wrong)") { edit = Edit(word: "\(before)\(right)", heard: "\(before)\(wrong)") }
            }
            return canLearn(edit.word) && !isOrdinary(edit.word) ? edit : nil
        }
    }
}
