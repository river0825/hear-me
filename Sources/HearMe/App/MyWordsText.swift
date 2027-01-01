import AppKit

/// What the window 我的詞 says, apart from how it is drawn.
@MainActor
enum MyWordsText {
    static func quoted(_ words: [String]) -> String { words.map { "「\($0)」" }.joined() }

    // MARK: a word

    static func source(_ r: MyWords.Row) -> String {
        if !r.heard.isEmpty {
            let all = r.heard.map(\.wrong)
            return "聽到" + quoted(Array(all.prefix(2))) + (all.count > 2 ? "等 \(all.count) 種" : "") + "就換"
        }
        if r.inDictionary { return "你加的" }
        switch r.word?.source {
        case .confirmed: return "你確認過"
        case .fixed: return "你改過"
        case .edited: return "你貼上後改過"
        default: return "你加的"
        }
    }

    static func day(_ d: Date, now: Date = Date()) -> String {
        let c = Calendar.current
        if c.isDate(d, inSameDayAs: now) { return "今天" }
        if let y = c.date(byAdding: .day, value: -1, to: now), c.isDate(d, inSameDayAs: y) { return "昨天" }
        let p = c.dateComponents([.year, .month, .day], from: d)
        return (p.year == c.component(.year, from: now) ? "" : "\(p.year!) 年 ") + "\(p.month!) 月 \(p.day!) 日"
    }

    static func detail(_ r: MyWords.Row, isOff: Bool, now: Date = Date()) -> String {
        // A correction from before says nothing about when it was used.
        let last = r.word.map { $0.count > 0 ? day($0.used, now: now) + "用過" : "還沒用到" }
        // Taken back without a word when the user changed it in the text, so it has to be seen here.
        return [isOff && !r.isYours ? "先不用" : nil, source(r), last, r.word?.keep.isEmpty == false ? "改回過" : nil].compactMap { $0 }.joined(separator: "・")
    }

    private static func appName(_ id: String) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
    }
    private static func most(_ d: [String: Int]) -> [String] { d.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key) }

    private static func apps(_ w: [LearnedWord]) -> String? {
        let all = most(w.reduce(into: [:]) { $0.merge($1.apps, uniquingKeysWith: +) }), names = all.compactMap(appName)
        guard !names.isEmpty else { return nil }
        return "在" + quoted(Array(names.prefix(2))) + (all.count > 2 ? "等 \(all.count) 個 App" : "")
    }
    private static func near(_ w: [LearnedWord], _ n: Int) -> String? {
        let words = most(w.reduce(into: [:]) { $0.merge($1.near, uniquingKeysWith: +) })
        return words.isEmpty ? nil : "常和\(quoted(Array(words.prefix(n))))一起出現"
    }

    /// Everything that is kept about a word and not on the other lines.
    static func context(_ w: LearnedWord) -> String? {
        let wrong = (w.corrected ?? [:]).sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
        let parts = [wrong.isEmpty ? nil : "你曾把\(quoted(wrong))改成它", apps([w]).map { $0 + "用過" }, near([w], LearnedWord.mostNear)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "；") + "。"
    }

    // MARK: a question

    static func detail(asked g: [LearnedWord], now: Date = Date()) -> String {
        if let w = g.first(where: { $0.isStopped == true }) { return "你改回過 2 次，先停用了" + (w.isYours ? "・會一直留著" : "") }
        let last = g.map(\.used).max().map { day($0, now: now) } ?? ""
        if let w = g.first(where: { $0.source == .edited }) {
            return (w.heard.map { "你把「\($0)」改成「\(w.text)」過 1 次" } ?? "你改過 1 次") + "・\(last)"
        }
        return [(apps(g) ?? "") + "說過 \(g.map(\.count).reduce(0, +)) 次", "最近是\(last)", near(g, 2)].compactMap { $0 }.joined(separator: "・")
    }

    // MARK: the line under the list

    static func message(_ r: MyWords.Result) -> String {
        switch r {
        case .added(let w): return "加入「\(w)」了。"
        case .addedButReplaced(let w, let by): return "加入「\(w)」了。現在聽到它還是會換成「\(by)」；不要換的話，按「\(by)」的修改，拿掉「\(w)」。"
        case .addedPair(let h, let w): return "以後聽到「\(h)」就換成「\(w)」。"
        case .addedMany(let n, let skipped): return "加入 \(n) 個了" + (skipped > 0 ? "，\(skipped) 個已經有了或太短、太長。" : "。")
        case .renamed(let a, let b): return "「\(a)」改成「\(b)」了。"
        case .deleted(let w): return "刪掉「\(w)」了，以後不會自動再記。"
        case .noLongerAlways(let h): return "以後聽到「\(h)」不一定會換。"
        case .allowedAgain(let h): return "以後聽到「\(h)」又可以換了。"
        case .notAgain(let h): return "以後聽到「\(h)」不會再換。"
        case .confirmed(let w): return "記住「\(w)」了。"
        case .dismissed(let w): return "好，不記「\(w)」。以後不會再問。"
        case .cleared(.pending): return "待確認和還在計次的都清除了。"
        case .cleared(.automatic): return "自動記住的都清除了。"
        case .cleared(.all): return "全部清除了。"
        case .undone: return "已復原。"
        case .empty: return "先打正確的寫法。"
        case .tooShort(let w): return "「\(w)」太短，會誤改別的地方。中文至少 2 個字，英文至少 3 個字母。"
        case .tooLong: return "太長了，最多 20 個字。"
        case .known(let w): return "「\(w)」已經有了。"
        case .same: return "兩邊一樣，沒有加入。"
        case .notSaved: return "沒有存成功，請再試一次。"
        }
    }

    // MARK: the HUD and the menus

    static func back(_ l: WordLine) -> String { "把「\(l.swap.written)」改回\(quoted(l.swap.heards))" }

    static func line(_ l: WordLine, in p: Pasted) -> String {
        if let b = l.back {
            let what = p.isPasted ? "已改回。" : "剪貼簿裡的也改回了。"
            return what + (b.stopped ? "「\(l.swap.written)」改回過 2 次，先停用了。" : "以後聽到\(quoted(l.swap.heards))不會再換。")
        }
        if p.shown.language != .same { return "聽到\(quoted(l.swap.heards))，當成「\(l.swap.written)」翻譯" }
        let n = p.places(of: l.swap) ?? 1
        return "聽到\(quoted(l.swap.heards))，寫成「\(l.swap.written)」" + (n > 1 ? "（\(n) 處）" : "")
    }

    /// 改回 as menu items: one, or one for each and all of them.
    static func items(_ lines: [WordLine], short: Bool = false, _ onBack: @escaping ([WordLine]) -> Void, all: [WordLine]? = nil) -> [NSMenuItem] {
        guard let first = lines.first else { return [] }
        if lines.count == 1, all == nil { return [ActionItem(short ? "改回\(quoted(first.swap.heards))" : back(first), label: back(first)) { onBack(lines) }] }
        return lines.map { l in ActionItem(back(l)) { onBack([l]) } } + [.separator(), ActionItem("全部改回") { onBack(all ?? lines) }]
    }
}

/// Runs after the menu is gone: the keyboard has to be back at the app in front.
final class ActionItem: NSMenuItem {
    private let run: (() -> Void)?
    init(_ title: String, label: String? = nil, _ run: (() -> Void)?) {
        self.run = run
        super.init(title: title, action: #selector(chosen), keyEquivalent: "")
        target = self
        if let label { setAccessibilityLabel(label) }
    }
    required init(coder: NSCoder) { fatalError("not from a nib") }
    @objc private func chosen() { if let run { DispatchQueue.main.async(execute: run) } }
}
