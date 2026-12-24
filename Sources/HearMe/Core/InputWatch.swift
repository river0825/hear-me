import AppKit
import Carbon.HIToolbox

/// Whether the user typed or clicked in another app since the paste. Only that it happened: never which key, and nothing is kept.
@MainActor
final class InputWatch {
    /// With the time of the event.
    var onInput: ((TimeInterval) -> Void)?
    /// A click on our own icon in the menu bar, which macOS may draw in another process.
    var isOurs: (NSPoint) -> Bool = { _ in false }
    private var monitor: Any?
    private var activation: NSObjectProtocol?

    /// `appChanged`: another app came to the front.
    func start(appChanged: @escaping (pid_t) -> Void) {
        guard monitor == nil else { return }
        // Global: events for our own windows and menus are not among them.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] e in
            guard Self.counts(e) else { return }
            MainActor.assumeIsolated {
                guard let self, e.type == .keyDown || !self.isOurs(NSEvent.mouseLocation) else { return }
                self.onInput?(e.timestamp)
            }
        }
        activation = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, app.processIdentifier != getpid() else { return }
            MainActor.assumeIsolated { appChanged(app.processIdentifier) }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        (monitor, activation) = (nil, nil)
    }

    nonisolated static func counts(_ e: NSEvent) -> Bool {
        if e.cgEvent?.getIntegerValueField(.eventSourceUserData) == TextInjector.ownKeys { return false }
        // Our own shortcuts.
        guard e.type == .keyDown else { return true }
        return !(e.modifierFlags.isSuperset(of: [.control, .command]) && [kVK_ANSI_E, kVK_ANSI_R].contains(Int(e.keyCode)))
    }
}

/// Keeps the user's keys and clicks back for the moment in which the old text is selected: one key would replace it all.
/// Whatever was kept goes on to the app afterwards, in the same order.
@MainActor
final class KeyHold {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var held: [CGEvent] = []
    var isInterrupted: Bool { !held.isEmpty }

    /// False when macOS does not allow it.
    func begin() -> Bool {
        let types: [CGEventType] = [.keyDown, .keyUp, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, info in
            guard let info else { return Unmanaged.passUnretained(event) }
            let keep = MainActor.assumeIsolated { Unmanaged<KeyHold>.fromOpaque(info).takeUnretainedValue().keep(type, event) }
            return keep ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { return false }
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func keep(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard event.getIntegerValueField(.eventSourceUserData) != TextInjector.ownKeys else { return false }
        // The end of a press that began before belongs to the app already.
        let isUp = [.keyUp, .leftMouseUp, .rightMouseUp].contains(type)
        guard !(isUp && held.isEmpty), let copy = event.copy() else { return false }
        held.append(copy)
        return true
    }

    func end(post: (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }) {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        (tap, source) = (nil, nil)
        let events = held
        held = []
        events.forEach(post)
    }
}
