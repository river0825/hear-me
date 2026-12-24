import AppKit
import Carbon.HIToolbox

/// Global shortcuts: "改上一句" and, on the key beside it, 翻譯／換語氣. Carbon hot keys work without the Accessibility permission.
@MainActor
final class FixHotkey {
    enum Key: UInt32, CaseIterable { case fix = 1, redo = 2 }

    var onPress: (() -> Void)?
    var onRedo: (() -> Void)?
    private var refs: [Key: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?

    /// False for a shortcut that another app already owns. Both are off together.
    @discardableResult
    func register(_ choice: FixHotkeyChoice) -> (fix: Bool, redo: Bool) {
        refs.values.forEach { UnregisterEventHotKey($0) }
        refs = [:]
        guard choice != .off else { return (true, true) }
        installHandler()
        let all = controlKey | optionKey | cmdKey
        // Not ⌃⌘R, whatever 改上一句 uses: that is Run Without Building in Xcode.
        return (add(.fix, kVK_ANSI_E, choice == .controlCommandE ? controlKey | cmdKey : all), add(.redo, kVK_ANSI_R, all))
    }

    private func add(_ key: Key, _ code: Int, _ modifiers: Int) -> Bool {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x4845_4152), id: key.rawValue)   // "HEAR"
        guard RegisterEventHotKey(UInt32(code), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &ref) == noErr else { return false }
        refs[key] = ref
        return true
    }

    /// Which shortcut it was: there is one handler for both.
    func pressed(_ id: UInt32) {
        switch Key(rawValue: id) {
        case .fix: onPress?()
        case .redo: onRedo?()
        case nil: break
        }
    }

    private func installHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context else { return noErr }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                    MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr else { return noErr }
            let me = Unmanaged<FixHotkey>.fromOpaque(context).takeUnretainedValue()
            let number = id.id
            DispatchQueue.main.async { me.pressed(number) }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
