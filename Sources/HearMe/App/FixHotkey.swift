import AppKit
import Carbon.HIToolbox

/// Global shortcut for "改上一句". Carbon hot keys work without the Accessibility permission.
@MainActor
final class FixHotkey {
    var onPress: (() -> Void)?
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Returns false when another app already owns the shortcut.
    @discardableResult
    func register(_ choice: FixHotkeyChoice) -> Bool {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        guard choice != .off else { return true }
        installHandler()
        let modifiers = choice == .controlCommandE ? controlKey | cmdKey : controlKey | optionKey | cmdKey
        let id = EventHotKeyID(signature: OSType(0x4845_4152), id: 1)   // "HEAR"
        return RegisterEventHotKey(UInt32(kVK_ANSI_E), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &ref) == noErr
    }

    private func installHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            let me = Unmanaged<FixHotkey>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { me.onPress?() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
