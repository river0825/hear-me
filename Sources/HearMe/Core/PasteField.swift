import ApplicationServices
import Foundation

/// The field the text was pasted into, as Accessibility shows it. The three calls block, so never on the main thread.
/// Only the piece Hear Me pasted is compared; nothing is kept.
struct PasteField: @unchecked Sendable {
    /// `unclear`: the app did not answer in time and may still do it.
    enum Answer { case done, refused, unclear }

    var selection: () -> CFRange?
    var text: (CFRange) -> String?
    var select: (CFRange) -> Answer
    /// These three are for looking again later. Of the whole field only the length is asked for; `exactly` never falls
    /// back to reading all of it, so a field that cannot give one stretch is not read at all.
    var length: () -> Int? = { nil }
    var exactly: (CFRange) -> String? = { _ in nil }
    var isSecure: () -> Bool = { false }

    enum Result: Equatable {
        case selected
        /// Nothing was selected, so another way may be tried. `matches`: the text is in front of the caret, but the field does not let itself be selected.
        case no(matches: Bool)
        /// The app was asked to select and nobody knows whether it did. The caret was put back.
        case unclear
    }

    /// After `patience` nothing is selected any more: work that was given up must not select behind the user's back.
    static func select(_ old: String, patience: TimeInterval = 0.8, confirm: TimeInterval = 0.6, in find: @escaping @Sendable () -> PasteField?) async -> Result {
        await offMain { selectNow(old, patience, confirm, find) }
    }

    /// Takes back the selection made by `select`, also when another app came to the front. True only when it is seen to be gone:
    /// the user's keys go on right after this, and one of them would replace the text.
    static func unselect(_ old: String, confirm: TimeInterval = 0.6, in find: @escaping @Sendable () -> PasteField?) async -> Bool {
        await offMain {
            guard let field = find(), let now = field.selection(), now.length == old.utf16.count, field.text(now) == old,
                  field.select(CFRange(location: now.location + now.length, length: 0)) != .refused else { return false }
            let asked = Date()
            repeat {
                if field.selection()?.length == 0 { return true }
                usleep(20_000)
            } while Date().timeIntervalSince(asked) < confirm
            return false
        }
    }

    static func offMain<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { c in DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: body()) } }
    }

    private static func selectNow(_ old: String, _ patience: TimeInterval, _ confirm: TimeInterval, _ find: () -> PasteField?) -> Result {
        let started = Date(), length = old.utf16.count
        guard let field = find(), let caret = field.selection(), caret.length == 0, caret.location >= length else { return .no(matches: false) }
        let range = CFRange(location: caret.location - length, length: length)
        guard field.text(range) == old, Date().timeIntervalSince(started) < patience else { return .no(matches: false) }
        func isSelected() -> Bool { field.selection().map { $0.location == range.location && $0.length == range.length } ?? false }

        guard field.select(range) != .refused else { return .no(matches: true) }
        // Some apps say yes and do it a moment later, or never.
        let asked = Date()
        repeat {
            if isSelected() { return .selected }
            usleep(20_000)
        } while Date().timeIntervalSince(asked) < confirm
        // Apps answer in order, so this comes after the selection even when both are late.
        _ = field.select(caret)
        // One that does it later still. Not in the background: the user's keys are kept back until this returns.
        let until = Date().addingTimeInterval(1)
        while Date() < until || (isSelected() && Date() < until.addingTimeInterval(confirm)) {
            if isSelected() { _ = field.select(caret) }
            usleep(20_000)
        }
        return .unclear
    }

    /// The field with the keyboard in the app `pid`.
    static func focused(in pid: pid_t) -> PasteField? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        guard let f = get(app, kAXFocusedUIElementAttribute), CFGetTypeID(f) == AXUIElementGetTypeID() else { return nil }
        return PasteField(f as! AXUIElement)
    }

    private static func get(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
}

extension PasteField {
    init(_ element: AXUIElement) {
        AXUIElementSetMessagingTimeout(element, 0.2)
        selection = {
            var r = CFRange()
            guard let v = Self.get(element, kAXSelectedTextRangeAttribute), CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetValue(v as! AXValue, .cfRange, &r) else { return nil }
            return r
        }
        func stretch(_ range: CFRange) -> String? {
            var range = range, out: CFTypeRef?
            guard let arg = AXValueCreate(.cfRange, &range) else { return nil }
            return AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString, arg, &out) == .success ? out as? String : nil
        }
        exactly = stretch
        length = { Self.get(element, kAXNumberOfCharactersAttribute) as? Int }
        // Asked every time. A field that does not say what it is gets no second look.
        isSecure = {
            var subrole: CFTypeRef?
            switch AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole) {
            case .success: if (subrole as? String) == kAXSecureTextFieldSubrole as String { return true }
            case .noValue, .attributeUnsupported: break     // most ordinary fields have none
            default: return true                            // no answer: it may be one
            }
            return Self.get(element, kAXRoleAttribute) == nil
        }
        text = { range in
            if let s = stretch(range) { return s }
            guard let all = Self.get(element, kAXValueAttribute) as? NSString, range.location + range.length <= all.length else { return nil }
            return all.substring(with: NSRange(location: range.location, length: range.length))
        }
        select = { range in
            var range = range
            guard let arg = AXValueCreate(.cfRange, &range) else { return .refused }
            switch AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, arg) {
            case .success: return .done
            case .cannotComplete: return .unclear
            default: return .refused
            }
        }
    }
}
