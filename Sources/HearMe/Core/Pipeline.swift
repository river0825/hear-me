import AppKit
import Foundation

enum PipelineState: Equatable {
    case idle
    case listening(mode: DictationMode)
    case polishing
    case done(String)
    /// The text is ready and on the clipboard, but did not reach the app.
    case notPasted(String, noPermission: Bool)
    case error(String)
    /// A short message that is not about a dictation in progress, e.g. "記住了".
    case notice(HUDNotice)

    var isFinished: Bool {
        switch self {
        case .done, .notPasted, .error, .notice: return true
        default: return false
        }
    }
}

struct HUDNotice: Equatable {
    var ok = true
    var title: String
    var detail: String
    var seconds: TimeInterval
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
    /// Why the model did not run, when it is not there at all.
    var modelProblem: String?
    /// The note, when it has to say more than what went wrong: where to turn translation on.
    var hint: String?
    /// A switch in System Settings fixes it, so the button goes there.
    var opensSystemSettings = false
    /// Said once per reason; counted only when it was really shown.
    var onceKey: String?
    /// Under the text of a translation: the small model does get things wrong.
    var caution: String? { translated ? "翻譯可能有錯，送出前看一下。" : nil }

    var title: String {
        if replaced { return "已換掉選取的文字" }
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

    /// Why nothing could be translated.
    mutating func explain(_ why: (text: String, canOpenSettings: Bool)?) {
        modelProblem = why?.text
        guard let why, why.canOpenSettings else { return }
        opensSystemSettings = true
        hint = why.text.trimmingCharacters(in: ["。"]) + "，所以不能翻譯。貼的是原話。"
    }

    init() {}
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

    private let settings: Settings
    private let capture = AudioCapture()
    private var transcriber: Transcriber?
    private var startedAt: Date?
    private var targetApp: NSRunningApplication?
    private var selectedText: String?
    private(set) var mode: DictationMode = .dictate
    /// The last dictation, when it is still only on the clipboard.
    var unpastedText: String?
    /// The last dictation as the user fixed and copied it.
    var fixedCopy: String?
    /// True while the pointer rests on the HUD; a finished result then stays.
    var isHovered: () -> Bool = { false }
    private(set) var report = PasteReport()
    var onQuestion: ((Question) -> Void)?
    private var toldModelMissing = false
    private var told = Set<String>()
    private var hideAt = Date.distantPast
    private var shownAt = Date.distantPast
    private var hideTimer: Timer?
    private var startTask: Task<Void, Never>?
    private var startFinished = false
    /// Bumped by every start / cancel / failure. Work that wakes up from an await with an old number must
    /// not touch the state: a late task used to paste after 取消, or hide the window of the next dictation.
    private var session = 0
    private var activity: NSObjectProtocol?

    init(settings: Settings) {
        self.settings = settings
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

    /// Returns false when a dictation is still being worked on.
    @discardableResult
    func start(mode: DictationMode) -> Bool {
        guard state == .idle || state.isFinished else {
            Log.info("start ignored: \(stateName)")
            return false
        }
        session += 1
        let mine = session
        hideTimer?.invalidate()
        TextInjector.settle()
        unpastedText = nil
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
                        throw NSError(domain: "HearMe", code: 1, userInfo: [NSLocalizedDescriptionKey: "沒有選取文字。先選一段文字，再按住 ⇧ 加快捷鍵說指令。"])
                    }
                }
                let t = Transcriber()
                let locale = settings.speechLocale, second = settings.secondaryLocale
                t.onUpdate = { [weak self] f, v in
                    guard let self, self.session == mine else { return }
                    self.finalText = TaiwanText.repair(f, localeId: locale)
                    self.volatileText = TaiwanText.repair(v, localeId: locale)
                }
                let dict = settings.vocabularyTerms + CorrectionStore.shared.rightSides
                let started = await withTimeout(20) { () -> Error? in
                    do { try await t.start(localeId: locale, secondaryLocaleId: second, contextualStrings: dict); return nil } catch { return error }
                }
                guard let started else {
                    await t.cancel()
                    throw NSError(domain: "HearMe", code: 10, userInfo: [NSLocalizedDescriptionKey: "語音辨識啟動逾時（20 秒）。語言模型可能還在下載，稍後再試。"])
                }
                if let error = started { throw error }
                guard session == mine, isListening else {
                    // Stopped while we were starting up.
                    await t.cancel()
                    return
                }
                transcriber = t
                let format = try await capture.start { buffer, time in
                    t.feed(buffer, at: time)
                }
                guard session == mine else { return }
                Log.info("capture started: \(format.sampleRate) Hz ch=\(format.channelCount)")
                startedAt = Date()
            } catch {
                guard session == mine, isListening else { return }
                EventLog.record("start-failed", error: error)
                await fail(error.localizedDescription)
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
            let raw = TextRules.prepare(rawText, localeId: spokenLocale, store: .shared,
                                        terms: settings.devVocabulary ? settings.vocabularyTerms : nil)
            guard !raw.isEmpty else {
                finish(.error("沒聽到內容"), after: 1.5)
                return
            }
            if mode == .dictate, let front = Self.frontApp() { targetApp = front }
            let bundleId = targetApp?.bundleIdentifier
            let tone = settings.tone(forBundleId: bundleId)
            let t1 = Date()
            var output: String
            var prompt: PromptDraft?
            var translation: Translator.Result?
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
                    await fail(Polisher.editFailure(error), seconds: 8)
                    return
                }
            } else if settings.polishEnabled {
                let request = PolishRequest(
                    raw: raw, tone: tone, outputLanguage: settings.outputLanguage,
                    dictionary: settings.dictionary, appName: targetApp?.localizedName,
                    speechLocale: spokenLocale, corrections: CorrectionStore.shared.items
                )
                if tone == .aiPrompt {
                    prompt = await Polisher.prompt(request, english: settings.promptInEnglish)?.mapText { CorrectionStore.shared.apply($0).0 }
                }
                if let prompt {
                    output = prompt.text(oneLine: Settings.isTerminal(bundleId))
                } else {
                    let written = await Polisher.write(request)
                    (output, translation) = (written.text, written.translation)
                    if tone == .aiPrompt, Settings.isTerminal(bundleId) { output = output.replacingOccurrences(of: "\\s*\\n\\s*", with: " ", options: .regularExpression) }
                }
            } else {
                output = TextRules.basicCleanup(raw)
            }
            guard session == mine else { return }
            // Last word goes to what the user taught us: the model may have written the mistake itself.
            if prompt == nil { output = CorrectionStore.shared.apply(output).0 }
            let polishSeconds = Date().timeIntervalSince(t1)
            guard !output.isEmpty else {
                finish(.error("整理後是空的"), after: 1.5)
                return
            }
            // Dictation goes where the cursor is now.
            if let front = Self.frontApp() {
                targetApp = front
            } else if let app = targetApp, NSWorkspace.shared.frontmostApplication != app {
                app.activate()
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard session == mine else { return }
            }
            RunMarker.stage("pasting")
            let outcome = await deliver(output)
            EventLog.record("paste", seconds: polishSeconds, chars: output.count, app: targetApp?.bundleIdentifier, detail: outcome.eventName)
            Log.info("output (\(String(format: "%.2f", polishSeconds))s, tone \(tone.rawValue)) app=\(targetApp?.bundleIdentifier ?? "-") paste=\(outcome.rawValue): \(Log.redact(output))")
            History.shared.append(HistoryEntry(
                date: Date(), app: targetApp?.bundleIdentifier, mode: mode.rawValue, tone: tone.rawValue,
                raw: raw, output: output, audioSeconds: audioSeconds,
                transcribeSeconds: transcribeSeconds, polishSeconds: polishSeconds,
                translated: prompt.map { $0.english && $0.untranslated.count < $0.lines.count } ?? (translation.map { !$0.failed } ?? false)
            ))
            guard session == mine else { return }
            if let prompt { report = makeReport(prompt) }
            else if let translation { report = makeReport(PasteReport(translation, to: settings.outputLanguage)) }
            else if mode == .dictate, tone == .verbatim || !settings.polishEnabled, let r = notTranslatedReport(output, bundleId: bundleId) { report = r }
            show(outcome, of: output)
        }
    }

    static let selectionChanged = HUDNotice(ok: false, title: "選取的文字變了，沒有換掉", detail: "改好的內容已複製。重新選取要換的那段，再按 ⌘V。", seconds: 8)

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

    /// Paste, and keep watching for the user's own ⌘V when nothing took the text. `pid`: tests only.
    func deliver(_ output: String, pid: pid_t? = nil) async -> TextInjector.PasteOutcome {
        let mine = session
        if mode == .dictate { fixedCopy = nil }
        let outcome = await TextInjector.paste(output, restoreClipboard: settings.restoreClipboard, pid: pid) { [weak self] in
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
            if toldModelMissing { r.fallback = .none }
            toldModelMissing = true
            r.modelProblem = Polisher.whyUnavailable?.text
        }
        // Said every time: the text that was pasted is in the wrong language.
        if r.fallback == .notTranslated { r.explain(Polisher.whyUnavailable) }
        // Said once, so it waits for a paste that shows what changed: "git status" or a failure does not.
        r.isNews = !settings.promptNews.isEmpty && r.note == nil && !r.rows.isEmpty
        return r
    }

    func show(_ outcome: TextInjector.PasteOutcome, of output: String) {
        switch outcome {
        // A long sentence takes longer to check for wrong characters.
        case .pasted:
            if let key = report.onceKey { told.insert(key) }
            let least: Double = report.isNews ? 20 : report.opensSystemSettings ? 15 : !report.untranslated.isEmpty || report.fallback == .notTranslated ? 8 : 0
            finish(.done(output), after: max(least, min(12, 6 + Double(output.count) / 10)))
        case .notRead: finish(.notPasted(output, noPermission: false), after: 12)
        case .noPermission: finish(.notPasted(output, noPermission: true), after: 15)
        }
    }

    /// The app was slow, or the user pressed ⌘V: say so instead of asking for a second paste.
    /// Also counts after the HUD is gone; the edit panel must not claim the sentence was never pasted.
    private func pastedLate(_ text: String) {
        guard unpastedText == text else { return }
        unpastedText = nil
        guard case .notPasted(text, _) = state else { return }
        EventLog.record("pasted-late")
        show(.pasted, of: text)     // only now can the user check the sentence, so 改這句 stays as long as usual
    }

    /// Show a short message unless a dictation is running.
    func notify(_ notice: HUDNotice) {
        guard state == .idle || state.isFinished else { return }
        finish(.notice(notice), after: notice.seconds)
    }

    /// The app the user is typing in; never Hear Me itself (its correction window may be open).
    private static func frontApp() -> NSRunningApplication? {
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
        self.state = state
    }

    /// Hard reset from any state; used by the menu's 取消 and as the escape hatch.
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

    private func fail(_ message: String, seconds: TimeInterval = 3) async {
        Log.warn("fail: \(message)")
        let mine = session
        capture.stop()
        let t = transcriber
        transcriber = nil
        await t?.cancel()
        guard session == mine else { return }
        finish(.error(message), after: seconds)
    }

    private func setIdle() {
        state = .idle
        endActivity()
        RunMarker.stage("idle")
    }

    private func endActivity() {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    private func finish(_ result: PipelineState, after seconds: TimeInterval) {
        state = result
        shownAt = Date()
        endActivity()
        RunMarker.stage("idle")
        hideAt = Date().addingTimeInterval(seconds)
        hideTimer?.invalidate()
        // Polling keeps this independent of mouse-entered events, which a background app does not always get.
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, self.state.isFinished else { t.invalidate(); return }
                if case .done = self.state, self.report.isNews, Date().timeIntervalSince(self.shownAt) >= 5 { self.settings.promptNewsSeen() }
                if self.isHovered() { self.hideAt = max(self.hideAt, Date().addingTimeInterval(2)) }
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
    }
}
