import AppKit
import CoreGraphics

/// Puts text into whatever app is in front by pasting it, then restores the clipboard.
enum TextInjector {
    private static let keyV: CGKeyCode = 9
    private static let keyC: CGKeyCode = 8

    struct ClipboardSnapshot {
        let items: [NSPasteboardItem]
        static func take() -> ClipboardSnapshot {
            let items = (NSPasteboard.general.pasteboardItems ?? []).map { item -> NSPasteboardItem in
                let copy = NSPasteboardItem()
                for type in item.types {
                    if let data = item.data(forType: type) { copy.setData(data, forType: type) }
                }
                return copy
            }
            return ClipboardSnapshot(items: items)
        }
        func restore() {
            let pb = NSPasteboard.general
            pb.clearContents()
            if !items.isEmpty { pb.writeObjects(items) }
        }
    }

    enum PasteOutcome: String {
        case pasted          // the target app read the text from the clipboard
        case notRead         // ⌘V was sent but nobody asked for the text
        case noPermission    // macOS would drop the key press silently

        var eventName: StaticString {
            switch self {
            case .pasted: return "pasted"
            case .notRead: return "not-read"
            case .noPermission: return "no-permission"
            }
        }
    }

    /// Hands the text over only when somebody asks for it, which is how we know a paste really happened.
    private final class LazyText: NSObject, NSPasteboardItemDataProvider {
        let text: String
        private(set) var wasRead = false
        var onRead: (() -> Void)?
        init(_ text: String) { self.text = text }
        func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
            item.setString(text, forType: type)
            guard !wasRead else { return }
            wasRead = true
            onRead?()
        }
    }

    /// Asks clipboard managers not to record (and therefore not to read) this item; see nspasteboard.org.
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    /// Text that was not pasted yet, still waiting on the clipboard for the user's own ⌘V.
    @MainActor private static var waiting: (provider: LazyText, changeCount: Int)?
    @MainActor private static var pendingRestore: (snapshot: ClipboardSnapshot, changeCount: Int, work: DispatchWorkItem)?

    /// On every key Hear Me sends, so that it is not taken for the user's.
    static let ownKeys: Int64 = 0x4845_4152

    /// Leave `text` for the user's own ⌘V and tell when it was pasted.
    @MainActor
    static func offerOnClipboard(_ text: String, onRead: @escaping () -> Void) {
        pendingRestore?.work.cancel()
        pendingRestore = nil
        wait(offer(text), onRead)
    }

    static var canPostKeys: Bool { CGPreflightPostEventAccess() || AXIsProcessTrusted() }

    /// Paste with ⌘V and report whether the app in front took the text. When it did not, the text stays on
    /// the clipboard so the user can press ⌘V. `pid` sends the key to one process only (tests).
    @MainActor
    static func paste(_ text: String, restoreClipboard: Bool, pid: pid_t? = nil, timeout: TimeInterval = 1.5,
                      onLateRead: (() -> Void)? = nil) async -> PasteOutcome {
        let pb = NSPasteboard.general
        guard canPostKeys else {
            pendingRestore?.work.cancel()
            pendingRestore = nil
            wait(offer(text), onLateRead)
            return .noPermission
        }
        var snapshot: ClipboardSnapshot?
        if restoreClipboard {
            // Two dictations in a row: the clipboard still holds our previous text, keep the user's own.
            if let p = pendingRestore, p.changeCount == pb.changeCount { snapshot = p.snapshot } else { snapshot = .take() }
        }
        pendingRestore?.work.cancel()
        pendingRestore = nil

        let provider = offer(text)
        let ours = pb.changeCount
        postKey(keyV, flags: .maskCommand, pid: pid)

        let deadline = Date().addingTimeInterval(timeout)
        while !provider.wasRead, Date() < deadline { try? await Task.sleep(nanoseconds: 20_000_000) }
        guard provider.wasRead else {
            // The user is told the text is on the clipboard, so it has to be, even if something else got there.
            wait(pb.changeCount == ours ? provider : offer(text), onLateRead)
            return .notRead
        }
        if let snapshot {
            // Some apps read twice; give them a moment. If someone copied meanwhile, theirs wins.
            let work = DispatchWorkItem {
                pendingRestore = nil
                if pb.changeCount == ours { snapshot.restore() }
            }
            pendingRestore = (snapshot, ours, work)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
        }
        return .pasted
    }

    @MainActor
    private static func offer(_ text: String) -> LazyText {
        let provider = LazyText(text)
        let item = NSPasteboardItem()
        item.setDataProvider(provider, forTypes: [.string])
        item.setString("", forType: transientType)
        let pb = NSPasteboard.general
        waiting = nil
        pb.clearContents()
        pb.writeObjects([item])
        return provider
    }

    @MainActor
    private static func wait(_ provider: LazyText, _ onRead: (() -> Void)?) {
        provider.onRead = onRead
        waiting = (provider, NSPasteboard.general.changeCount)
    }

    /// Runs `body`, which may read the clipboard inside Hear Me, without taking that for the user's paste elsewhere.
    @MainActor
    static func ignoringOwnRead(_ body: () -> Void) {
        guard let w = waiting, !w.provider.wasRead, NSPasteboard.general.changeCount == w.changeCount else { return body() }
        let onRead = w.provider.onRead
        w.provider.onRead = nil
        body()
        if w.provider.wasRead { wait(offer(w.provider.text), onRead) } else { w.provider.onRead = onRead }
    }

    /// Stop watching for a late paste and make sure the text itself is on the clipboard, so it survives us.
    @MainActor
    static func settle() {
        guard let w = waiting else { return }
        waiting = nil
        w.provider.onRead = nil
        if !w.provider.wasRead, NSPasteboard.general.changeCount == w.changeCount { leaveOnClipboard(w.provider.text) }
    }

    @MainActor
    static func leaveOnClipboard(_ text: String) {
        pendingRestore?.work.cancel()
        pendingRestore = nil
        waiting = nil
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    /// Copy the current selection via ⌘C and return it. Clipboard is restored afterwards.
    static func copySelection(pid: pid_t? = nil) async -> String? {
        let snapshot = ClipboardSnapshot.take()
        let pb = NSPasteboard.general
        pb.clearContents()
        let before = pb.changeCount
        postKey(keyC, flags: .maskCommand, pid: pid)
        var text: String?
        for _ in 0..<12 {
            try? await Task.sleep(nanoseconds: 50_000_000)
            if pb.changeCount != before, let s = pb.string(forType: .string) { text = s; break }
        }
        snapshot.restore()
        return text
    }

    static func postKey(_ key: CGKeyCode, flags: CGEventFlags, pid: pid_t? = nil) {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }
        source.userData = ownKeys
        let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        down?.flags = flags
        up?.flags = flags
        if let pid {
            down?.postToPid(pid)
            up?.postToPid(pid)
        } else {
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        }
    }
}
