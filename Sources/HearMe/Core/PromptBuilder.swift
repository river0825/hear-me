import Foundation
import FoundationModels

/// Turns a dictated request into a prompt for a coding assistant, on this Mac.
///
/// The model never writes the prompt. It proposes sentence breaks and one label per sentence; the words are cut
/// from the transcript (`PromptText.split`). Asked to write the four sections itself, it added requirements nobody
/// said and dropped others (docs/evidence/Q1070/research.md).
enum PromptBuilder {
    @Generable struct Sentences {
        @Guide(description: "the text split into sentences, words unchanged, in order") var sentences: [String]
    }
    @Generable enum Kind: String { case goal, context, constraint, verify }
    @Generable struct Labels {
        @Guide(description: "one label per numbered line, in order") var labels: [Kind]
    }
    @Generable struct Fixed {
        @Guide(description: "the sentence after applying the speaker's correction") var sentence: String
    }
    @Generable struct English { var english: String }

    private static let greedy = GenerationOptions(sampling: .greedy)

    private static let splitZh = """
    你替語音逐字稿加標點、分句。只能加標點和分行，一個字都不能改、不能刪、不能加，也不能換順序。每個要求各自一句；補充原因留在同一句。
    例：
    逐字稿：登入頁按下去沒反應我想要先顯示載入中不要改 config.json 因為測試在用最後跑一下測試
    句子：["登入頁按下去沒反應。", "我想要先顯示載入中。", "不要改 config.json，因為測試在用。", "最後跑一下測試。"]
    """
    private static let splitEn = """
    You punctuate a speech transcript and split it into sentences. You may only add punctuation and breaks: never change, drop, add or reorder a word. Each request is its own sentence; a reason stays with what it explains.
    Example:
    Transcript: the login button does nothing I want a spinner first don't touch config.json because the tests use it then run the tests
    Sentences: ["The login button does nothing.", "I want a spinner first.", "Don't touch config.json because the tests use it.", "Then run the tests."]
    """
    private static let fix = """
    說話的人中途改口。只留最後的說法，把被改掉的說法和「不對」「改成」這類詞刪掉，其他字照抄。
    例：逾時設三秒不對改成五秒好了 → 逾時設五秒。
    例：先改首頁說錯了先改設定頁 → 先改設定頁。
    """
    private static let label = """
    You label the lines of a request spoken to a coding assistant. Give each line exactly one label.
    goal: something the speaker wants built, changed, fixed or answered.
    context: how things are now, what they are working on, a reason, a symptom.
    constraint: something that must not change or must not be done, or a limit to respect (不要…, 不能…, 只能…).
    verify: how to check the result: run tests, build, confirm that something still works (確認…, 跑測試).
    """
    /// The kind is part of the instructions: next to the line, it was copied into the translation.
    private static func translate(_ section: PromptSection?, _ line: String) -> String {
        let terms = PromptText.glossary.filter { line.contains($0.zh) }.map { "\($0.zh) = \($0.en)" }.joined(separator: "; ")
        let how: String
        switch section {
        case .context: how = "The line describes the current situation. Write it as a statement of fact, not as a request."
        case .constraint: how = "The line is a restriction. Write it as an instruction such as \"Do not …\"."
        case .verify: how = "The line says how to check the work. Write it as an instruction such as \"Run …\" or \"Confirm that …\"."
        case .goal, nil: how = "The line is a request or a question. Write a request as an instruction; keep a question a question."
        }
        return "Translate one line of a message to a coding assistant from Chinese into plain English. \(how) Copy file names, identifiers, commands and numbers exactly. Keep every action that is asked for.\(terms.isEmpty ? "" : " Use these meanings: \(terms).") Add nothing. Output only the translation."
    }

    /// `raw` has been through `TextRules.prepare`. Whatever is not ready at the deadline stays as it was said.
    /// `cleanup` is the ordinary polish, for a stretch the model could not cut into sentences.
    static func build(_ raw: String, english: Bool, seconds: Double? = nil, cleanup: ((String) async -> String?)? = nil) async -> PromptDraft {
        let text = PromptText.separateOpposites(PromptText.applyCorrections(PromptText.tidy(raw)))
        if PromptText.isShortCommand(text) {
            return PromptDraft(lines: text.isEmpty ? [] : [PromptLine(text: text)], usedModel: true, englishTitles: true)
        }
        let deadline = Date().addingTimeInterval(seconds ?? (english ? 15 : 10))
        let han = PromptText.hasHan(text)
        let translating = english && han
        var draft = PromptDraft(lines: [], english: translating, usedModel: false, englishTitles: english || !han)
        guard Polisher.isAvailable else {
            draft.lines = PromptText.sentencesByPunctuation(text).map { PromptLine(text: $0, untranslated: translating) }
            return draft
        }

        var sentences: [String] = []
        var asSaid = false, cleaned = false
        let chunks = PromptText.chunks(text)
        for chunk in chunks {
            let proposed: Sentences? = await ask(han ? splitZh : splitEn, (han ? "逐字稿：" : "Transcript: ") + chunk, until: deadline)
            if proposed != nil { draft.usedModel = true }
            // A step that failed leaves a guess; the ordinary cleanup is better than a guess.
            var failed = proposed == nil
            var cut = PromptText.split(chunk, proposed: proposed?.sentences ?? [])
            // Usually one stretch in the middle did not match; on its own the model manages it.
            if cut.count > 1 {
                var again: [String] = []
                for s in cut {
                    guard PromptText.isRunOn(s, limit: 24) else { again.append(s); continue }
                    guard let r: Sentences = await ask(han ? splitZh : splitEn, (han ? "逐字稿：" : "Transcript: ") + s, until: deadline) else { failed = true; again.append(s); continue }
                    again += PromptText.split(s, proposed: r.sentences)
                }
                cut = again
            }
            cut = PromptText.joinBareRestrictions(cut)
            if failed || !PromptText.isCutWell(cut) {
                // One doubtful cut is enough: no sections, and never a wall of characters under "已貼上".
                var plain: String?, paused: String?
                // It does not say the same thing every time, so a version that pauses too little gets a second try.
                for attempt in 0..<2 where cleanup != nil && plain == nil && (attempt == 0 || deadline.timeIntervalSinceNow > 2) {
                    let left = max(3, deadline.timeIntervalSinceNow)
                    if let p = await withTimeout(left, { await cleanup!(chunk) }) ?? nil, !p.isEmpty {
                        // Only where it paused. Its words are not used: it dropped "我說" from "我說可以你再動手".
                        let marked = PromptText.punctuation(of: p, on: chunk)
                        if PromptText.isRunOn(marked) { paused = marked } else { plain = marked }
                    }
                }
                if let plain {
                    cleaned = true
                    draft.usedModel = true
                    sentences += translating ? PromptText.sentencesByPunctuation(plain) : [plain]
                    continue
                }
                asSaid = true
                cut = PromptText.sentencesByPunctuation(paused ?? chunk)
            }
            for s in cut {
                // The model likes to break right before 不對; the correction needs what it corrects.
                if PromptText.startsWithCorrection(s), let last = sentences.popLast() {
                    sentences.append(last.trimmingCharacters(in: CharacterSet(charactersIn: "。，")) + "，" + s)
                } else { sentences.append(s) }
            }
        }
        for i in sentences.indices where PromptText.correction(in: sentences[i]) != nil {
            let r: Fixed? = await ask(fix, sentences[i], until: deadline)
            if let new = r.map({ PromptText.finish($0.sentence) }), PromptText.acceptsCorrection(sentences[i], new) { sentences[i] = new }
        }
        // "呃那個我在想啊" is a run-up, not a sentence.
        if sentences.count > 1 { sentences.removeAll { $0.range(of: "^(?:我)?(?:在想|想一下|想想)[啊喔哦呃，,。]*$", options: .regularExpression) != nil } }
        sentences = PromptText.joinBareRestrictions(sentences)
        draft.lines = sentences.map { PromptLine(text: $0) }
        if asSaid { draft.usedModel = false }

        if sentences.count >= 2, !asSaid, !cleaned {
            let numbered = sentences.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
            var guessed: [PromptSection]?
            if PromptText.sections(of: sentences, guessed: nil).contains(nil) {
                let r: Labels? = await ask(label, numbered, until: deadline)
                if let labels = r?.labels, labels.count == sentences.count { guessed = labels.compactMap { PromptSection(rawValue: $0.rawValue) } }
            }
            for (i, section) in PromptText.sections(of: sentences, guessed: guessed).enumerated() { draft.lines[i].section = section }
        }
        if translating {
            for i in draft.lines.indices {
                let line = draft.lines[i]
                if let t = await translated(line, until: deadline) { draft.lines[i].text = t; continue }
                // The step above can be refused for an ordinary sentence; the plain translator is not.
                let left = deadline.timeIntervalSinceNow
                let plain = left > 0.2 ? await withTimeout(left) { await Translator.translate(line.text, to: .english) } : nil
                if let plain, !plain.failed, PromptText.acceptsTranslation(plain.text, of: line.text) { draft.lines[i].text = PromptText.finish(plain.text) }
                else { draft.lines[i].untranslated = true }
            }
            if draft.lines.allSatisfy(\.untranslated) { draft.englishTitles = false }
        }
        return draft
    }

    private static func translated(_ line: PromptLine, until deadline: Date) async -> String? {
        guard PromptText.hasHan(line.text) else { return line.text }
        var prompt = line.text
        for _ in 0..<2 {
            guard let r: English = await ask(translate(line.section, line.text), prompt, until: deadline) else { return nil }
            var t = r.english.trimmingCharacters(in: .whitespacesAndNewlines)
            t = t.replacingOccurrences(of: "^(?:Translation|Line|Request|Instruction|Restriction|Question):\\s*", with: "", options: .regularExpression)
            if PromptText.acceptsTranslation(t, of: line.text) { return PromptText.finish(t) }
            let lost = PromptText.missing(in: t, from: line.text)
            guard !lost.isEmpty else { return nil }
            prompt = "\(line.text)\n(Keep exactly: \(lost.joined(separator: ", ")))"
        }
        return nil
    }

    private static func ask<T: Generable & Sendable>(_ instructions: String, _ prompt: String, until deadline: Date) async -> T? {
        let left = deadline.timeIntervalSinceNow
        guard left > 0.2 else { return nil }
        let answer = await withTimeout(left) { () -> T? in
            do {
                return try await LanguageModelSession(instructions: instructions).respond(to: prompt, generating: T.self, options: greedy).content
            } catch {
                Log.warn("prompt step failed: \((error as NSError).domain)#\((error as NSError).code)")
                return nil
            }
        }
        return answer ?? nil
    }
}
