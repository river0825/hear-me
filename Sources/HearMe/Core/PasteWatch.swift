import AppKit
import Carbon.HIToolbox

/// Looks at the piece Hear Me just pasted for a minute, so that a name the user corrects there can be learned.
/// What was read stays in memory until the end and goes nowhere but to `onEdit`.
@MainActor
final class PasteWatch {
    static let every: TimeInterval = 2, longest: TimeInterval = 60
    private var task: Task<Void, Never>?
    /// Bumped by every start and by `drop`: what an older look saw is not wanted any more.
    private var turn = 0
    /// Tests only.
    var isSecure: () -> Bool = { IsSecureEventInputEnabled() }
    var step = PasteWatch.every

    var isWatching: Bool { task != nil }

    /// `onEdit` gets the piece as it was last seen, once, when it differs from `text`.
    func start(_ text: String, isInFront: @escaping () -> Bool, in find: @escaping @Sendable () -> PasteField?, onEdit: @escaping (String) -> Void) {
        stop()
        guard !text.isEmpty, !isSecure() else { return }
        turn += 1
        let mine = turn, rounds = Int(Self.longest / Self.every), step = step
        task = Task { [weak self] in
            var seen = text
            if let look = await PieceLook.begin(text, in: find) {
                for _ in 0..<rounds {
                    try? await Task.sleep(nanoseconds: UInt64(step * 1e9))
                    // A password box anywhere, or another app: from here on it is none of our business.
                    guard let self, !Task.isCancelled, !self.isSecure(), isInFront() else { break }
                    let answer = await look.again()
                    if Task.isCancelled { break }
                    if case .text(let now) = answer { seen = now }
                    if answer == .lost { break }
                }
            }
            guard let self else { return }
            if self.dropped < mine, seen != text { onEdit(seen) }
            if self.turn == mine { self.task = nil }
        }
    }

    private var dropped = 0

    /// What was seen so far still counts.
    func stop() {
        task?.cancel()
        task = nil
    }

    /// The user switched it off: nothing that was seen counts.
    func drop() {
        dropped = turn
        stop()
    }
}

/// One stretch of one field, from the caret back to where the paste began. Nothing else may be read, and the field does
/// not tell where the stretch ends once its length has changed. So it is read only while that is certain:
/// as long as the field is as long as it was, or when it only grew behind the stretch. Otherwise this round is skipped.
/// Wrong characters are replaced by as many others, so the names this is for are seen all the same.
final class PieceLook: @unchecked Sendable {
    enum Answer: Equatable { case text(String), notNow, lost }

    private let field: PasteField, range: CFRange
    private var end: Int { range.location + range.length }
    private var length: Int, seen: String
    /// The length changed and nobody saw where.
    private var isUncertain = false

    private init(_ field: PasteField, _ range: CFRange, _ length: Int, _ text: String) { (self.field, self.range, self.length, seen) = (field, range, length, text) }

    static func begin(_ text: String, in find: @escaping @Sendable () -> PasteField?) async -> PieceLook? {
        await PasteField.offMain {
            let n = text.utf16.count
            guard let field = find(), !field.isSecure(), let caret = field.selection(), caret.length == 0, caret.location >= n, let length = field.length() else { return nil }
            let range = CFRange(location: caret.location - n, length: n)
            return field.exactly(range) == text ? PieceLook(field, range, length, text) : nil
        }
    }

    func again() async -> Answer { await PasteField.offMain { self.look() } }

    private func look() -> Answer {
        guard !field.isSecure(), let now = field.length(), let caret = field.selection() else { return .lost }
        if now == length {
            // Taken out here and put in somewhere else gives the same length. The caret says where the user was last.
            guard !isUncertain || (caret.location > range.location && caret.location < end) else { return .notNow }
            guard let s = field.exactly(range), field.length() == length else { return .notNow }
            (isUncertain, seen) = (false, s)
            return .text(s)
        }
        guard now > length, !isUncertain, caret.location >= end + now - length else { isUncertain = true; return .notNow }
        // The user goes on writing behind it. If it is not what it was, the guess was wrong.
        guard let s = field.exactly(range), s == seen else { return .lost }
        length = now
        return .text(s)
    }
}
