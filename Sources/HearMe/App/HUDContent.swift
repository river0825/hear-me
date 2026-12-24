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

    var form: HUDPlacement.Form {
        if isLive { return .collapsed(lines: detail.isEmpty ? 1 : 2) }
        return detail.isEmpty && rows.isEmpty && extra == nil ? .strip(wide: hasRedo) : .card(height: 0)
    }
    static let slow: TimeInterval = 8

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
        case .notPasted(_, let noPermission):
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
            guard pipeline.mode == .dictate, !r.isNews, !r.opensSystemSettings else { return false }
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
        }
    }
}
