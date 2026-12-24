import AppKit
import Carbon.HIToolbox

/// Puts a new version over the text that was just pasted, only when it is certain that it is still that text.
@MainActor
enum Replacer {
    enum Outcome: Equatable {
        case replaced
        /// Something was typed, clicked or opened since the paste: nothing was touched.
        case moved
        /// The user did nothing, but the app does not tell where the text is: nothing was touched.
        case unsure
        case terminal
        /// It was selected, but the app did not take ⌘V.
        case notRead
        case noPermission

        var eventName: StaticString {
            switch self {
            case .replaced: return "replaced"
            case .moved: return "moved"
            case .unsure: return "unsure"
            case .terminal: return "terminal"
            case .notRead: return "not-read"
            case .noPermission: return "no-permission"
            }
        }
    }

    /// Selecting back key by key takes time, and during it the text can be lost.
    static let mostKeys = 200

    /// `isUntouched`: nothing was typed or clicked since the paste. `isInFront`: the app that was pasted into still is.
    /// `target`: that app. `pid`, `field`: tests only, keys go to this process and this is where the text is.
    static func replace(_ old: String, with new: String, bundleId: String?, target: pid_t?, isUntouched: () -> Bool, isInFront: () -> Bool,
                        restoreClipboard: Bool, pid: pid_t? = nil, field: (@Sendable () -> PasteField?)? = nil, onLateRead: @escaping () -> Void) async -> Outcome {
        func giveUp(_ why: Outcome) -> Outcome { TextInjector.offerOnClipboard(new, onRead: onLateRead); return why }
        if Settings.isTerminal(bundleId) { return giveUp(.terminal) }
        guard TextInjector.canPostKeys else { return giveUp(.noPermission) }
        let hold = KeyHold()
        // Never tell people that they moved the caret when they did not.
        func lost() -> Outcome { giveUp(isUntouched() && isInFront() && !hold.isInterrupted ? .unsure : .moved) }
        guard !old.isEmpty, isInFront(), let process = target ?? pid else { return lost() }
        if pid == nil {
            // ⌃⌥⌘ still down would turn ⇧← into another shortcut.
            let deadline = Date().addingTimeInterval(2)
            while !CGEventSource.flagsState(.combinedSessionState).isDisjoint(with: [.maskControl, .maskAlternate, .maskCommand, .maskShift]) {
                guard Date() < deadline else { return lost() }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            // While a password field is open nobody can tell whether something was typed.
            guard !IsSecureEventInputEnabled() else { return lost() }
        }
        guard hold.begin() else { return lost() }
        defer { hold.end() }

        // The clean way: the field says what is in front of the caret, and selects it itself.
        let find = field ?? { PasteField.focused(in: process) }
        /// Always to the app that has the text, even when another one came to the front: what is left selected there is
        /// gone with the next key, and the other app must not get our keys.
        func deselect() async {
            if await !PasteField.unselect(old, in: find) { press(kVK_RightArrow, 1, [], process) }
        }
        switch await PasteField.select(old, in: find) {
        case .selected: break
        case .unclear: return lost()
        case .no(let matches):
            guard matches || (isUntouched() && !Settings.hasTerminalInside(bundleId)), old.count <= mostKeys, !hold.isInterrupted, isInFront() else { return lost() }
            press(kVK_LeftArrow, old.count, [.maskShift], pid)
            try? await Task.sleep(nanoseconds: 60_000_000)
            let found = await TextInjector.copySelection(pid: pid) ?? ""
            guard found == old else {
                // Nothing copied: a slow app may still have it selected. The same steps forward end where they began,
                // and → alone would move the caret when nothing was selected.
                if found.isEmpty { press(kVK_RightArrow, old.count, [.maskShift], process) } else { press(kVK_RightArrow, 1, [], process) }
                return lost()
            }
        }
        guard !hold.isInterrupted, isInFront() else { await deselect(); return lost() }
        switch await TextInjector.paste(new, restoreClipboard: restoreClipboard, pid: pid, onLateRead: onLateRead) {
        case .pasted: return .replaced
        case .noPermission: await deselect(); return .noPermission
        case .notRead: await deselect(); return .notRead
        }
    }

    private static func press(_ key: Int, _ times: Int, _ flags: CGEventFlags, _ pid: pid_t?) {
        for _ in 0..<times { TextInjector.postKey(CGKeyCode(key), flags: flags.union([.maskNumericPad, .maskSecondaryFn]), pid: pid) }
    }
}
