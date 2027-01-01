import AppKit
import Foundation

enum PipelineState: Equatable {
    case idle
    case listening(mode: DictationMode)
    case polishing
    case done(String)
    /// The text is ready and on the clipboard, but did not reach the app.
    case notPasted(String, noPermission: Bool)
    case error(HUDNotice)
    /// A short message that is not about a dictation in progress, e.g. "記住了".
    case notice(HUDNotice)

    var isFinished: Bool {
        switch self {
        case .done, .notPasted, .error, .notice: return true
        default: return false
        }
    }
}

/// What the HUD says about a pasted dictation besides its text.
struct PasteReport: Equatable {
    var rows: [String] = []
    var translated = false
    /// Name of the language a translation went to.
    var language = "英文"
    var untranslated: [String] = []
    enum Fallback: Equatable { case none, notPolished, notTranslated }
    var fallback = Fallback.none
    /// The first prompt after the update: say what changed and offer the way back.
    var isNews = false
    /// The selection was rewritten. If the request was misheard, ⌘Z is the way back.
    var replaced = false
    /// "已換成正式", "已還原": the pasted text was exchanged for another version.
    var changed: String?
    /// The user pasted the new version, so the old one may still be there: nothing on the HUD can undo that.
    var pastedByHand = false
    /// Why the model did not run, when it is not there at all.
    var modelProblem: String?
    /// The note, when it has to say more than what went wrong: where to turn translation on.
    var hint: String?
    /// A switch in System Settings fixes it, so the button goes there.
    var opensSystemSettings = false
    /// Said once per reason; counted only when it was really shown.
    var onceKey: String?
    /// Lists the user's words that were put in, each with 改回.
    var showsWords = false
    /// The first time: words will be learned, and the pasted piece looked at again. Nothing is before this was seen.
    var isWordsNews = false
    /// Under the text of a translation: the small model does get things wrong.
    var caution: String? { translated ? "翻譯可能有錯，送出前看一下。" : nil }

    var title: String {
        if replaced { return "已換掉選取的文字" }
        if let changed { return changed + (untranslated.isEmpty ? "" : "，有 \(untranslated.count) 句沒翻") }
        switch fallback {
        case .notPolished: return "已貼上，沒有整理"
        case .notTranslated: return "已貼上，沒有翻成\(language)"
        case .none: return !untranslated.isEmpty ? "已貼上，有 \(untranslated.count) 句沒翻成\(language)" : translated ? "已貼上（\(language)）" : "已貼上"
        }
    }

    /// Replaces the pasted text on the HUD when something went wrong with it.
    var note: String? {
        if replaced { return "按 ⌘Z 可以復原。" }
        if let hint { return hint }
        if let s = untranslated.first { return "保留原文：「\(s)」" }
        switch fallback {
        case .notPolished: return (modelProblem ?? "這次沒整理好，") + "貼的是你說的原話。"
        case .notTranslated: return (modelProblem ?? "這次沒翻好，") + "貼的是你說的原話。"
        case .none: return nil
        }
    }

    /// Only a title.
    var isOneLine: Bool { note == nil && rows.isEmpty && caution == nil && !isNews && !isWordsNews }

    /// Why nothing could be translated.
    mutating func explain(_ why: (text: String, canOpenSettings: Bool)?) {
        modelProblem = why?.text
        guard let why, why.canOpenSettings else { return }
        opensSystemSettings = true
        hint = why.text.trimmingCharacters(in: ["。"]) + "，所以不能翻譯。貼的是原話。"
    }

    mutating func explain(_ w: ModelLanguages.Status) {
        modelProblem = Polisher.preparing
        opensSystemSettings = w.canOpenSettings
        hint = "貼的是你說的原話。" + w.advice
    }

    init() {}
    static let notPolished: PasteReport = { var r = PasteReport(); r.fallback = .notPolished; return r }()
    init(_ d: PromptDraft) {
        rows = d.isSectioned ? d.rows : []
        untranslated = d.untranslated
        let allLeft = d.english && untranslated.count == d.lines.count
        translated = d.english && !allLeft
        fallback = allLeft ? .notTranslated : d.usedModel ? .none : .notPolished
        if allLeft { untranslated = [] }
    }
    /// An ordinary dictation: says something only when a translation was asked for.
    init(_ t: Translator.Result, to language: OutputLanguage) {
        self.language = language.name
        fallback = t.failed ? .notTranslated : .none
        translated = !t.failed
        untranslated = t.failed ? [] : t.untranslated
    }
}

/// A question about the selection, for the answer window.
struct Question: Equatable {
    var selected: String
    var text: String
    var app: String?
    var asked = Date()
    /// A change that was asked for, already made. It is shown; only 換掉原文 puts it over the original.
    var rewritten: String?
    /// Text on a terminal screen cannot be replaced; pasting would land at the prompt.
    var canReplace: Bool { rewritten != nil && !Settings.isTerminal(app) }
    func isStillSelected(_ now: String?) -> Bool {
        now == selected     // exactly: the line break of a whole line is put back with the change
    }
}

enum DictationMode: String { case dictate, command }

/// Orchestrates one dictation: hotkey → mic → transcriber → polisher → paste → history.
@MainActor
final class Pipeline: ObservableObject {
    @Published private(set) var state: PipelineState = .idle
    @Published private(set) var finalText = ""
    @Published private(set) var volatileText = ""
    /// How loud the microphone is, 0–1, measured.
    @Published private(set) var level: Float = 0
    /// ⌘V is on its way: too late to cancel.
    @Published var isPasting = false

    /// The last dictation, for another language or tone. Gone with the next one; see PipelineRedo.
    @Published var pasted: Pasted?
    /// What the pasted text is being changed to; the state is `.polishing` then.
    @Published var redoing: RedoChoice?
    /// The app `pasted` is in.
    var pastedApp: NSRunningApplication?
    /// The user typed, clicked or went elsewhere after the paste.
    var isTouched = false
    /// On the clock of `NSEvent.timestamp`: input before it was not after the paste.
    var pastedAt: TimeInterval = 0
    let inputWatch = InputWatch()
    var redoTask: Task<Redo.Outcome, Never>?
    /// The menu with the choices is open: keys and clicks are for it, and the HUD stays.
    var isMenuOpen: () -> Bool = { false }
    /// Tests put a stand-in for the model here.
    var makeRedo: () -> Redo = { Redo() }
    /// Why nothing can be made with the model; nil when it can.
    var redoProblem: () -> HUDNotice? = { HUDNotice.cannotRedo }

    let settings: Settings
    /// The user's own words: what is put in, and what is learned.
    let words: MyWords
    let pasteWatch = PasteWatch()
    /// Words whose 改回 takes long enough to say so.
    @Published var exchanging: Set<String> = []
    /// How many dictations there were: the word about learning waits for the third.
    var dictations: () -> Int = { History.shared.recent(3).count }
    private let capture = AudioCapture()
    private var transcriber: Transcriber?
    private var startedAt: Date? { didSet { isRecording = startedAt != nil } }
    /// The microphone is open; before that nothing the user says is heard.
    @Published private(set) var isRecording = false
    private var targetApp: NSRunningApplication?
    private var selectedText: String?
    private(set) var mode: DictationMode = .dictate
    /// The last dictation, when it is still only on the clipboard.
    var unpastedText: String?
    /// The last dictation as the user fixed and copied it.
    var fixedCopy: String?
    /// The last dictation as the user left it after 記住 without copying. Not every edit can be learned, so it cannot be made again from the corrections.
    /// `entry`: the history line it belongs to.
    var remembered: (entry: UUID, text: String)?
    /// True while the pointer rests on the HUD; a finished result then stays.
    var isHovered: () -> Bool = { false }
    private(set) var report = PasteReport()
    var onQuestion: ((Question) -> Void)?
    /// The user was told that the model is still being downloaded.
    var onModelPreparing: () -> Void = {}
    /// What was heard, as the recogniser wrote it, while a dictation is worked on.
    private var heard: Heard?
    /// A cancelled dictation, for a minute (the menu keeps 還是要貼上 after the HUD is gone) or until the next one. Only in memory.
    @Published private(set) var undo: Heard?
    private var undoTimer: Timer?
    struct Heard: Equatable { var text: String, localeId: String, audioSeconds: Double }
    private var toldModelMissing = false
    private var told = Set<String>()
    private var hideAt = Date.distantPast
    private(set) var shownAt = Date.distantPast
    private var hideTimer: Timer?
    private var startTask: Task<Void, Never>?
    private var startFinished = false
    /// Bumped by every start / cancel / failure. Work that wakes up from an await with an old number must
    /// not touch the state: a late task used to paste after 取消, or hide the window of the next dictation.
    private(set) var session = 0
    private var activity: NSObjectProtocol?

    init(settings: Settings, words: MyWords? = nil) {
        self.settings = settings
        self.words = words ?? MyWords(settings: settings)
        inputWatch.onInput = { [weak self] in self?.userDidSomething(at: $0) }
        capture.onInterrupted = { [weak self] message in
            guard let self, self.isListening else { return }
            Log.warn("capture interrupted, finishing with what was heard: \(message)")
            self.stop()
        }
    }

    var isListening: Bool {
        if case .listening = state { return true }
        return false
    }

    /// Cancelling still keeps the text from being pasted.
    var canCancel: Bool { (isListening || state == .polishing) && !isPasting }

    /// Returns false when a dictation is still being worked on.
    @discardableResult
    func start(mode: DictationMode) -> Bool {
        // Another version is not worth losing the first words of a new dictation for.
        guard !isPasting, state == .idle || state.isFinished || redoing != nil else {
            Log.info("start ignored: \(stateName)")
            return false
        }
        session += 1
        let mine = session
        hideTimer?.invalidate()
        forgetPasted()
        TextInjector.settle()
        unpastedText = nil
        (undo, heard, level, isPasting) = (nil, nil, 0, false)
        self.mode = mode
        report = PasteReport()
        targetApp = Self.frontApp()
        finalText = ""
        volatileText = ""
        selectedText = nil
        transcriber = nil
        startedAt = nil
        // Straight from done/error to listening: a detour through .idle hid the HUD and reset the hotkey.
        state = .listening(mode: mode)
        startFinished = false
        endActivity()
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "dictation")
        RunMarker.stage("listening")
        EventLog.record("dictation-start", app: targetApp?.bundleIdentifier, detail: mode == .command ? "command" : "dictate")
        Log.info("start mode=\(mode.rawValue) app=\(targetApp?.bundleIdentifier ?? "-")")
        startTask = Task {
            defer { if session == mine { startFinished = true } }
            do {
                if mode == .command {
                    let selection = await TextInjector.copySelection()
                    guard session == mine else { return }
                    selectedText = selection
                    if (selection ?? "").isEmpty {
                        throw DictationError.noSelection
                    }
                }
                let t = Transcriber()
                let locale = settings.speechLocale, second = settings.secondaryLocale
                t.onUpdate = { [weak self] f, v in
                    guard let self, self.session == mine else { return }
                    self.finalText = TaiwanText.repair(f, localeId: locale)
                    self.volatileText = TaiwanText.repair(v, localeId: locale)
                }
                let dict = settings.vocabularyTerms + words.corrections.rightSides
                let started = await withTimeout(20) { () -> Error? in
                    do { try await t.start(localeId: locale, secondaryLocaleId: second, contextualStrings: dict); return nil } catch { return error }
                }
                guard let started else {
                    await t.cancel()
                    throw DictationError.startTimeout
                }
                if let error = started { throw error }
                guard session == mine, isListening else {
                    // Stopped while we were starting up.
                    await t.cancel()
                    return
                }
                transcriber = t
                let format = try await capture.start { [weak self] buffer, time in
                    t.feed(buffer, at: time)
                    let level = AudioCapture.level(of: buffer)
                    DispatchQueue.main.async { if let self, self.session == mine, self.isListening { self.level = level } }
                }
                guard session == mine else { return }
                Log.info("capture started: \(format.sampleRate) Hz ch=\(format.channelCount)")
                startedAt = Date()
            } catch {
                guard session == mine, isListening else { return }
                EventLog.record("start-failed", error: error)
                Log.warn("start failed: \(error.localizedDescription)")
                await fail(.startFailed(error))
            }
        }
        return true
    }

    func stop() {
        guard isListening else {
            Log.info("stop ignored: \(stateName)")
            return
        }
        let mine = session
        let stoppedAt = Date()
        Log.info("stop")
        capture.stop()
        let audioSeconds = startedAt.map { Date().timeIntervalSince($0) } ?? 0
        state = .polishing
        RunMarker.stage("polishing")
        Task {
            // If start-up has not finished yet, give it a moment, then give up on it.
            if !startFinished {
                let done = await withTimeout(3) { [startTask] in await startTask?.value }
                if done == nil { Log.warn("start-up still pending after stop; cancelling") }
            }
            guard session == mine else { return }
            capture.stop()
            let t0 = Date()
            var rawText = ""
            var spokenLocale = settings.speechLocale
            if let t = transcriber {
                let finished = await withTimeout(8) { await t.finish() }
                if let finished {
                    rawText = finished.text
                    spokenLocale = finished.localeId.isEmpty ? spokenLocale : finished.localeId
                } else {
                    Log.warn("finish timed out; using partial text")
                    EventLog.record("finish-timeout")
                    rawText = t.currentText
                    await t.cancel()
                }
            }
            guard session == mine else { return }
            let transcribeSeconds = Date().timeIntervalSince(t0)
            transcriber = nil
            EventLog.record("transcribed", seconds: audioSeconds, chars: rawText.count)
            Log.info("raw (\(String(format: "%.2f", transcribeSeconds))s, audio \(String(format: "%.1f", audioSeconds))s): \(Log.redact(rawText))")
            await work(on: Heard(text: rawText, localeId: spokenLocale, audioSeconds: audioSeconds), transcribeSeconds: transcribeSeconds, stoppedAt: stoppedAt)
        }
    }

    /// From what was heard to the paste.
    private func work(on input: Heard, transcribeSeconds: Double, stoppedAt: Date) async {
        let mine = session
        heard = input
        let spokenLocale = input.localeId, audioSeconds = input.audioSeconds, rawText = input.text
        if mode == .dictate, let front = Self.frontApp() { targetApp = front }
        let bundleId = targetApp?.bundleIdentifier
        // A spoken request is not text, and there is no place to say what was replaced in it: only what the user
        // said has to be replaced.
        let prepared: (text: String, swaps: [MyWords.Swap]) = mode == .dictate ? words.prepare(rawText, localeId: spokenLocale, app: bundleId)
            : (TextRules.prepare(rawText, localeId: spokenLocale, store: words.corrections, terms: settings.devVocabulary ? settings.vocabularyTerms : nil), [])
        let raw = prepared.text
        var swaps = prepared.swaps
        guard !raw.isEmpty else { return finish(.nothingHeard) }
        let tone = settings.tone(forBundleId: bundleId)
        let t1 = Date()
        var output: String
        var prompt: PromptDraft?
        var translation: Translator.Result?
        var isRaw = false
        var first: Pasted.Version?
        func fixed(_ s: String) -> String {
            let r = words.apply(s, app: bundleId)
            swaps = MyWords.merged(swaps, r.swaps)
            return r.text
        }
        if mode == .command, let selected = selectedText {
            @MainActor func ask(rewritten: String? = nil) {
                EventLog.record(rewritten == nil ? "question" : "rewrite-shown", chars: selected.count, app: bundleId)
                setIdle()
                onQuestion?(Question(selected: selected, text: raw, app: bundleId, asked: stoppedAt, rewritten: rewritten))
            }
            if Explainer.intent(of: raw) == .answer { return ask() }
            guard session == mine else { return }
            do {
                let changed = try await Polisher.applyCommand(selected: selected, instruction: raw, speechLocale: spokenLocale)
                guard session == mine else { return }
                // Three design reviews each found wording or text that slipped past every rule for when to paste
                // over the selection, so that is never decided here: the user sees the result and presses 換掉原文.
                return Explainer.isExplanation(changed, insteadOf: selected, instruction: raw) ? ask() : ask(rewritten: changed)
            } catch {
                guard session == mine else { return }
                EventLog.record("command-failed", error: error)
                let notice = Polisher.editFailure(error)
                if Polisher.watchStatus == .preparing { onModelPreparing() }
                await fail(notice)
                return
            }
        } else if settings.polishEnabled {
            let request = PolishRequest(
                raw: raw, tone: tone, outputLanguage: settings.outputLanguage,
                dictionary: words.dictionary(for: raw), appName: targetApp?.localizedName,
                speechLocale: spokenLocale, corrections: words.corrections.items
            )
            if tone == .aiPrompt, let draft = await Polisher.prompt(request, english: settings.promptInEnglish) {
                prompt = draft.english ? draft.mapText { words.corrections.apply($0).0 } : draft.mapText(fixed)
            }
            if let prompt {
                output = prompt.text(oneLine: Settings.isTerminal(bundleId))
                let isEnglish = prompt.english && prompt.untranslated.count < prompt.lines.count
                first = .init(tone: prompt.usedModel ? tone : .verbatim, language: isEnglish ? .english : .same,
                              base: isEnglish ? nil : prompt.text(oneLine: false), text: output)
            } else {
                let written = await Polisher.write(request)
                (output, translation) = (written.text, written.translation)
                isRaw = tone != .verbatim && !written.usedModel && Polisher.waiting != nil
                // Without the model these are the words as they were said, whatever tone was asked for.
                first = .init(tone: written.usedModel ? tone : .verbatim, language: written.translation.map { $0.failed ? .same : settings.outputLanguage } ?? .same,
                              base: fixed(written.base), text: output)
                if tone == .aiPrompt, Settings.isTerminal(bundleId) { output = output.replacingOccurrences(of: "\\s*\\n\\s*", with: " ", options: .regularExpression) }
            }
        } else {
            output = TextRules.basicCleanup(raw)
        }
        guard session == mine else { return }
        // Last word goes to what the user taught us: the model may have written the mistake itself.
        // In a translation only what the user said exactly; a sound means nothing there.
        if prompt == nil { output = translation?.failed == false ? words.corrections.apply(output).0 : fixed(output) }
        let polishSeconds = Date().timeIntervalSince(t1)
        guard !output.isEmpty else { return finish(.nothingLeft) }
        // Dictation goes where the cursor is now.
        if let front = Self.frontApp() {
            targetApp = front
        } else if let app = targetApp, NSWorkspace.shared.frontmostApplication != app {
            app.activate()
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard session == mine else { return }
        }
        RunMarker.stage("pasting")
        isPasting = true
        if mode == .dictate { watchInput(in: targetApp) }     // before ⌘V: whatever is typed from here on may come after the text
        let outcome = await deliver(output)
        if session == mine { isPasting = false }
        EventLog.record("paste", seconds: polishSeconds, chars: output.count, app: targetApp?.bundleIdentifier, detail: outcome.eventName)
        Log.info("output (\(String(format: "%.2f", polishSeconds))s, tone \(tone.rawValue)) app=\(targetApp?.bundleIdentifier ?? "-") paste=\(outcome.rawValue): \(Log.redact(output))")
        let entry = HistoryEntry(
            date: Date(), app: targetApp?.bundleIdentifier, mode: mode.rawValue, tone: tone.rawValue,
            raw: raw, output: output, audioSeconds: audioSeconds,
            transcribeSeconds: transcribeSeconds, polishSeconds: polishSeconds,
            translated: prompt.map { $0.english && $0.untranslated.count < $0.lines.count } ?? (translation.map { !$0.failed } ?? false)
        )
        History.shared.append(entry)
        guard session == mine else { return }
        if mode == .dictate {
            var version = first ?? .init(tone: .verbatim, base: output, text: output)
            version.text = output
            pasted = Pasted(raw: raw, localeId: spokenLocale, bundleId: targetApp?.bundleIdentifier, appName: targetApp?.localizedName,
                            first: version, shown: version, isPasted: outcome == .pasted, historyId: entry.id)
            // The model may have left a word out; then nothing was put in. A translation writes it in its own way.
            let told = version.language == .same ? swaps.filter { output.contains($0.written) } : swaps.filter { (version.base ?? raw).contains($0.written) }
            pasted?.words = told.map { WordLine(swap: $0) }
            pasted?.said = rawText
            words.wasPut(told)
        }
        if let prompt { report = makeReport(prompt) }
        else if let translation { report = makeReport(PasteReport(translation, to: settings.outputLanguage)) }
        else if mode == .dictate, tone == .verbatim || !settings.polishEnabled, let r = notTranslatedReport(output, bundleId: bundleId) { report = r }
        else if isRaw { report = makeReport(.notPolished) }
        if mode == .dictate {
            report.showsWords = true
            if outcome == .pasted { learn(from: output, isTranslated: pasted?.shown.language != .same, isPrompt: prompt != nil) }
            report.isWordsNews = outcome == .pasted && report.isOneLine && pasted?.words.isEmpty == true && isWordsNewsDue
        }
        show(outcome, of: output)
    }

    /// Never before the third dictation, and one piece of news at a time.
    private var isWordsNewsDue: Bool { settings.learnsWords && !settings.wordsNewsSeen && settings.promptNews.isEmpty && dictations() >= 3 }

    static let selectionChanged = HUDNotice(.info, title: "選取的文字變了，沒有換掉", detail: "改好的內容已複製。重新選取要換的那段，再按 ⌘V。", seconds: 8)

    /// 換掉原文: the window may have been open for a while, so the same text has to be selected still.
    func replaceSelection(_ q: Question, pid: pid_t? = nil) async {
        guard let text = q.rewritten, q.canReplace, state == .idle || state.isFinished else { return }
        let mine = session
        if pid == nil, let app = targetApp, NSWorkspace.shared.frontmostApplication != app { app.activate() }
        try? await Task.sleep(nanoseconds: 150_000_000)     // the keyboard goes back to the app behind the window
        let now = await TextInjector.copySelection(pid: pid)
        guard session == mine else { return }
        guard q.isStillSelected(now) else {
            EventLog.record("replace-moved")
            TextInjector.leaveOnClipboard(text)
            notify(Self.selectionChanged)
            return
        }
        report = PasteReport()
        report.replaced = true
        let outcome = await deliver(text, pid: pid)
        EventLog.record("replace", chars: text.count, app: q.app, detail: outcome.eventName)
        guard session == mine else { return }
        show(outcome, of: text)
    }

    /// Tests only: ⌘V goes to this process and nowhere else.
    var pastePid: pid_t?
    /// Tests only: where the pasted text is, when no window can have the keyboard.
    var pasteField: (@Sendable () -> PasteField?)?

    /// Paste, and keep watching for the user's own ⌘V when nothing took the text. `pid`: tests only.
    func deliver(_ output: String, pid: pid_t? = nil) async -> TextInjector.PasteOutcome {
        let mine = session
        if mode == .dictate { fixedCopy = nil }
        let outcome = await TextInjector.paste(output, restoreClipboard: settings.restoreClipboard, pid: pid ?? pastePid) { [weak self] in
            self?.pastedLate(output)
        }
        if session == mine, outcome != .pasted { unpastedText = output }
        return outcome
    }

    func makeReport(_ draft: PromptDraft) -> PasteReport { makeReport(PasteReport(draft)) }

    /// A language is chosen, but this dictation did not go through the model.
    /// Said once per reason, app and language: it is what the user set up.
    func notTranslatedReport(_ output: String, bundleId: String?) -> PasteReport? {
        let target = settings.outputLanguage
        guard Translator.isNeeded(output, to: target) else { return nil }
        let reason: String, hint: String
        if !settings.polishEnabled {
            (reason, hint) = ("off", "「用 AI 整理」關著。要翻譯，從選單列的 Hear Me 打開它。")
        } else if ToneResolver.rule(forBundleId: bundleId, rules: settings.appTones) != nil {
            (reason, hint) = ("app", "這個 App 的語氣是「照打」。要翻譯，到設定的「每個 App 的語氣」換一個。")
        } else {
            (reason, hint) = ("default", "「預設語氣」是「照打」。要翻譯，到設定換一個語氣。")
        }
        let key = "\(reason)|\(bundleId ?? "")|\(target.rawValue)"
        guard !told.contains(key) else { return nil }
        var r = PasteReport(Translator.Result(text: output, untranslated: [output]), to: target)
        r.hint = hint
        r.onceKey = key
        return r
    }

    func makeReport(_ report: PasteReport) -> PasteReport {
        var r = report
        if r.fallback == .notPolished, !Polisher.isAvailable {
            // The model is off: once is enough.
            if toldModelMissing { r.fallback = .none } else {
                r.modelProblem = Polisher.whyUnavailable?.text
                if let w = Polisher.waiting { r.explain(w) }
            }
            toldModelMissing = true
        }
        // Said every time: the text that was pasted is in the wrong language.
        if r.fallback == .notTranslated {
            if let w = Polisher.waiting { r.explain(w) } else { r.explain(Polisher.whyUnavailable) }
        }
        if r.fallback != .none, Polisher.watchStatus == .preparing { onModelPreparing() }
        // Said once, so it waits for a paste that shows what changed: "git status" or a failure does not.
        r.isNews = !settings.promptNews.isEmpty && r.note == nil && !r.rows.isEmpty
        return r
    }

    func show(_ outcome: TextInjector.PasteOutcome, of output: String) {
        switch outcome {
        // A long sentence takes longer to check for wrong characters.
        case .pasted:
            if let key = report.onceKey { told.insert(key) }
            let least: Double = report.isNews || report.isWordsNews ? 20 : report.showsWords && pasted?.words.isEmpty == false ? 8 :report.opensSystemSettings ? 15 : !report.untranslated.isEmpty || report.fallback == .notTranslated ? 8 : 0
            // One line: nothing on it takes long to read. The time is for checking the text and choosing something else.
            finish(.done(output), after: report.isOneLine ? max(least, min(10, 6 + Double(output.count) / 20)) : max(least, min(12, 6 + Double(output.count) / 10)))
        case .notRead: finish(.notPasted(output, noPermission: false), after: 12)
        case .noPermission: finish(.notPasted(output, noPermission: true), after: 15)
        }
    }

    /// The app was slow, or the user pressed ⌘V: say so instead of asking for a second paste.
    /// Also counts after the HUD is gone; the edit panel must not claim the sentence was never pasted.
    func pastedLate(_ text: String) {
        guard unpastedText == text else { return }
        unpastedText = nil
        if pasted?.isPasted == false {
            pasted?.isPasted = true
            watchInput(in: Self.frontApp())
        }
        switch state {
        case .notPasted(text, _): break
        case .notice(let n) where n.title == HUDNotice.notPastedYet(noPermission: false).title: break
        default: return
        }
        EventLog.record("pasted-late")
        show(.pasted, of: text)     // only now can the user check the sentence, so 改這句 stays as long as usual
    }

    /// Show a short message unless a dictation is running.
    func notify(_ notice: HUDNotice) {
        guard state == .idle || state.isFinished else { return }
        finish(.notice(notice), after: notice.seconds)
    }

    /// The app the user is typing in; never Hear Me itself (its correction window may be open).
    static func frontApp() -> NSRunningApplication? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        return app
    }

    /// State name without the dictated text, for the log.
    private var stateName: String {
        switch state {
        case .idle: return "idle"
        case .listening: return "listening"
        case .polishing: return "polishing"
        case .done: return "done"
        case .notPasted: return "notPasted"
        case .error: return "error"
        case .notice: return "notice"
        }
    }

    /// Test/evidence hook: put the pipeline in a given state without any audio.
    func debugSet(state: PipelineState, finalText: String, volatileText: String, report: PasteReport = PasteReport(), mode: DictationMode = .dictate) {
        self.mode = mode
        self.report = report
        self.finalText = finalText
        self.volatileText = volatileText
        heard = nil
        if case .listening = state { isRecording = true } else { isRecording = false }
        self.state = state
    }

    /// Esc, the close button or the menu. Once is enough, because it can be taken back.
    func cancelByUser() {
        guard canCancel else { if !state.isFinished { cancel() }; return dismissResult() }
        if redoing != nil {
            EventLog.record("redo-cancelled")
            session += 1
            stopRedo()
            return finish(.notice(.redoCancelled), after: HUDNotice.redoCancelled.seconds)
        }
        let live = finalText + volatileText
        let taken = heard ?? Heard(text: live, localeId: settings.speechLocale, audioSeconds: startedAt.map { Date().timeIntervalSince($0) } ?? 0)
        let wasCommand = mode == .command
        cancel()
        if wasCommand { return finish(.notice(.commandCancelled), after: HUDNotice.commandCancelled.seconds) }
        let text = taken.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let notice = HUDNotice.cancelled(text)
        finish(.notice(notice), after: notice.seconds)
        undo = taken
        undoTimer?.invalidate()
        let t = Timer(timeInterval: 60, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.undo = nil } }
        RunLoop.main.add(t, forMode: .common)
        undoTimer = t
    }

    /// 還是要貼上: go on from what was heard.
    func pasteAnyway() {
        guard let taken = undo, state == .idle || state.isFinished else { return }
        EventLog.record("cancel-undone")
        session += 1
        undo = nil
        hideTimer?.invalidate()
        TextInjector.settle()
        report = PasteReport()
        state = .polishing
        RunMarker.stage("polishing")
        Task { await work(on: taken, transcribeSeconds: 0, stoppedAt: Date()) }
    }

    /// Hard reset from any state; used before an update and as the escape hatch.
    func cancel() {
        Log.info("cancel from \(stateName)")
        EventLog.record("cancelled")
        session += 1
        capture.stop()
        startTask?.cancel()
        let t = transcriber
        transcriber = nil
        Task { await t?.cancel() }
        setIdle()
    }

    private func fail(_ notice: HUDNotice) async {
        Log.warn("fail: \(notice.title)")
        let mine = session
        capture.stop()
        let t = transcriber
        transcriber = nil
        await t?.cancel()
        guard session == mine else { return }
        finish(.error(notice), after: notice.seconds)
    }

    /// Nothing went wrong, there is just nothing to paste.
    private func finish(_ notice: HUDNotice) { finish(.error(notice), after: notice.seconds) }

    private func setIdle() {
        (heard, undo, isPasting) = (nil, nil, false)
        stopRedo()
        state = .idle
        endActivity()
        RunMarker.stage("idle")
    }

    private func endActivity() {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    func finish(_ result: PipelineState, after seconds: TimeInterval) {
        (heard, isPasting) = (nil, false)
        state = result
        shownAt = Date()
        // VoiceOver reads the message first; only then can the user get to the button.
        let seconds = NSWorkspace.shared.isVoiceOverEnabled ? seconds * 2 : seconds
        endActivity()
        RunMarker.stage("idle")
        hideAt = Date().addingTimeInterval(seconds)
        hideTimer?.invalidate()
        // Polling keeps this independent of mouse-entered events, which a background app does not always get.
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, self.state.isFinished else { t.invalidate(); return }
                if case .done = self.state, Date().timeIntervalSince(self.shownAt) >= 5 {
                    if self.report.isNews { self.settings.promptNewsSeen() }
                    if self.report.isWordsNews { self.settings.sawWordsNews() }
                }
                if self.isHovered() || self.isMenuOpen() { self.hideAt = max(self.hideAt, Date().addingTimeInterval(2)) }
                if Date() >= self.hideAt { self.dismissResult() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        hideTimer = timer
    }

    /// Hide a finished result now (time is up, or the user opened the edit panel).
    func dismissResult() {
        hideTimer?.invalidate()
        guard state.isFinished else { return }
        state = .idle
        stopWatchingIfUseless()
    }

    /// Work on the pasted text that is over at once: the HUD stays as it is. Returns the number of this piece of work.
    func beginQuiet() -> Int {
        session += 1
        hideTimer?.invalidate()
        (undo, isPasting) = (nil, true)
        return session
    }

    /// From a finished state to the small form, for another version of the text. Returns the number of this piece of work.
    func beginRedo(_ choice: RedoChoice, showsProgress: Bool) -> Int {
        session += 1
        hideTimer?.invalidate()
        (undo, heard, mode) = (nil, nil, .dictate)
        guard showsProgress else { return session }
        report = PasteReport()
        redoing = choice
        state = .polishing
        return session
    }

    /// Say how it went with a report.
    func show(_ report: PasteReport, of text: String) {
        (self.report, mode) = (report, .dictate)
        show(.pasted, of: text)
    }
}
