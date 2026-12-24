import CoreGraphics
import Foundation

/// After the user was told that Apple Intelligence is still being prepared: remember it, and say once when it is ready.
@MainActor
final class ModelWatch {
    enum Status { case ready, preparing, unavailable }
    private static let key = "waitingForModel"
    private let defaults: UserDefaults
    private let status: () -> Status
    /// Hear Me is idle and somebody is at the Mac; otherwise the message would be missed.
    private let canTell: () -> Bool
    private let tell: () -> Void
    private var timer: Timer?
    var onChange: (() -> Void)?

    init(defaults: UserDefaults = .standard, status: @escaping () -> Status, canTell: @escaping () -> Bool, tell: @escaping () -> Void) {
        (self.defaults, self.status, self.canTell, self.tell) = (defaults, status, canTell, tell)
    }

    private(set) var isWaiting: Bool {
        get { defaults.bool(forKey: Self.key) }
        set {
            guard newValue != isWaiting else { return }
            defaults.set(newValue, forKey: Self.key)
            onChange?()
        }
    }

    func wait() { isWaiting = true; schedule(60) }
    /// Also after a restart of the app.
    func resume() { if isWaiting { check() } }

    func check() {
        guard isWaiting else { return }
        switch status() {
        case .preparing: schedule(60)
        case .unavailable: isWaiting = false     // switched off meanwhile: there is nothing to wait for
        case .ready:
            guard canTell() else { return schedule(5) }
            isWaiting = false
            tell()
        }
    }

    private func schedule(_ seconds: TimeInterval) {
        timer?.invalidate()
        let t = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    static func someoneIsHere() -> Bool {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) < 5
    }
}
