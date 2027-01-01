import SwiftUI

/// What the HUD says in a state, apart from where and how it is drawn.
struct HUDContent: Equatable {
    enum Tint { case red, orange, green, gray }
    enum Trailing { case none, level, busy }
    var isLive = false      // listening or polishing: the small form, clicks pass through
    var symbol = "mic", tint = Tint.gray
    var title = "", detail = "", detailLines = 3
    var rows: [String] = []
    /// Another line under the detail.
    var extra: String?
    var action: HUDAction?
    var fixKeys: String?
    /// 翻譯／換語氣 is there too.
    var hasRedo = false
    var redoKeys: String?
    var trailing = Trailing.none
    /// Beside the text, while nothing else is there.
    var hint: String?
    var level: Float = 0
    /// The user's words that were put in, each with its button.
    struct Word: Equatable, Identifiable {
        var id: String, text: String, button: HUDAction?
        /// What VoiceOver says for the button: the two words sound the same.
        var label = ""
    }
    var words: [Word] = []
    /// What is not on the lines: 還有「介面」.
    var moreWords: String?
    var hasMoreMenu = false
    /// More than one answer, all alike.
    var choices: [HUDAction] = []
    /// The text is being exchanged: no button does anything.
    var isBusy = false
    /// A click beside the buttons must not put it away.
    var staysOnClick: Bool { action == .pasteAnyway || !words.isEmpty || !choices.isEmpty }

    /// Three lines of `all`, or four when that is all of them; and the rest. A word that was taken back from the menu
    /// comes up, or nobody would see what happened.
    static func split(_ all: [WordLine], most: Int) -> (shown: [WordLine], rest: [WordLine]) {
        guard all.count > most else { return (all, []) }
        var shown = Array(all.prefix(most - 1)), hidden = Array(all.dropFirst(most - 1))
        for l in hidden where l.back != nil {
            if shown.count > most - 1 {
                guard let done = shown.firstIndex(where: { $0.back != nil }) else { break }
                shown.remove(at: done)
            }
            shown.append(l)
            hidden.removeAll { $0.id == l.id }
        }
        return (shown, hidden.filter { $0.back == nil })
    }

    @MainActor
    private mutating func list(_ p: Pasted, _ pipeline: Pipeline) {
        let (shown, rest) = Self.split(p.words, most: detail.isEmpty && rows.isEmpty && extra == nil ? 4 : 2)
        let canChange = p.shown.language == .same && !p.pastedByHand
        words = shown.map { l in
            if pipeline.exchanging.contains(l.id) { return Word(id: l.id, text: l.back == nil ? "正在改回…" : "正在換回去…", button: nil) }
            return Word(id: l.id, text: MyWordsText.line(l, in: p), button: !canChange ? nil : l.back == nil ? .takeBack(l.id) : p.canPutBack ? .putBack(l.id) : nil,
                        label: l.back == nil ? MyWordsText.back(l) : "還是要換成「\(l.swap.written)」")
        }
        if !rest.isEmpty {
            moreWords = "還有" + MyWordsText.quoted(rest.prefix(2).map(\.swap.written)) + (rest.count > 2 ? "等 \(rest.count) 個" : "")
            hasMoreMenu = canChange
        } else if p.words.count > shown.count { moreWords = "都改回了。" }
        isBusy = pipeline.isPasting
    }

    var form: HUDPlacement.Form {
        if isLive { return .collapsed(lines: detail.isEmpty ? 1 : 2) }
        if detail.isEmpty && rows.isEmpty && extra == nil && !words.isEmpty { return .list(height: 0) }
        return detail.isEmpty && rows.isEmpty && extra == nil ? .strip(wide: hasRedo) : .card(height: 0)
    }
    static let slow: TimeInterval = 8

    static let newsTitle = "已貼上。從現在起會記住你的詞"
    /// What is learned, then what has to be read for it: that Hear Me looks into another app again is what nobody expects.
    static let news = ["聽錯的字，你同樣改兩次，以後就照你的寫法。常說的詞會先問你。",
                       "為了知道你改了什麼，貼上後 1 分鐘內會回頭讀剛貼上的那一段，不讀其他文字，密碼欄位一律不讀。只存詞和用在哪個 App，不存句子，都留在這台 Mac。之後可以在設定的「我的詞」關掉。"]

    @MainActor
    init(_ p: Pipeline, settings: Settings, escCancels: Bool = true, polishingFor: TimeInterval = 0) {
        action = HUDAction.of(p)
        hasRedo = HUDAction.canRedo(p)
        redoKeys = settings.redoKeys
        if action == .fix, settings.fixHotkey != .off, !settings.fixHotkeyTaken { fixKeys = settings.fixHotkey.keys }
        let esc = escCancels && p.canCancel ? "Esc 取消" : nil
        switch p.state {
        case .idle: break
        case .listening(let mode):
            (isLive, symbol, tint, trailing, level) = (true, "mic.fill", .red, .level, p.level)
            // A command keeps two lines from start to end: without a notch, one line sits in the menu bar and two below it.
            if mode == .command { detail = "也可以問，例如「這是什麼意思」" }
            let heard = String((p.finalText + p.volatileText).suffix(60))
            if !heard.isEmpty { (title, hint) = (heard, heard.count <= 8 ? esc : nil) }     // short: there is room
            else if !p.isRecording { (title, symbol, tint, trailing, hint) = ("準備中…", "mic", .gray, .busy, esc)
                if mode == .command { detail = "好了就說要怎麼改，或直接問" }
            }
            else if mode == .command { title = "說要怎麼改，例如「改短一點」" }
            else { (title, hint) = ("聽寫中", esc) }
        case .polishing:
            (isLive, symbol, tint, trailing, hint) = (true, "sparkles", .orange, .busy, esc)
            title = polishingFor > Self.slow ? "還在整理，再等一下" : "整理中…"
            if p.mode == .command { detail = "原文不會動，結果會先給你看" }
            if let choice = p.redoing {
                let slow = if case .language = choice { "還在翻譯，再等一下" } else { "還在換，再等一下" }
                title = polishingFor > Self.slow ? slow : "正在\(choice.verb)…"
            }
        case .done:
            let r = p.report
            (symbol, tint, title) = ("checkmark.circle.fill", .green, r.title)
            detail = r.note ?? ""
            if r.modelProblem != nil { detailLines = 5 }     // why, and where to change it
            if detail.isEmpty {
                rows = r.rows.count > 4 ? r.rows.prefix(3) + ["還有 \(r.rows.count - 3) 項"] : r.rows
                if rows.isEmpty { detail = r.caution ?? "" } else { extra = r.caution }
            } else { extra = r.caution }
            if r.isNews { extra = "這次更新後，在終端機和寫程式的 App 會先整理再貼上。" }
            if r.isWordsNews { (title, detail, extra, detailLines, choices) = (Self.newsTitle, Self.news[0], Self.news[1], 2, [.learn, .learnWithoutReading, .learnNothing]) }
            if r.showsWords, let pasted = p.pasted { list(pasted, p) }
        case .notPasted(_, let noPermission):
            defer { if p.report.showsWords, let pasted = p.pasted { list(pasted, p) } }
            (symbol, tint, title) = (noPermission ? "lock.fill" : "exclamationmark.triangle.fill", .orange, "沒貼上，請按 ⌘V")
            detail = noPermission ? "文字已在剪貼簿。允許「輔助使用」後就會自動貼上。" : "文字已在剪貼簿。先點一下要輸入的位置，再按 ⌘V。"
        case .error(let n), .notice(let n):
            (title, detail, detailLines) = (n.title, n.detail, n.action == .pasteAnyway ? 2 : 4)
            switch n.kind {
            case .ok: (symbol, tint) = ("checkmark.circle.fill", .green)
            case .info: (symbol, tint) = ("info.circle", .gray)
            case .warning: (symbol, tint) = ("exclamationmark.triangle.fill", .orange)
            case .permission: (symbol, tint) = ("lock.fill", .orange)
            case .download: (symbol, tint) = ("arrow.down.circle", .gray)
            }
        }
    }
}

extension HUDAction {
    @MainActor
    static func of(_ pipeline: Pipeline) -> HUDAction? {
        switch pipeline.state {
        case .done where pipeline.report.isWordsNews: return nil
        case .done where pipeline.report.isNews: return .revert
        case .done where pipeline.report.opensSystemSettings: return .openModelSettings
        case .done where pipeline.report.pastedByHand: return nil
        case .done where pipeline.mode == .dictate && pipeline.pasted?.canRestore == true: return .restore
        case .done: return pipeline.mode == .dictate ? .fix : nil    // a command rewrites, it does not mishear
        case .notPasted(_, let noPermission):
            if noPermission { return .openPermission }
            return pipeline.mode == .dictate ? .fix : nil
        case .error(let n), .notice(let n): return n.action
        default: return nil
        }
    }

    /// Whether 翻譯／換語氣 belongs on it: only where it is about the text that was pasted and would do something.
    @MainActor
    static func canRedo(_ pipeline: Pipeline) -> Bool {
        guard pipeline.pasted?.isPasted == true else { return false }
        switch pipeline.state {
        case .notice(let n), .error(let n): return n.offersRedo
        case .done:
            let r = pipeline.report
            guard pipeline.mode == .dictate, !r.isNews, !r.isWordsNews, !r.opensSystemSettings else { return false }
            guard let problem = pipeline.redoProblem() else { return true }
            // It can be switched on: the button then says how. On a Mac that never will, it would lead nowhere.
            return r.fallback == .none && problem.action != nil
        default: return false
        }
    }

    var label: String {
        switch self {
        case .restore: return "還原"
        case .redo: return "翻譯／換語氣"
        case .fix: return "改這句"
        case .revert: return "改回原來的方式"
        case .openPermission, .openMicrophone, .openModelSettings: return "打開設定"
        case .pasteAnyway: return "還是要貼上"
        case .takeBack: return "改回"
        case .putBack: return "還是要換"
        case .moreWords: return "看其他的"
        case .learn: return "好"
        case .learnWithoutReading: return "不要回頭讀"
        case .learnNothing: return "都不要記"
        }
    }
}
