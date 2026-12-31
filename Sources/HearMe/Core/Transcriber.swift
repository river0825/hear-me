import AVFoundation
import Speech

enum TranscribeError: LocalizedError {
    case localeUnsupported(String)
    case noAudioFormat
    case modelMissing(String)
    var errorDescription: String? {
        switch self {
        case .localeUnsupported(let l): return "語音辨識不支援 \(l)"
        case .noAudioFormat: return "找不到語音辨識可用的音訊格式"
        case .modelMissing(let l): return "\(l) 的語音模型還沒下載好"
        }
    }
}

/// On-device speech-to-text built on macOS 26's SpeechAnalyzer / SpeechTranscriber.
/// Nothing leaves the machine. Optionally runs a second language model on the same audio and
/// picks the transcript with the higher confidence ("auto-detect" between two languages).
final class Transcriber {
    /// One language module and what it has produced so far.
    final class Track {
        let localeId: String
        let module: SpeechTranscriber
        var task: Task<Void, Never>?
        // Written by the results task, read from the main thread and finish(): always under `lock`.
        private let lock = NSLock()
        private var _final = ""
        private var _volatile = ""
        private var confidenceSum = 0.0
        private var confidenceWeight = 0.0
        init(localeId: String, module: SpeechTranscriber) { self.localeId = localeId; self.module = module }
        var finalText: String { lock.withLock { _final } }
        var volatileText: String { lock.withLock { _volatile } }
        var text: String { lock.withLock { _final + _volatile }.trimmingCharacters(in: .whitespacesAndNewlines) }
        var meanConfidence: Double { lock.withLock { confidenceWeight > 0 ? confidenceSum / confidenceWeight : 0 } }

        /// Record one recognizer result; returns the (final, volatile) pair for the HUD.
        func accept(_ text: String, isFinal: Bool, confidence: (sum: Double, weight: Double)) -> (String, String) {
            lock.withLock {
                if isFinal {
                    _final += text; _volatile = ""
                    confidenceSum += confidence.sum; confidenceWeight += confidence.weight
                } else {
                    _volatile = text
                }
                return (_final, _volatile)
            }
        }
    }

    struct Outcome { let text: String; let localeId: String; let alternatives: [(localeId: String, text: String, confidence: Double)] }

    // start() runs on a background executor, feed() on the audio thread, finish()/cancel() elsewhere.
    // `lock` guards everything below; `feedLock` makes sure no buffer is being converted during teardown.
    private let lock = NSLock()
    private let feedLock = NSLock()
    private var _analyzer: SpeechAnalyzer?
    private var _tracks: [Track] = []
    private var closed = false
    private var converter: BufferConverter?                                 // feedLock
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?      // feedLock
    private var fedBuffers = 0                                              // feedLock
    private var tracks: [Track] { lock.withLock { _tracks } }
    /// (finalized so far, current volatile tail) of the primary language, for the live HUD.
    var onUpdate: ((String, String) -> Void)?

    var finalText: String { tracks.first?.finalText ?? "" }
    var volatileText: String { tracks.first?.volatileText ?? "" }
    var currentText: String { tracks.first?.text ?? "" }

    static func makeModule(localeId: String, progressive: Bool) async throws -> SpeechTranscriber {
        let wanted = Locale(identifier: localeId)
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: wanted) else {
            throw TranscribeError.localeUnsupported(localeId)
        }
        let module = SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: progressive ? [.volatileResults, .fastResults] : [],
            attributeOptions: [.transcriptionConfidence]
        )
        try await ensureAssets(for: module, localeId: localeId)
        return module
    }

    static func ensureAssets(for module: SpeechTranscriber, localeId: String) async throws {
        let status = await AssetInventory.status(forModules: [module])
        if status == .installed { return }
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await request.downloadAndInstall()
        }
        if await AssetInventory.status(forModules: [module]) != .installed {
            throw TranscribeError.modelMissing(localeId)
        }
    }

    static func makeContext(contextualStrings: [String]) -> AnalysisContext {
        let ctx = AnalysisContext()
        let terms = contextualStrings.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if !terms.isEmpty { ctx.contextualStrings[.general] = terms }
        return ctx
    }

    static func confidence(of text: AttributedString) -> (sum: Double, weight: Double) {
        var sum = 0.0, weight = 0.0
        for run in text.runs {
            let n = Double(text[run.range].characters.count)
            if let c = run.transcriptionConfidence { sum += c * n; weight += n }
        }
        return (sum, weight)
    }

    // MARK: live

    func start(localeId: String, secondaryLocaleId: String? = nil, contextualStrings: [String], progressive: Bool = true) async throws {
        var modules: [Track] = [Track(localeId: localeId, module: try await Self.makeModule(localeId: localeId, progressive: progressive))]
        if let second = secondaryLocaleId, !second.isEmpty, second != localeId {
            do {
                modules.append(Track(localeId: second, module: try await Self.makeModule(localeId: second, progressive: progressive)))
            } catch {
                Log.warn("secondary language \(second) unavailable: \(error)")
            }
        }
        let analyzer = SpeechAnalyzer(
            modules: modules.map(\.module),
            options: SpeechAnalyzer.Options(priority: .userInitiated, modelRetention: .processLifetime)
        )
        try await analyzer.setContext(Self.makeContext(contextualStrings: contextualStrings))
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules.map(\.module)) else {
            throw TranscribeError.noAudioFormat
        }
        let (stream, cont) = AsyncStream<AnalyzerInput>.makeStream()
        feedLock.withLock { converter = BufferConverter(targetFormat: format); continuation = cont; fedBuffers = 0 }
        for (index, track) in modules.enumerated() {
            track.task = Task { [weak self] in
                do {
                    for try await result in track.module.results {
                        let text = String(result.text.characters)
                        let (f, v) = track.accept(text, isFinal: result.isFinal, confidence: result.isFinal ? Self.confidence(of: result.text) : (0, 0))
                        if result.isFinal { Log.info("[\(track.localeId)] final range=\(result.range.start.seconds)-\(result.range.end.seconds) text=\(Log.redact(text))") }
                        if index == 0, let self {
                            DispatchQueue.main.async { self.onUpdate?(f, v) }
                        }
                    }
                    Log.info("[\(track.localeId)] results stream ended normally")
                } catch {
                    Log.warn("[\(track.localeId)] results stream ended: \(error)")
                }
            }
        }
        try await analyzer.start(inputSequence: stream)
        let abandoned = lock.withLock { () -> Bool in
            if closed { return true }
            _analyzer = analyzer; _tracks = modules
            return false
        }
        if abandoned {
            // cancel() ran while the model was still loading (20 s timeout, or the user let go early).
            closeInput()
            await analyzer.cancelAndFinishNow()
            modules.forEach { $0.task?.cancel() }
            throw CancellationError()
        }
        Log.info("transcriber started (\(modules.map(\.localeId).joined(separator: "+")), analyzer format \(format.sampleRate) Hz)")
    }

    /// Stop accepting audio. Waits for a buffer that is being converted right now.
    private func closeInput() {
        feedLock.withLock { continuation?.finish(); continuation = nil; converter = nil }
    }

    /// Take the analyzer and tracks away from everyone else; the second caller gets nothing.
    private func detach() -> (SpeechAnalyzer?, [Track]) {
        lock.withLock { closed = true; let r = (_analyzer, _tracks); _analyzer = nil; _tracks = []; return r }
    }

    func feed(_ buffer: AVAudioPCMBuffer, at time: AVAudioTime?) {
        feedLock.lock(); defer { feedLock.unlock() }
        guard let converter, let continuation else { return }
        do {
            if let converted = try converter.convert(buffer) {
                fedBuffers += 1
                if fedBuffers == 1 { Log.info("first audio buffer: \(buffer.format.sampleRate) Hz ch=\(buffer.format.channelCount) → \(converted.format.sampleRate) Hz") }
                continuation.yield(AnalyzerInput(buffer: converted))
            }
        } catch {
            Log.warn("convert failed: \(error)")
        }
    }

    /// Flush, wait briefly for the last results, pick the best language and return everything.
    func finish() async -> Outcome {
        Log.info("transcriber finish: fed \(feedLock.withLock { fedBuffers }) buffers, text so far \(currentText.count) chars")
        closeInput()
        // Keep `tracks` readable while we wait: if this takes too long the pipeline falls back to currentText.
        let (analyzer, tracks) = lock.withLock { closed = true; return (_analyzer, _tracks) }
        do {
            try await analyzer?.finalizeAndFinishThroughEndOfInput()
            Log.info("analyzer finished")
        } catch {
            Log.warn("finalize failed: \(error)")
            await analyzer?.cancelAndFinishNow()
        }
        // The results streams do not reliably end after the analyzer finishes (observed on macOS 27),
        // so give them a short grace period for the last final result, then move on with what we have.
        let tasks = tracks.map(\.task)
        let ended = await withTimeout(1.5) { for t in tasks { await t?.value } }
        if ended == nil {
            Log.info("results stream still open after finish; using accumulated text")
            tasks.forEach { $0?.cancel() }
        }
        let outcome = Self.choose(tracks)
        _ = detach()
        return outcome
    }

    /// Fraction of letters in `text` that belong to the script this locale is expected to produce.
    /// A zh model transcribing English speech outputs Latin letters with high confidence, so confidence
    /// alone cannot tell the languages apart; the script can.
    static func scriptMatch(_ text: String, localeId: String) -> Double {
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard !letters.isEmpty else { return 0 }
        let cjk = localeId.hasPrefix("zh") || localeId.hasPrefix("ja") || localeId.hasPrefix("ko")
        let matching = letters.filter { u in
            let v = u.value
            let isHan = (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) || (0x3040...0x30FF).contains(v) || (0xAC00...0xD7AF).contains(v)
            return cjk ? isHan : !isHan
        }
        return Double(matching.count) / Double(letters.count)
    }

    static func score(text: String, localeId: String, confidence: Double) -> Double {
        confidence * scriptMatch(text, localeId: localeId)
    }

    /// Decide between the primary language and the secondary one.
    /// The secondary model's output is, by construction, always in its own script and it is confident
    /// even on speech it cannot understand (English-looking nonsense for a Mandarin sentence), so it is only
    /// considered when the primary model itself produced mostly foreign-script text — which is what the
    /// zh model does when it hears English ("Pre pair a short some marry").
    static func choose(_ tracks: [Track]) -> Outcome {
        let alts = tracks.map { (localeId: $0.localeId, text: $0.text, confidence: $0.meanConfidence) }
        guard let primary = tracks.first else { return Outcome(text: "", localeId: "", alternatives: []) }
        var best = primary
        let primaryScript = scriptMatch(primary.text, localeId: primary.localeId)
        let primaryWeak = primary.text.isEmpty || primaryScript < 0.5
        if primaryWeak {
            for t in tracks.dropFirst() where !t.text.isEmpty && t.meanConfidence >= 0.5 {
                if scriptMatch(t.text, localeId: t.localeId) >= 0.5 && (best === primary || t.meanConfidence > best.meanConfidence) { best = t }
            }
        }
        if tracks.count > 1 {
            Log.info("language pick: " + tracks.map { "\($0.localeId) conf=\(String(format: "%.2f", $0.meanConfidence)) script=\(String(format: "%.2f", scriptMatch($0.text, localeId: $0.localeId))) \(Log.redact($0.text))" }.joined(separator: " | ") + " → \(best.localeId)")
        }
        return Outcome(text: best.text, localeId: best.localeId, alternatives: alts)
    }

    /// Pure version of the decision for tests: returns the index of the chosen candidate.
    static func chooseIndex(_ candidates: [(localeId: String, text: String, confidence: Double)]) -> Int {
        guard let primary = candidates.first else { return 0 }
        let primaryWeak = primary.text.isEmpty || scriptMatch(primary.text, localeId: primary.localeId) < 0.5
        guard primaryWeak else { return 0 }
        var bestIndex = 0
        var bestConf = -1.0
        for (i, c) in candidates.enumerated().dropFirst() where !c.text.isEmpty && c.confidence >= 0.5 && scriptMatch(c.text, localeId: c.localeId) >= 0.5 {
            if c.confidence > bestConf { bestIndex = i; bestConf = c.confidence }
        }
        return bestIndex
    }

    func cancel() async {
        closeInput()
        let (analyzer, tracks) = detach()
        await analyzer?.cancelAndFinishNow()
        tracks.forEach { $0.task?.cancel() }
    }

    // MARK: file (CLI test mode): same code path as the microphone, fed from a file.

    static func transcribeFile(_ url: URL, localeId: String, secondaryLocaleId: String? = nil, contextualStrings: [String]) async throws -> Outcome {
        let file = try AVAudioFile(forReading: url)
        let t = Transcriber()
        try await t.start(localeId: localeId, secondaryLocaleId: secondaryLocaleId, contextualStrings: contextualStrings, progressive: false)
        let chunk: AVAudioFrameCount = 4096
        while file.framePosition < file.length {
            guard let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk) else { break }
            try file.read(into: buf, frameCount: chunk)
            if buf.frameLength == 0 { break }
            t.feed(buf, at: nil)
        }
        return await t.finish()
    }
}

enum Log {
    static var verbose = false
    static let fileURL: URL = {
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("HearMe.log")
    }()
    fileprivate static let queue = DispatchQueue(label: "hearme.log")
    private static let stamp: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"; return f
    }()

    /// The log is what people send in when something breaks, so what they said must not be in it.
    /// (history.jsonl on the same Mac keeps the text.) `--verbose` command-line runs print it in full.
    static func redact(_ s: String) -> String { verbose ? "\"\(s)\"" : "(\(s.count) chars)" }

    static func info(_ s: String) { write(s, stderr: verbose) }
    static func warn(_ s: String) { write(s, stderr: true) }

    private static func write(_ s: String, stderr: Bool) {
        let line = "\(stamp.string(from: Date())) \(s)\n"
        if stderr { FileHandle.standardError.write(Data(("[hearme] " + s + "\n").utf8)) }
        queue.async {
            rotateIfNeeded()
            if let h = try? FileHandle(forWritingTo: fileURL) {
                defer { try? h.close() }
                _ = try? h.seekToEnd()
                try? h.write(contentsOf: Data(line.utf8))
            } else {
                try? Data(line.utf8).write(to: fileURL)
            }
        }
    }
}

extension Log {
    /// Logs up to v0.2.0 contain dictated text. Move such a file aside once so it is never exported.
    static let redactedHeader = "# Hear Me log (no dictated text)\n"
    static func retireUnredactedLog() {
        queue.sync {
            guard let h = try? FileHandle(forReadingFrom: fileURL) else { try? Data(redactedHeader.utf8).write(to: fileURL); return }
            let head = (try? h.read(upToCount: redactedHeader.utf8.count)) ?? Data()
            try? h.close()
            guard head != Data(redactedHeader.utf8) else { return }
            let old = fileURL.deletingLastPathComponent().appendingPathComponent("HearMe-before-0.3.log")
            try? FileManager.default.moveItem(at: fileURL, to: old)
            if !FileManager.default.fileExists(atPath: fileURL.path) { try? Data(redactedHeader.utf8).write(to: fileURL) }
        }
    }

    /// Keep the log below ~2 MB; the previous one stays as HearMe.1.log.
    fileprivate static func rotateIfNeeded() {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: fileURL.path))?[.size] as? Int, size > 2_000_000 else { return }
        let old = fileURL.deletingLastPathComponent().appendingPathComponent("HearMe.1.log")
        try? FileManager.default.removeItem(at: old)
        try? FileManager.default.moveItem(at: fileURL, to: old)
        try? Data(redactedHeader.utf8).write(to: fileURL)
    }
}

/// Run `op`, giving up after `seconds`. Returns nil on timeout; `op` keeps running in the background
/// (a task group would wait for it, which is exactly the hang we are guarding against).
final class TimeoutOnce<T>: @unchecked Sendable {
    private var cont: CheckedContinuation<T?, Never>?
    private let lock = NSLock()
    init(_ c: CheckedContinuation<T?, Never>) { cont = c }
    func resume(_ v: T?) {
        lock.lock(); let c = cont; cont = nil; lock.unlock()
        c?.resume(returning: v)
    }
}

func withTimeout<T: Sendable>(_ seconds: Double, _ op: @escaping @Sendable () async -> T) async -> T? {
    return await withCheckedContinuation { (c: CheckedContinuation<T?, Never>) in
        let once = TimeoutOnce<T>(c)
        Task.detached { once.resume(await op()) }
        Task.detached {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            once.resume(nil)
        }
    }
}

/// Converts microphone buffers to the analyzer's preferred format (sample rate / channel count).
final class BufferConverter {
    let targetFormat: AVAudioFormat
    private var converter: AVAudioConverter?
    private var sourceFormat: AVAudioFormat?

    init(targetFormat: AVAudioFormat) { self.targetFormat = targetFormat }

    func convert(_ buffer: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer? {
        if buffer.format == targetFormat { return buffer }
        if converter == nil || sourceFormat != buffer.format {
            guard let c = AVAudioConverter(from: buffer.format, to: targetFormat) else {
                throw TranscribeError.noAudioFormat
            }
            converter = c
            sourceFormat = buffer.format
        }
        guard let converter else { return nil }
        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return nil }
        var consumed = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, outStatus in
            if consumed { outStatus.pointee = .noDataNow; return nil }
            consumed = true
            outStatus.pointee = .haveData
            return buffer
        }
        if let error { throw error }
        if status == .error { throw TranscribeError.noAudioFormat }
        return out.frameLength > 0 ? out : nil
    }
}
