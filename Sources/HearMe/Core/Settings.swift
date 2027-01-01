import Foundation
import Combine

/// Writing tone applied by the polisher. `verbatim` skips the language model entirely.
enum Tone: String, CaseIterable, Codable, Identifiable {
    case general, formal, casual, aiPrompt, verbatim
    /// A default would put titles into chats and letters, so the prompt tone is chosen per app only.
    static let forEveryApp = allCases.filter { $0 != .aiPrompt }
    var id: String { rawValue }
    var label: String {
        switch self {
        case .general: return "一般"
        case .formal: return "正式"
        case .casual: return "口語"
        case .aiPrompt: return "AI 提示（交代 AI 工作時用）"
        case .verbatim: return "照打（只去填充詞，不用 AI）"
        }
    }
    var promptDescription: String {
        switch self {
        case .general: return "自然、清楚，像平常打字的語氣。"
        case .formal: return "正式、有禮貌，適合寄給客戶或主管的信件；稱謂用「您」。"
        case .casual: return "輕鬆口語，像傳訊息給朋友；可以保留語助詞但不要囉嗦。"
        case .aiPrompt: return "清楚、直接，像交代工作。"
        case .verbatim: return "完全照原文。"
        }
    }
}

enum HotkeyChoice: String, CaseIterable, Codable, Identifiable {
    case fn, rightOption, rightCommand
    var id: String { rawValue }
    var label: String {
        switch self {
        case .fn: return "fn／🌐 鍵"
        case .rightOption: return "右邊 ⌥ Option"
        case .rightCommand: return "右邊 ⌘ Command"
        }
    }
}

/// Shortcut that opens "改上一句".
enum FixHotkeyChoice: String, CaseIterable, Codable, Identifiable {
    case controlOptionCommandE, controlCommandE, off
    var id: String { rawValue }
    var label: String { self == .off ? "關閉" : keys }
    var keys: String {
        switch self {
        case .controlOptionCommandE: return "⌃⌥⌘E"
        case .controlCommandE: return "⌃⌘E"
        case .off: return ""
        }
    }
    var spoken: String { self == .controlCommandE ? "Control Command E" : "Control Option Command E" }
}

enum OutputLanguage: String, CaseIterable, Codable, Identifiable {
    case same, english, japanese, traditionalChinese
    var id: String { rawValue }
    var label: String {
        switch self {
        case .same: return "跟說的一樣"
        case .english: return "翻成英文"
        case .japanese: return "翻成日文"
        case .traditionalChinese: return "翻成台灣正體中文"
        }
    }
    /// The language by name, for "已貼上（英文）".
    var name: String {
        switch self {
        case .same: return ""
        case .english: return "英文"
        case .japanese: return "日文"
        case .traditionalChinese: return "中文"
        }
    }
}

struct AppToneRule: Codable, Identifiable, Equatable {
    var id = UUID()
    var bundleId: String
    var tone: Tone
}

struct SpeechLocaleOption: Identifiable {
    let id: String
    let label: String
    static let all: [SpeechLocaleOption] = [
        .init(id: "zh_TW", label: "中文（台灣）"),
        .init(id: "zh_CN", label: "中文（中國）"),
        .init(id: "zh_HK", label: "中文（香港）"),
        .init(id: "en_US", label: "English (US)"),
        .init(id: "en_GB", label: "English (UK)"),
        .init(id: "ja_JP", label: "日本語"),
    ]
}

/// Pure lookup so it can be unit-tested without UserDefaults.
enum ToneResolver {
    static func tone(forBundleId bundleId: String?, rules: [AppToneRule], fallback: Tone) -> Tone {
        rule(forBundleId: bundleId, rules: rules)?.tone ?? fallback
    }

    /// nil when the default tone applies.
    static func rule(forBundleId bundleId: String?, rules: [AppToneRule]) -> AppToneRule? {
        guard let bundleId else { return nil }
        if let exact = rules.first(where: { $0.bundleId.caseInsensitiveCompare(bundleId) == .orderedSame }) {
            return exact
        }
        // Allow prefix rules like "com.microsoft." to cover a family of apps.
        if let prefix = rules.first(where: { $0.bundleId.hasSuffix(".") && bundleId.lowercased().hasPrefix($0.bundleId.lowercased()) }) {
            return prefix
        }
        return nil
    }
}

final class Settings: ObservableObject {
    static let shared = Settings(usedBefore: FileManager.default.fileExists(atPath: History.shared.url.path))

    static let defaultAppTones: [AppToneRule] = [
        .init(bundleId: "com.apple.mail", tone: .formal),
        .init(bundleId: "com.microsoft.Outlook", tone: .formal),
        .init(bundleId: "com.apple.MobileSMS", tone: .casual),
        .init(bundleId: "jp.naver.line.mac", tone: .casual),
        .init(bundleId: "ru.keepcoder.Telegram", tone: .casual),
        .init(bundleId: "com.tinyspeck.slackmacgap", tone: .casual),
        .init(bundleId: "com.hnc.Discord", tone: .casual),
        .init(bundleId: "com.apple.Terminal", tone: .aiPrompt),
        .init(bundleId: "com.googlecode.iterm2", tone: .aiPrompt),
        .init(bundleId: "com.mitchellh.ghostty", tone: .aiPrompt),
        .init(bundleId: "dev.herdr.app", tone: .aiPrompt),
        .init(bundleId: "dev.warp.Warp-Stable", tone: .aiPrompt),
        .init(bundleId: "net.kovidgoyal.kitty", tone: .aiPrompt),
        .init(bundleId: "org.alacritty", tone: .aiPrompt),
        .init(bundleId: "com.microsoft.VSCode", tone: .aiPrompt),
        .init(bundleId: "com.todesktop.230313mzl4w4u92", tone: .aiPrompt), // Cursor
        .init(bundleId: "dev.zed.Zed", tone: .aiPrompt),
        .init(bundleId: "com.anthropic.claudefordesktop", tone: .aiPrompt),
        .init(bundleId: "com.openai.codex", tone: .aiPrompt), // Codex and the current ChatGPT app
        .init(bundleId: "com.apple.dt.Xcode", tone: .verbatim),
    ]

    /// Pasted as one line: Claude Code folds several lines away, and a bare shell might run them.
    private static let terminals: Set<String> = [
        "com.apple.terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.herdr.app",
        "dev.warp.warp-stable", "net.kovidgoyal.kitty", "org.alacritty",
        "com.github.wez.wezterm", "co.zeit.hyper", "org.tabby", "com.raphaelamorim.rio",
    ]
    /// These have a terminal inside. Unless the field can be read, no key may be sent: it could be a command line.
    static func hasTerminalInside(_ bundleId: String?) -> Bool {
        guard let id = bundleId?.lowercased() else { return true }
        return ["com.microsoft.vscode", "com.todesktop.230313mzl4w4u92", "com.vscodium", "com.exafunction.windsurf", "dev.zed.", "com.jetbrains.", "com.google.android.studio", "com.apple.dt.xcode"]
            .contains { id.hasPrefix($0) }
    }
    static func isTerminal(_ bundleId: String?) -> Bool { bundleId.map { terminals.contains($0.lowercased()) } ?? false }

    /// Coding apps that were 照打 by default before the prompt tone. The others had no rule and used the default tone.
    private static let verbatimBeforePrompts = ["com.apple.Terminal", "com.googlecode.iterm2", "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92"]

    /// What the update to the prompt tone does to a saved list, once. Only entries that still hold the old default
    /// (照打) change; an app the user removed stays removed.
    static func movedToPrompts(_ saved: [AppToneRule]) -> (rules: [AppToneRule], moved: [String]) {
        let old = verbatimBeforePrompts
        var rules = saved, moved: [String] = []
        for new in defaultAppTones where new.tone == .aiPrompt {
            if let i = rules.firstIndex(where: { $0.bundleId.caseInsensitiveCompare(new.bundleId) == .orderedSame }) {
                guard old.contains(new.bundleId), rules[i].tone == .verbatim else { continue }
                rules[i].tone = .aiPrompt
            } else {
                let covered = rules.contains { $0.bundleId.hasSuffix(".") && new.bundleId.lowercased().hasPrefix($0.bundleId.lowercased()) }
                guard !old.contains(new.bundleId), !covered else { continue }
                rules.append(new)
            }
            moved.append(new.bundleId)
        }
        return (rules, moved)
    }

    private let defaults: UserDefaults
    private var saving = false

    @Published var hotkey: HotkeyChoice { didSet { save() } }
    @Published var fixHotkey: FixHotkeyChoice { didSet { save() } }
    /// Not saved: another app already owns the chosen shortcut.
    @Published var fixHotkeyTaken = false
    /// The same for ⌃⌥⌘R. It has no setting of its own: 改上一句 off means both are off.
    @Published var redoHotkeyTaken = false
    var redoKeys: String? { fixHotkey == .off || redoHotkeyTaken ? nil : "⌃⌥⌘R" }
    /// VoiceOver says the shortcuts in full the first few times only.
    func shouldSpellOutKeys() -> Bool {
        let n = defaults.integer(forKey: "keysSpoken")
        if n < 3 { defaults.set(n + 1, forKey: "keysSpoken") }
        return n < 3
    }
    @Published var speechLocale: String { didSet { save() } }
    /// Second language transcribed in parallel; "" = off.
    @Published var secondaryLocale: String { didSet { save() } }
    @Published var polishEnabled: Bool { didSet { save() } }
    @Published var defaultTone: Tone { didSet { save() } }
    @Published var outputLanguage: OutputLanguage { didSet { save() } }
    /// The prompt tone always writes English, whatever `outputLanguage` says.
    @Published var promptInEnglish: Bool { didSet { save() } }
    /// Apps the update switched to the prompt tone; empty once the user has seen the note about it.
    @Published private(set) var promptNews: [String] { didSet { defaults.set(promptNews, forKey: "promptNews") } }
    @Published var restoreClipboard: Bool { didSet { save() } }
    /// Fuzzy-repair English words against the built-in developer vocabulary + dictionary, and add 盤古之白.
    @Published var devVocabulary: Bool { didSet { save() } }
    /// Ask GitHub for the latest Release on launch and every few hours (no user data is sent).
    @Published var autoCheckUpdates: Bool { didSet { save() } }
    /// Learn names and terms from what is said, and use those that were learned that way.
    @Published var learnsWords: Bool { didSet { save() } }
    /// Look again at the piece that was pasted, to see which names the user corrects there.
    @Published var readsBack: Bool { didSet { save() } }
    /// The user was told about both. Until then nothing is counted and nothing is read.
    @Published private(set) var wordsNewsSeen: Bool { didSet { defaults.set(wordsNewsSeen, forKey: "wordsNewsSeen") } }
    func sawWordsNews() { if !wordsNewsSeen { wordsNewsSeen = true } }
    @Published var dictionary: [String] { didSet { save() } }
    @Published var appTones: [AppToneRule] { didSet { save() } }

    /// `usedBefore`: this Mac has dictated with an older version, so its user is owed a word about the change.
    init(defaults: UserDefaults = .standard, usedBefore: Bool = false) {
        self.defaults = defaults
        hotkey = HotkeyChoice(rawValue: defaults.string(forKey: "hotkey") ?? "") ?? .fn
        fixHotkey = FixHotkeyChoice(rawValue: defaults.string(forKey: "fixHotkey") ?? "") ?? .controlOptionCommandE
        speechLocale = defaults.string(forKey: "speechLocale") ?? "zh_TW"
        secondaryLocale = defaults.string(forKey: "secondaryLocale") ?? "en_US"
        polishEnabled = defaults.object(forKey: "polishEnabled") as? Bool ?? true
        defaultTone = Tone(rawValue: defaults.string(forKey: "defaultTone") ?? "").flatMap { $0 == .aiPrompt ? nil : $0 } ?? .general
        outputLanguage = OutputLanguage(rawValue: defaults.string(forKey: "outputLanguage") ?? "") ?? .same
        promptInEnglish = defaults.bool(forKey: "promptInEnglish")
        restoreClipboard = defaults.object(forKey: "restoreClipboard") as? Bool ?? true
        devVocabulary = defaults.object(forKey: "devVocabulary") as? Bool ?? true
        autoCheckUpdates = defaults.object(forKey: "autoCheckUpdates") as? Bool ?? true
        learnsWords = defaults.object(forKey: "learnsWords") as? Bool ?? true
        readsBack = defaults.object(forKey: "readsBack") as? Bool ?? true
        wordsNewsSeen = defaults.bool(forKey: "wordsNewsSeen")
        dictionary = defaults.stringArray(forKey: "dictionary") ?? []
        let saved = defaults.data(forKey: "appTones").flatMap { try? JSONDecoder().decode([AppToneRule].self, from: $0) }
        if defaults.integer(forKey: "appTonesVersion") >= 1 {
            appTones = saved ?? Settings.defaultAppTones
            promptNews = defaults.stringArray(forKey: "promptNews") ?? []
        } else {
            let (rules, moved) = Settings.movedToPrompts(saved ?? [])
            appTones = saved == nil ? Settings.defaultAppTones : rules
            promptNews = saved != nil || usedBefore ? (saved == nil ? Settings.defaultAppTones.filter { $0.tone == .aiPrompt }.map(\.bundleId) : moved) : []
            defaults.set(1, forKey: "appTonesVersion")
            defaults.set(promptNews, forKey: "promptNews")
            save()
        }
    }

    func promptNewsSeen() { if !promptNews.isEmpty { promptNews = [] } }

    /// UI test only (it runs in a temporary home): the state right after the update.
    func pretendUpdatedForTest() {
        appTones = Settings.defaultAppTones
        promptNews = appTones.filter { $0.tone == .aiPrompt }.map(\.bundleId)
    }

    /// 改回原來的方式: every app the update switched goes back to what it was, unless the user has picked something
    /// else since. An app that had no rule loses it again; 照打 would be a third behaviour nobody had.
    func revertPromptNews() {
        func same(_ id: String) -> (String) -> Bool { { $0.caseInsensitiveCompare(id) == .orderedSame } }
        appTones = appTones.compactMap { rule in
            guard rule.tone == .aiPrompt, promptNews.contains(where: same(rule.bundleId)) else { return rule }
            guard Settings.verbatimBeforePrompts.contains(where: same(rule.bundleId)) else { return nil }
            var r = rule
            r.tone = .verbatim
            return r
        }
        promptNewsSeen()
    }

    private static let promptApps = defaultAppTones.filter { $0.tone == .aiPrompt }.map(\.bundleId)
    var allPromptAppsUsePrompts: Bool { Settings.promptApps.allSatisfy { tone(forBundleId: $0) == .aiPrompt } }

    /// The way back in after 改回原來的方式: the terminals and coding apps, nothing else in the list.
    func usePromptsInCodingApps() {
        var rules = appTones
        for id in Settings.promptApps {
            if let i = rules.firstIndex(where: { $0.bundleId.caseInsensitiveCompare(id) == .orderedSame }) { rules[i].tone = .aiPrompt }
            else { rules.append(AppToneRule(bundleId: id, tone: .aiPrompt)) }
        }
        appTones = rules
    }

    /// Terms used for recognizer biasing and fuzzy word repair.
    var vocabularyTerms: [String] { dictionary + (devVocabulary ? DevVocabulary.terms : []) }

    func tone(forBundleId bundleId: String?) -> Tone {
        ToneResolver.tone(forBundleId: bundleId, rules: appTones, fallback: defaultTone)
    }

    private func save() {
        defaults.set(hotkey.rawValue, forKey: "hotkey")
        defaults.set(fixHotkey.rawValue, forKey: "fixHotkey")
        defaults.set(speechLocale, forKey: "speechLocale")
        defaults.set(secondaryLocale, forKey: "secondaryLocale")
        defaults.set(polishEnabled, forKey: "polishEnabled")
        defaults.set(defaultTone.rawValue, forKey: "defaultTone")
        defaults.set(outputLanguage.rawValue, forKey: "outputLanguage")
        defaults.set(promptInEnglish, forKey: "promptInEnglish")
        defaults.set(restoreClipboard, forKey: "restoreClipboard")
        defaults.set(devVocabulary, forKey: "devVocabulary")
        defaults.set(autoCheckUpdates, forKey: "autoCheckUpdates")
        defaults.set(learnsWords, forKey: "learnsWords")
        defaults.set(readsBack, forKey: "readsBack")
        defaults.set(dictionary, forKey: "dictionary")
        defaults.set(try? JSONEncoder().encode(appTones), forKey: "appTones")
    }
}
