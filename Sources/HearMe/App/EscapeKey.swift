import AppKit

/// Which Esc presses belong to Hear Me. Everything else goes on to the app in front.
struct EscapeFilter: Equatable {
    static let esc: Int64 = 53
    /// A dictation is running, so Esc cancels it.
    var active = false
    /// The Esc that cancelled is still down: its repeats must not reach the app either.
    private(set) var held = false
    var isDone: Bool { !active && !held }

    /// `forceQuit`: ⌘ and ⌥ are down. One of them alone may be the dictation key.
    mutating func handle(down: Bool, keyCode: Int64, isRepeat: Bool, forceQuit: Bool = false) -> (swallow: Bool, cancel: Bool) {
        guard keyCode == Self.esc, !(down && forceQuit && !held) else { return (false, false) }
        guard down else { defer { held = false }; return (held, false) }
        if held { return (true, false) }
        guard active, !isRepeat else { return (false, false) }
        held = true
        return (true, true)
    }
    mutating func letGo() { held = false }
}

/// Esc for the HUD. While dictating it is ours: an event tap that exists only then and passes every other key on
/// (a Carbon hot key would need one registration per modifier, and the dictation key is being held down).
/// Over a result the user may be busy elsewhere, so Esc is only watched: it closes the HUD and still reaches the app.
@MainActor
final class EscapeKey {
    enum Use { case none, cancel, dismiss }
    var onCancel: (() -> Void)?
    var onDismiss: (() -> Void)?
    private(set) var filter = EscapeFilter()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var watcher: Any?

    /// False when Esc cannot be had; the HUD then does not promise it.
    var canCancel: Bool { tap != nil && filter.active }
    var isInstalled: Bool { tap != nil }
    var isWatching: Bool { watcher != nil }

    func use(_ use: Use) {
        filter.active = use == .cancel
        if use == .cancel { install() } else { settle() }
        if use == .dismiss {
            if watcher == nil {
                watcher = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
                    guard Int64(e.keyCode) == EscapeFilter.esc, !e.isARepeat else { return }
                    MainActor.assumeIsolated { self?.onDismiss?() }
                }
            }
        } else if let watcher {
            NSEvent.removeMonitor(watcher)
            self.watcher = nil
        }
    }

    private func install() {
        guard tap == nil else { return }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue | 1 << CGEventType.keyUp.rawValue)
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, info in
            guard let info else { return Unmanaged.passUnretained(event) }
            // The tap's source is on the main run loop.
            let swallow = MainActor.assumeIsolated { Unmanaged<EscapeKey>.fromOpaque(info).takeUnretainedValue().handle(type, event) }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { return Log.warn("no event tap for Esc") }
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        let r = filter.handle(down: type == .keyDown, keyCode: event.getIntegerValueField(.keyboardEventKeycode),
                              isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                              forceQuit: event.flags.isSuperset(of: [.maskCommand, .maskAlternate]))
        if r.cancel { DispatchQueue.main.async { [weak self] in self?.onCancel?() } }
        if filter.isDone { DispatchQueue.main.async { [weak self] in self?.settle() } }
        return r.swallow
    }

    /// Take the tap away as soon as the cancelling Esc is up; never leave it behind, whatever happens to the key-up.
    private func settle() {
        guard tap != nil, !filter.active else { return }
        if filter.held {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self, !self.filter.active else { return }
                self.filter.letGo()
                self.settle()
            }
            return
        }
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        (tap, source) = (nil, nil)
    }
}
