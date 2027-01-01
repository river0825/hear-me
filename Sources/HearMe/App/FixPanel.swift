import AppKit

/// "改上一句": the pasted sentence in a small editor. Fix the wrong characters, press Enter, remembered.
/// AppKit rather than SwiftUI because Enter and Esc must stay with the input method while it is composing.
@MainActor
final class FixPanelController: NSObject, NSTextViewDelegate, NSWindowDelegate {
    enum Result { case remembered([FixPlan.Item], copied: Bool), copied }
    enum Origin {
        case pasted
        /// The sentence never reached the app.
        case unpasted
        /// It was fixed and copied before; nobody can tell whether that copy was pasted.
        case copied
    }

    /// Anything but the pasted sentence is worth copying as it is.
    enum Shown {
        case asPasted
        /// The pasted sentence with the remembered corrections; other mistakes may be left.
        case corrected
        /// As the user left it.
        case fixed
    }

    /// The second value is the sentence as the user left it.
    var onDone: ((Result, String) -> Void)?

    let panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 200),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    let textView = ComposingTextView()
    let copyButton = FocusButton(title: "", target: nil, action: nil)
    let rememberButton = FocusButton(title: "記住", target: nil, action: nil)
    private(set) var plan: FixPlan = .unchanged
    private(set) var checks: [NSButton] = []

    /// What was put in before and can be undone here.
    private let known: () -> [Correction]
    /// Saves what the user ticked, from the sentence before and after. False: it was not saved.
    private let remember: ([FixPlan.Item], String, String) -> Bool
    private let closeButton = FocusButton(title: "", target: nil, action: nil)
    private let scroll = NSScrollView()
    private let preview = NSStackView()
    private var textHeight: NSLayoutConstraint!
    private var original = ""
    private var translated = false
    private var origin: Origin = .pasted
    /// Whatever is submitted also has to replace the sentence on the clipboard.
    private var needsPaste: Bool { origin != .pasted }
    private var unchecked: Set<String> = []
    private var debounce: Timer?
    private var composing = false
    /// When the panel was last asked to open; nil while it is closed or closing.
    private var openedAt: TimeInterval?
    private var shows: Shown = .asPasted
    private var canSubmit: Bool { plan.canSubmit || (plan == .unchanged && shows != .asPasted) }

    init(known: @escaping () -> [Correction] = { [] }, remember: @escaping ([FixPlan.Item], String, String) -> Bool = { _, _, _ in true }) {
        (self.known, self.remember) = (known, remember)
        super.init()
        build()
    }

    var isOpen: Bool { panel.isVisible }
    private var text: String { textView.string }
    /// Closing now would lose something the user typed.
    var hasEdits: Bool { text != original || textView.hasMarkedText() }
    private var chosen: [FixPlan.Item] {
        zip(plan.items, checks).filter { $0.1.state == .on }.map(\.0)
    }

    func open(_ sentence: String, origin: Origin = .pasted, shows: Shown = .asPasted, translated: Bool = false) {
        openedAt = ProcessInfo.processInfo.systemUptime
        if isOpen { panel.makeKeyAndOrderFront(nil); return }
        load(sentence, origin: origin, shows: shows, translated: translated)
        place()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(textView)
    }

    func load(_ sentence: String, origin: Origin = .pasted, shows: Shown = .asPasted, translated: Bool = false) {
        original = sentence
        self.translated = translated
        self.origin = origin
        self.shows = origin == .copied ? .fixed : shows
        unchecked = []
        textView.string = sentence
        textView.undoManager?.removeAllActions()
        textView.setSelectedRange(NSRange(location: (sentence as NSString).length, length: 0))
        refresh()
        textView.scrollRangeToVisible(textView.selectedRange())
    }

    /// The dictation key was pressed while editing: ⌘V would land in this panel.
    func refuseDictation(then next: String = "再聽寫") {
        panel.makeKeyAndOrderFront(nil)
        if textView.hasMarkedText() { showHint("先選好字，再按 Enter 記住或按 Esc 關閉，\(next)。"); return }
        refresh()
        if !canSubmit { showHint("先改好或按 Esc 關閉，\(next)。") }      // the text was emptied
        else { showHint("先按 Enter \(chosen.isEmpty ? "複製" : "記住")或按 Esc 關閉，\(next)。") }
    }

    func close() {
        debounce?.invalidate()
        openedAt = nil      // orderOut takes the keyboard away too
        guard isOpen else { return }
        panel.orderOut(nil)
    }

    // MARK: actions

    /// Enter: the highlighted button.
    @objc func submitDefault() {
        refresh()
        guard canSubmit else { return }
        submit(copy: needsPaste || chosen.isEmpty)
    }

    @objc func submitCopy() {
        refresh()
        guard canSubmit else { return }
        submit(copy: true)
    }

    private func submit(copy: Bool) {
        let items = chosen, fixed = text
        guard items.isEmpty || remember(items, original, fixed) else { return showHint("沒有存成功，請再試一次。也可以取消勾選，只複製整句。") }
        if copy { TextInjector.leaveOnClipboard(fixed) }
        close()
        onDone?(items.isEmpty ? .copied : .remembered(items, copied: copy), fixed)
    }

    @objc private func cancelClicked() { close() }

    // MARK: text

    func textDidChange(_ notification: Notification) { textChanged() }

    private func textChanged() {
        fitText()
        debounce?.invalidate()
        // Half-typed 注音 is not an edit yet: say what comes next instead of judging it.
        if textView.hasMarkedText() {
            guard !composing else { return }
            composing = true
            checks = []
            showHint("選好字後按 Enter，再按一次 Enter 就記住。")
            copyButton.isEnabled = false
            rememberButton.isEnabled = false
            return
        }
        if composing { refresh(); announcePreview(); return }
        debounce = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(); self?.announcePreview() }
        }
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        // Enter and Esc belong to the input method while it is composing (注音選字).
        if textView.hasMarkedText() { return false }
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { return false }
            submitDefault()
        case #selector(NSResponder.cancelOperation(_:)):
            // 注音 ends the composing (the half-typed ㄐㄧ stays as text) before it passes this Esc on; only the next one is for the panel.
            if (textView as? ComposingTextView)?.wasComposing == true { return true }
            close()
        case #selector(NSResponder.insertTab(_:)): moveFocus(1)
        case #selector(NSResponder.insertBacktab(_:)): moveFocus(-1)
        default: return false
        }
        return true
    }

    func windowDidResignKey(_ notification: Notification) {
        // The second click of a double click on 改這句: the HUD is gone, so it hits the app behind it. Take the keyboard back.
        if let openedAt, ProcessInfo.processInfo.systemUptime - openedAt < NSEvent.doubleClickInterval {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.openedAt != nil else { return }
                self.panel.makeKeyAndOrderFront(nil)
            }
            return
        }
        if text == original { close() }     // nothing to lose
    }

    // MARK: preview

    func refresh() {
        debounce?.invalidate()
        composing = false
        plan = FixPlan.make(old: original, new: text, known: known(), translated: translated)
        checks = plan.items.map { item in
            let title = item.forget.map { "以後不再把「\($0.wrong)」換成「\($0.right)」" } ?? "以後把「\(item.wrong)」換成「\(item.right)」"
            let box = FocusCheckbox(checkboxWithTitle: title, target: self, action: #selector(toggled(_:)))
            box.font = .systemFont(ofSize: 13)
            box.lineBreakMode = .byTruncatingTail
            box.toolTip = title
            box.identifier = NSUserInterfaceItemIdentifier(item.wrong + "\u{0}" + item.right)
            box.state = unchecked.contains(box.identifier!.rawValue) ? .off : .on
            box.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            box.heightAnchor.constraint(equalToConstant: 24).isActive = true
            return box
        }
        if checks.isEmpty {
            if plan == .unchanged, shows != .asPasted {
                showHint((origin == .unpasted ? "這句還沒貼上。" : "") + (shows == .fixed ? "這是改好的句子，可以複製整句，也可以接著改。" : "已換上你記住的字，看過再複製整句，也可以接著改。"))
            } else if plan == .unchanged, needsPaste {
                showHint("直接改上面的錯字，以後會自動換掉。" + (origin == .unpasted ? "這句還沒貼上，" : "") + "改好會放進剪貼簿。")
            } else if plan == .onlyInsertDelete, text.count < original.count {
                showHint("接著打對的字。只刪字不會記住，仍可複製整句。")     // the wrong word is gone, the right one not typed yet
            } else {
                showHint(plan.hint)
            }
        } else {
            setPreview(checks)
        }
        updateButtons()
        fitText()
    }

    @objc private func toggled(_ box: NSButton) {
        guard let id = box.identifier?.rawValue else { return }
        if box.state == .on { unchecked.remove(id) } else { unchecked.insert(id) }
        updateButtons()
        fitText()
    }

    private func showHint(_ s: String) {
        let label = NSTextField(wrappingLabelWithString: s)
        label.font = .systemFont(ofSize: 12)
        label.textColor = .labelColor
        label.preferredMaxLayoutWidth = 448
        setPreview(checks + [label])
        fitText()
        if isOpen { announce(s) }
    }

    private func setPreview(_ views: [NSView]) {
        preview.arrangedSubviews.forEach { $0.removeFromSuperview() }
        views.forEach { preview.addArrangedSubview($0) }
    }

    private func announcePreview() {
        if !checks.isEmpty { announce(checks.map(\.title).joined(separator: "，")) }
    }

    private func updateButtons() {
        let learns = !chosen.isEmpty
        let single = needsPaste || (canSubmit && !learns)
        let verb = learns && chosen.allSatisfy { $0.forget != nil } ? "忘掉" : "記住"
        copyButton.title = learns || !canSubmit ? "\(verb)並複製整句" : "複製整句"
        rememberButton.title = verb
        rememberButton.isHidden = single
        copyButton.isEnabled = canSubmit
        rememberButton.isEnabled = canSubmit
        copyButton.bezelColor = single && canSubmit ? .controlAccentColor : nil
        rememberButton.bezelColor = canSubmit ? .controlAccentColor : nil
    }

    /// Text → checkboxes → copy → remember → close. Kept by hand: the rows are rebuilt while typing.
    private func moveFocus(_ step: Int) {
        let loop: [NSView] = [textView] + checks + [copyButton, rememberButton].filter { !$0.isHidden && $0.isEnabled } + [closeButton]
        let now = loop.firstIndex { $0 === panel.firstResponder } ?? 0
        panel.makeFirstResponder(loop[(now + step + loop.count) % loop.count])
    }

    /// Enter does what the focused button says; on a checkbox it is the highlighted button.
    private func returnOnButton() {
        let focused = panel.firstResponder
        if focused === closeButton { close() } else if focused === copyButton { submitCopy() } else { submitDefault() }
    }

    // MARK: layout

    private func build() {
        HUDPanel.style(panel)
        panel.delegate = self
        panel.onTab = { [weak self] in self?.moveFocus($0) }
        panel.onReturn = { [weak self] in self?.returnOnButton() }
        panel.onCommandReturn = { [weak self] in
            guard let self, !self.textView.hasMarkedText() else { return }
            self.submitCopy()
        }
        panel.onCancel = { [weak self] in self?.close() }
        panel.setAccessibilityLabel("改上一句")

        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.maskImage = Self.roundedMask(14)

        let title = NSTextField(labelWithString: "改上一句")
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "關閉")
        closeButton.isBordered = false
        closeButton.toolTip = "關閉（Esc）"
        closeButton.setAccessibilityLabel("關閉")
        closeButton.target = self
        closeButton.action = #selector(cancelClicked)
        closeButton.widthAnchor.constraint(equalToConstant: 24).isActive = true
        closeButton.heightAnchor.constraint(equalToConstant: 24).isActive = true
        let top = NSStackView(views: [title, NSView(), closeButton])

        textView.delegate = self
        textView.onComposing = { [weak self] in self?.textChanged() }
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = .systemFont(ofSize: 14)
        textView.textContainerInset = NSSize(width: 6, height: 10)
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.setAccessibilityLabel("上一句，可編輯")
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 6
        scroll.borderType = .noBorder
        scroll.focusRingType = .exterior
        textHeight = scroll.heightAnchor.constraint(equalToConstant: 44)
        textHeight.isActive = true

        preview.orientation = .vertical
        preview.alignment = .leading
        preview.spacing = 2

        let esc = NSTextField(labelWithString: "Esc 取消")
        esc.font = .systemFont(ofSize: 12)
        esc.textColor = .labelColor
        for (b, action) in [(copyButton, #selector(submitCopy)), (rememberButton, #selector(submitDefault))] {
            b.bezelStyle = .push
            b.target = self
            b.action = action
            b.heightAnchor.constraint(equalToConstant: 28).isActive = true
        }
        copyButton.toolTip = "⌘Enter"
        let bottom = NSStackView(views: [esc, NSView(), copyButton, rememberButton])
        bottom.spacing = 8

        let column = NSStackView(views: [top, scroll, preview, bottom])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 10
        column.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        column.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            column.topAnchor.constraint(equalTo: background.topAnchor),
            column.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            background.widthAnchor.constraint(equalToConstant: 480),
        ])
        for v in [top, scroll, preview, bottom] { v.widthAnchor.constraint(equalToConstant: 448).isActive = true }
        panel.contentView = background
        panel.initialFirstResponder = textView
        updateButtons()
    }

    /// Text field 44–132 pt, 220 for a prompt with sections; the panel grows upwards from a fixed bottom edge.
    private func fitText() {
        if let container = textView.textContainer, let layout = textView.layoutManager {
            layout.ensureLayout(for: container)
            textHeight.constant = min(PromptText.withoutTitles(original) == original ? 132 : 220, max(44, ceil(layout.usedRect(for: container).height) + 20))
        }
        guard let content = panel.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let size = NSSize(width: 480, height: content.fittingSize.height)
        if panel.frame.size != size { panel.setFrame(NSRect(origin: panel.frame.origin, size: size), display: true) }
    }

    private func place() {
        fitText()
        if let o = HUDPanel.panelOrigin(for: panel.frame.size) { panel.setFrameOrigin(o) }
    }

    static func roundedMask(_ r: CGFloat) -> NSImage {
        let side = r * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        image.resizingMode = .stretch
        return image
    }
}

/// AppKit does not send textDidChange for half-typed input method text.
final class ComposingTextView: NSTextView {
    var onComposing: (() -> Void)?

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        onComposing?()
    }
    override func unmarkText() {
        super.unmarkText()
        onComposing?()
    }
    override func paste(_ sender: Any?) { TextInjector.ignoringOwnRead { super.paste(sender) } }

    /// Whether something was being composed when the current key went down.
    private(set) var wasComposing = false
    override func keyDown(with event: NSEvent) {
        wasComposing = hasMarkedText()
        super.keyDown(with: event)
    }

    /// Tests only: stands in for the input method.
    var inputMethod: ((ComposingTextView) -> Void)?
    override func interpretKeyEvents(_ events: [NSEvent]) {
        if let inputMethod { inputMethod(self) } else { super.interpretKeyEvents(events) }
    }
}

/// Takes the keyboard without activating Hear Me, so the app the user was typing in stays in front.
class KeyPanel: NSPanel {
    var onReturn: (() -> Void)?
    var onTab: ((Int) -> Void)?
    var onCommandReturn: (() -> Void)?
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command), event.keyCode == 36 || event.keyCode == 76 { onCommandReturn?(); return true }
        return super.performKeyEquivalent(with: event) || edit(event)
    }

    /// The standard editing keys. The main menu only gets them while Hear Me is the active app, which it is not.
    private func edit(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard flags == .command || flags == [.command, .shift], let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
        let action: Selector
        switch (key, flags.contains(.shift)) {
        case ("a", false): action = #selector(NSText.selectAll(_:))
        case ("c", false): action = #selector(NSText.copy(_:))
        case ("x", false): action = #selector(NSText.cut(_:))
        case ("v", false): action = #selector(NSText.paste(_:))
        case ("z", false): action = Selector(("undo:"))
        case ("z", true): action = Selector(("redo:"))
        default: return false
        }
        return firstResponder?.tryToPerform(action, with: nil) ?? false
    }

    /// Only reached when a button has the focus; the text view handles its own keys.
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: onReturn?()
        case 53: onCancel?()
        case 48: onTab?(event.modifierFlags.contains(.shift) ? -1 : 1)
        default: super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Reachable with Tab even when "Keyboard navigation" is off in System Settings.
class FocusButton: NSButton {
    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49 { performClick(nil) } else { super.keyDown(with: event) }
    }
}

final class FocusCheckbox: FocusButton {}
