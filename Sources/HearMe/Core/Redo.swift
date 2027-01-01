import Foundation

/// What the user can do with the dictation that was just pasted.
enum RedoChoice: Equatable {
    case tone(Tone)
    /// `.english` or `.traditionalChinese`.
    case language(OutputLanguage)
    /// Back to the text of the first paste.
    case restore
}

/// The last dictation and what became of it. Only in memory, until the next dictation.
struct Pasted: Equatable {
    /// One version of the text. Tone and language are separate: changing one keeps the other.
    struct Version: Equatable {
        var tone: Tone
        /// `.same`: the language that was spoken.
        var language: OutputLanguage = .same
        /// Before the translation; nil when there is none (an English prompt is built in one go).
        var base: String?
        var text: String
    }

    /// The transcript after the word fixes, so that every version starts from what was said and errors do not pile up.
    var raw: String
    var localeId: String
    var bundleId: String?
    var appName: String?
    var first: Version
    /// The version in the document. One that only got as far as the clipboard is `spare`.
    var shown: Version
    /// False while the text is still only on the clipboard.
    var isPasted = true
    /// The user pasted a version by hand: the one before it may still be there, so there is no way back.
    var pastedByHand = false
    /// Made, but not put in the document: choosing the same again needs no model.
    var spare: Spare?
    /// Its line in the history.
    var historyId: UUID?
    /// The user's words that were put in for what was heard.
    var words: [WordLine] = []
    /// What the recogniser wrote, before any word was put in: it tells which 拾光簿 was 時光部.
    var said = ""
    /// Everything with all the words in it, from before the first 改回. `shown` is nil once another version is there.
    var whole: Whole?
    struct Whole: Equatable { var raw: String, first: Version, shown: Version? }
    struct Spare: Equatable { var choice: RedoChoice, version: Version, untranslated: [String] }

    var isTerminal: Bool { Settings.isTerminal(bundleId) }
    var canRestore: Bool { shown.text != first.text && !pastedByHand }
    /// 翻成英文 and 翻成中文, where they would do something. Both for half-and-half text.
    var languages: [OutputLanguage] { [.english, .traditionalChinese].filter { Translator.isNeeded(shown.text, to: $0) } }
}

/// Makes the new version. The model is passed in, so that the rules can be tested without it.
struct Redo {
    enum Outcome: Equatable {
        case made(Pasted.Version, untranslated: [String])
        /// The same text came out; the tone counts as changed.
        case same(Pasted.Version)
        /// Not done, or only half of it: nothing may be pasted.
        case failed
    }

    var clean: (PolishRequest) async -> (String, Bool) = Polisher.clean
    var translate: (String, OutputLanguage, Tone) async -> Translator.Result = { await Translator.translate($0, to: $1, tone: $2) }
    var prompt: (PolishRequest, Bool) async -> PromptDraft? = Polisher.prompt
    var dictionary: [String] = []
    var corrections: [Correction] = []
    /// The user's words, in text that is not a translation.
    var fix: @MainActor (String) -> String = { $0 }

    /// True when the choice can be made without the model.
    static func isInstant(_ choice: RedoChoice, on p: Pasted) -> Bool {
        switch choice {
        case .restore: return true
        case _ where p.spare?.choice == choice: return true
        case .language(let to): return p.shown.base.map { !Translator.isNeeded($0, to: to) } ?? false
        case .tone(let t): return t == .verbatim && p.shown.language == .same
        }
    }

    func run(_ choice: RedoChoice, on p: Pasted) async -> Outcome {
        if let spare = p.spare, spare.choice == choice { return .made(spare.version, untranslated: spare.untranslated) }
        var new: Pasted.Version, left: [String] = []
        switch choice {
        case .restore: return .made(p.first, untranslated: [])
        case .language(let target):
            if p.shown.tone == .aiPrompt, let built = await makePrompt(p, target) { return finish(built, p) }
            guard let base = p.shown.base else { return .failed }
            guard let (made, l) = await translated(base, tone: p.shown.tone, to: target, p) else { return .failed }
            (new, left) = (made, l)
        case .tone(let tone):
            if tone == .aiPrompt, let built = await makePrompt(p, p.shown.language) { return finish(built, p) }
            let (cleaned, used) = await clean(request(p, tone))
            // Without the model `clean` returns the words as they were said. That is not the tone that was asked for;
            // fewer than 4 characters never go to the model, and then there is nothing to change either.
            guard used || tone == .verbatim || p.raw.trimmingCharacters(in: .whitespacesAndNewlines).count < 4 else { return .failed }
            let base = await fix(fixed(TaiwanText.repair(cleaned, localeId: p.localeId)))
            guard let (made, l) = await translated(base, tone: tone, to: p.shown.language, p) else { return .failed }
            (new, left) = (made, l)
        }
        return finish((new, left), p)
    }

    private func finish(_ r: (Pasted.Version, [String])?, _ p: Pasted) -> Outcome {
        guard let (version, left) = r, !version.text.isEmpty else { return .failed }
        return version.text == p.shown.text ? .same(version) : .made(version, untranslated: left)
    }

    /// nil: not one line could be translated.
    private func translated(_ base: String, tone: Tone, to target: OutputLanguage, _ p: Pasted) async -> (Pasted.Version, [String])? {
        guard target != .same, Translator.isNeeded(base, to: target) else {
            return (.init(tone: tone, base: base, text: laidOut(base, tone, p)), [])
        }
        let t = await translate(base, target, tone)
        guard !t.failed else { return nil }
        return (.init(tone: tone, language: target, base: base, text: laidOut(fixed(t.text), tone, p)), t.untranslated)
    }

    /// The four parts are cut from what was said, so a change of language builds them again.
    /// Outer nil: the speech is in a language this tone cannot do, and the ordinary way has to. Inner nil: failed.
    private func makePrompt(_ p: Pasted, _ target: OutputLanguage) async -> (Pasted.Version, [String])?? {
        // Chinese parts from English speech: build them in English, then translate line by line.
        let toChinese = target == .traditionalChinese && !PromptText.hasHan(p.raw)
        guard let draft = await prompt(request(p, .aiPrompt), target == .english)?.mapText(fixed) else { return .none }
        guard draft.usedModel, !(draft.english && draft.untranslated.count == draft.lines.count) else { return .some(nil) }
        let text = draft.text(oneLine: false)
        if toChinese { return .some(await translated(text, tone: .aiPrompt, to: target, p)) }
        return .some((.init(tone: .aiPrompt, language: draft.english ? .english : .same, base: draft.english ? nil : text,
                            text: draft.text(oneLine: p.isTerminal)), draft.untranslated))
    }

    private func laidOut(_ text: String, _ tone: Tone, _ p: Pasted) -> String {
        guard tone == .aiPrompt, p.isTerminal else { return text }
        return text.replacingOccurrences(of: "\\s*\\n\\s*", with: " | ", options: .regularExpression)
    }

    private func fixed(_ s: String) -> String { CorrectionRules.apply(s, corrections: corrections).0 }

    private func request(_ p: Pasted, _ tone: Tone) -> PolishRequest {
        PolishRequest(raw: p.raw, tone: tone, outputLanguage: .same, dictionary: dictionary, appName: p.appName, speechLocale: p.localeId, corrections: corrections)
    }
}

// MARK: what it is called

extension Tone {
    /// Without the explanation in brackets.
    var name: String { self == .aiPrompt ? "AI 提示" : self == .verbatim ? "照打" : label }
    var hint: String {
        switch self {
        case .general: return "清楚自然，平常用"
        case .formal: return "給客戶或主管，用「您」"
        case .casual: return "像傳訊息給朋友"
        case .aiPrompt: return "交代 AI 做事，分成目標、背景、限制、驗收"
        case .verbatim: return "只拿掉「嗯、呃」這類字，不改寫"
        }
    }
}

extension RedoChoice {
    /// 翻成英文, 換成正式, 還原.
    var verb: String {
        switch self {
        case .tone(let t): return "換成\(t == .aiPrompt ? " " : "")\(t.name)"
        case .language(let l): return "翻成\(l == .english ? "英文" : "中文")"
        case .restore: return "還原"
        }
    }
    /// 正式, 英文, 正式（英文）: what the text is now.
    func name(of v: Pasted.Version, first: Pasted.Version, compact: Bool = false) -> String {
        let language = v.language == .same ? nil : v.language == .traditionalChinese ? "中文" : v.language.name
        switch self {
        case .restore: return "第一次"
        case .tone: return language.map { compact ? v.tone.name + $0 : "\(v.tone.name)（\($0)）" } ?? v.tone.name
        case .language(let to):
            let spoken = to == .english ? "英文" : "中文"
            return v.tone == first.tone ? spoken : compact ? v.tone.name + spoken : "\(v.tone.name)（\(spoken)）"
        }
    }
}
