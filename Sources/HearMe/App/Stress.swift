import AppKit
import AVFoundation

/// Headless stress runs for the crash hunt (Q1068): no microphone, no dictated content printed.
enum Stress {
    /// Feed audio from a background thread the way the audio tap does, and finish / cancel / read the live
    /// text from other threads while it is still feeding.
    static func live(_ url: URL, rounds: Int, locale: String, secondary: String?) async throws {
        let file = try AVAudioFile(forReading: url)
        var chunks: [AVAudioPCMBuffer] = []
        while file.framePosition < file.length {
            guard let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024) else { break }
            try file.read(into: buf, frameCount: 1024)
            if buf.frameLength == 0 { break }
            chunks.append(buf)
        }
        for round in 1...rounds {
            let t = Transcriber()
            t.onUpdate = { _, _ in }
            try await t.start(localeId: locale, secondaryLocaleId: secondary, contextualStrings: [])
            let feeder = Thread { for c in chunks { t.feed(c, at: nil); usleep(300) } }
            feeder.start()
            for _ in 0..<20 { _ = t.currentText.count; try? await Task.sleep(nanoseconds: 1_000_000) }
            if round % 2 == 0 { await t.cancel() } else { _ = await t.finish() }
            print("round \(round) ok")
        }
    }

    /// Drive the HUD through many state changes and text sizes.
    @MainActor
    static func hud(rounds: Int) async {
        let pipeline = Pipeline(settings: Settings.shared)
        let hud = HUDPanel(pipeline: pipeline, settings: .shared)
        for i in 1...rounds {
            pipeline.debugSet(state: .listening(mode: .dictate), finalText: String(repeating: "測試文字", count: i % 40), volatileText: "")
            hud.show(); hud.relayout()
            if i % 5 == 0 { pipeline.debugSet(state: .done(String(repeating: "字", count: i % 130 + 1)), finalText: "", volatileText: ""); hud.relayout(); hud.show() }
            if i % 7 == 0 { hud.hide() }
            await Task.yield()
            if i % 10 == 0 { try? await Task.sleep(nanoseconds: 5_000_000) }
        }
        hud.hide()
        print("hud rounds \(rounds) ok")
    }
}
