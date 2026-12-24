import AVFoundation
import HearMeObjC

enum CaptureError: LocalizedError {
    case noInputDevice
    case microphoneDenied
    case engine(String)
    var errorDescription: String? {
        switch self {
        case .noInputDevice: return "這台電腦沒有麥克風輸入裝置"
        case .microphoneDenied: return "沒有麥克風權限（系統設定 → 隱私權與安全性 → 麥克風）"
        case .engine: return "麥克風啟動失敗，可能剛切換了音訊裝置。再按一次試試。"
        }
    }
}

/// Microphone capture via AVAudioEngine; hands raw buffers to the caller.
/// Every engine call goes through `queue`: start (async), stop (main thread) and device changes
/// (notification thread) used to race on `engine`.
final class AudioCapture {
    private let queue = DispatchQueue(label: "hearme.capture")
    private var engine: AVAudioEngine?
    private var observer: NSObjectProtocol?
    private var onBuffer: ((AVAudioPCMBuffer, AVAudioTime) -> Void)?
    private var generation = 0
    /// The input device changed mid-recording and could not be restarted. Called on the main queue.
    var onInterrupted: ((String) -> Void)?

    static func hasInputDevice() -> Bool {
        AVCaptureDevice.default(for: .audio) != nil
    }

    /// Loudness of a buffer, 0–1: −50 dB (a quiet room) to −10 dB (speaking close by).
    static func level(of buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        let n = Int(buffer.frameLength), step = max(1, buffer.stride)
        for i in 0..<n { let v = samples[i * step]; sum += v * v }
        let rms = (sum / Float(n)).squareRoot()
        return rms > 0 ? min(1, max(0, (20 * log10(rms) + 50) / 40)) : 0
    }

    static func requestPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }

    func start(onBuffer: @escaping (AVAudioPCMBuffer, AVAudioTime) -> Void) async throws -> AVAudioFormat {
        let mine: Int = queue.sync { generation += 1; return generation }
        guard Self.hasInputDevice() else { throw CaptureError.noInputDevice }
        guard await Self.requestPermission() else { throw CaptureError.microphoneDenied }
        return try await withCheckedThrowingContinuation { cont in
            queue.async { [self] in
                // stop() ran while we were waiting for the permission prompt: do not open the microphone.
                guard generation == mine else { cont.resume(throwing: CancellationError()); return }
                do {
                    self.onBuffer = onBuffer
                    cont.resume(returning: try startEngine())
                } catch {
                    teardown()
                    cont.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        queue.sync { generation += 1; teardown() }
    }

    // MARK: on `queue`

    private func startEngine() throws -> AVAudioFormat {
        let engine = AVAudioEngine()
        var format: AVAudioFormat?
        var startError: Error?
        let raised = HMCatchException {
            let input = engine.inputNode
            let f = input.outputFormat(forBus: 0)
            guard f.sampleRate > 0, f.channelCount > 0 else { return }
            let deliver = self.onBuffer
            input.installTap(onBus: 0, bufferSize: 4096, format: f) { buffer, time in deliver?(buffer, time) }
            engine.prepare()
            do { try engine.start(); format = f } catch { startError = error }
        }
        if let raised {
            Log.warn("audio engine raised: \(raised.localizedDescription)")
            throw CaptureError.engine(raised.localizedDescription)
        }
        if let startError {
            Log.warn("audio engine start failed: \(startError)")
            throw CaptureError.engine(startError.localizedDescription)
        }
        guard let format else { throw CaptureError.noInputDevice }
        self.engine = engine
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self, weak engine] _ in
            self?.queue.async { if let self, let engine, self.engine === engine { self.restartAfterDeviceChange() } }
        }
        return format
    }

    /// Plugging in headphones or switching the input stops the engine; carry on with the new device.
    private func restartAfterDeviceChange() {
        Log.info("input device changed while recording; restarting capture")
        stopEngine()
        do {
            let f = try startEngine()
            Log.info("capture restarted: \(f.sampleRate) Hz ch=\(f.channelCount)")
        } catch {
            teardown()
            let message = error.localizedDescription
            DispatchQueue.main.async { [weak self] in self?.onInterrupted?(message) }
        }
    }

    private func stopEngine() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        guard let engine else { return }
        self.engine = nil
        if let raised = HMCatchException({ engine.inputNode.removeTap(onBus: 0); engine.stop() }) {
            Log.warn("audio engine stop raised: \(raised.localizedDescription)")
        }
    }

    private func teardown() { stopEngine(); onBuffer = nil }
}
