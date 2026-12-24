import AppKit

/// The languages and tones for the text that was just pasted. The same menu on the HUD, for ⌃⌥⌘R and in the menu bar.
@MainActor
enum RedoMenu {
    /// `restoreOnly`: there is no model, but the way back works without it.
    static func make(_ p: Pasted, restoreOnly: Bool, onChoose: @escaping (RedoChoice) -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        // Says which text it is about.
        let flat = p.shown.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let head = NSMenuItem(title: "「\(flat.prefix(16))\(flat.count > 16 ? "…" : "")」", action: nil, keyEquivalent: "")
        head.isEnabled = false
        if p.isTerminal { head.subtitle = "終端機裡不能直接換，新的會放到剪貼簿" }
        menu.addItem(head)

        func add(_ choice: RedoChoice, _ title: String, _ subtitle: String? = nil, isCurrent: Bool = false) {
            let item = ChoiceItem(title, isCurrent ? nil : { onChoose(choice) })
            item.subtitle = subtitle
            item.setAccessibilityLabel(subtitle.map { "\(title)，\($0)" } ?? title)
            item.state = isCurrent ? .on : .off
            item.isEnabled = !isCurrent
            menu.addItem(item)
        }
        if !restoreOnly {
            menu.addItem(.separator())
            for language in p.languages { add(.language(language), RedoChoice.language(language).verb) }
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: "語氣"))
            for tone in Tone.allCases { add(.tone(tone), tone.name, tone.hint, isCurrent: tone == p.shown.tone) }
        }
        if p.canRestore {
            menu.addItem(.separator())
            add(.restore, "還原成第一次貼上的")
        }
        return menu
    }

    /// Opens without making Hear Me the active app, so the text field in front keeps the caret. Returns when it is closed.
    static func open(_ menu: NSMenu, at place: (view: NSView, point: NSPoint)) {
        menu.popUp(positioning: nil, at: place.point, in: place.view)
    }

    private final class ChoiceItem: NSMenuItem {
        private let run: (() -> Void)?
        init(_ title: String, _ run: (() -> Void)?) {
            self.run = run
            super.init(title: title, action: #selector(chosen), keyEquivalent: "")
            target = self
        }
        required init(coder: NSCoder) { fatalError("not from a nib") }
        // After the menu is gone: the keyboard has to be back at the app in front.
        @objc private func chosen() { if let run { DispatchQueue.main.async(execute: run) } }
    }
}
