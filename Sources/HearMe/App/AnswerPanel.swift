import AppKit

/// The answer to a question about selected text. Nothing is pasted and the user's app stays in front.
@MainActor
final class AnswerPanelController: NSObject, NSWindowDelegate {
    enum Phase: Equatable { case loading, answered(String), failed(Explainer.Failure) }

    /// The window promises to say when the model is ready.
    var onPreparing: () -> Void = {}
    let panel = AnswerPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 200),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    let textView = AnswerTextView()
    let actionButton = FocusButton(title: "複製回答", target: nil, action: nil)
    /// The only way anything goes over the selected text.
    let replaceButton = FocusButton(title: "換掉原文", target: nil, action: nil)
    var onReplace: ((Question) -> Void)?
    let escLabel = NSTextField(labelWithString: "Esc 關閉")
    let status = NSTextField(wrappingLabelWithString: "")
    let caution = NSTextField(wrappingLabelWithString: "")
    let heading = NSTextField(labelWithString: "回答")
    private(set) var phase: Phase = .loading
    /// Replaced by the UI test, which must not depend on what the model says.
    var answer: (Question) async throws -> String = { try await Explainer.answer(selected: $0.selected, question: $0.text) }

    /// Replaced for the evidence pictures; the model is there on this Mac.
    var whyUnavailable: () -> (text: String, canOpenSettings: Bool)? = { Polisher.whyUnavailable }

    private let closeButton = FocusButton(title: "", target: nil, action: nil)
    private let asked = NSTextField(wrappingLabelWithString: "")
    private let spinner = NSProgressIndicator()
    private let scroll = NSScrollView()
    private var textHeight: NSLayoutConstraint!
    private var question: Question?
    private var task: Task<Void, Never>?
    private var copied: Timer?
    private var copyTitle = "複製回答"

    override init() {
        super.init()
        build()
    }

    var isOpen: Bool { panel.isVisible }

    /// `takeKeyboard`: only when the user has not gone on typing. It is decided here once; when the answer
    /// arrives the user may be typing again.
    func open(_ q: Question, takeKeyboard: Bool) {
        question = q
        label(q)
        set(q.rewritten.map { .answered($0) } ?? .loading)
        if let o = HUDPanel.panelOrigin(for: panel.frame.size, room: 360) { panel.setFrameOrigin(o) }
        if takeKeyboard {
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(textView)
        } else { panel.orderFrontRegardless() }
        escLabel.isHidden = !panel.isKeyWindow
        if let text = q.rewritten {
            save(text, of: q, mode: "command", seconds: 0)
            announce("改好了，原文還沒有動。" + (q.canReplace ? (panel.isKeyWindow ? "按 Enter 換掉原文。" : "視窗裡有「換掉原文」。") : ""))
        } else { ask() }
    }

    private func label(_ q: Question) {
        let rewritten = q.rewritten != nil, hasCode = Explainer.hasCode(q.selected)
        asked.stringValue = (rewritten ? "你說：" : "你問：") + q.text
        heading.stringValue = rewritten ? "改好的內容" : "回答"
        copyTitle = rewritten ? "複製改好的內容" : "複製回答"
        replaceButton.isHidden = !q.canReplace
        escLabel.stringValue = q.canReplace ? "Enter 換掉原文，Esc 關閉" : "Esc 關閉"
        caution.stringValue = q.canReplace ? "原文還沒有動。小模型改的可能有錯，看過再換。"
            : rewritten ? "終端機裡的文字不能直接換掉。小模型改的可能有錯，貼上前先確認。"
            : "這台電腦上的小模型回答的，可能有錯。" + (hasCode ? "改之前先確認。" : "想改這段文字，請說「改成……」。")
        // Indentation only lines up in a fixed-width font.
        textView.font = rewritten && hasCode ? .monospacedSystemFont(ofSize: 13, weight: .regular) : .systemFont(ofSize: 14)
        panel.setAccessibilityLabel(heading.stringValue)
        textView.setAccessibilityLabel(heading.stringValue + "，唯讀")
    }

    /// The selected text is not kept.
    private func save(_ text: String, of q: Question, mode: String, seconds: TimeInterval) {
        History.shared.append(HistoryEntry(date: Date(), app: q.app, mode: mode, tone: "general", raw: q.text, output: text,
                                           audioSeconds: 0, transcribeSeconds: 0, polishSeconds: seconds))
    }

    /// Evidence hook: a state without a question or a model.
    func preview(_ q: Question, _ phase: Phase) {
        label(q)
        set(phase)
    }

    func close() {
        task?.cancel()
        task = nil
        question = nil
        copied?.invalidate()
        panel.orderOut(nil)
    }

    private func ask() {
        guard let q = question else { return }
        task?.cancel()
        announce("正在想答案")
        task = Task { [weak self, answer] in
            let started = Date()
            var next: Phase
            do { next = .answered(try await answer(q)) }
            catch let e as Explainer.Failure { next = .failed(e) }
            catch { EventLog.record("answer-failed", error: error); next = .failed(.noAnswer) }
            guard let self, !Task.isCancelled else { return }
            if case .answered(let text) = next {
                EventLog.record("answered", seconds: Date().timeIntervalSince(started), chars: text.count)
                self.save(text, of: q, mode: "answer", seconds: Date().timeIntervalSince(started))
            }
            self.set(next)
            switch next {
            case .answered: announce("回答好了，可能有錯")
            default: announce(ModelLanguages.spoken(self.status.stringValue))
            }
        }
    }

    func set(_ new: Phase) {
        phase = new
        copied?.invalidate()
        let loading = new == .loading
        spinner.isHidden = !loading
        if loading { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        var text = ""
        actionButton.title = copyTitle
        actionButton.isHidden = false
        actionButton.isEnabled = !loading
        switch new {
        case .loading: status.stringValue = "正在這台電腦上想答案，通常要 4–8 秒。"
        case .answered(let t): text = withoutLastBreak(t)
        case .failed(.noAnswer):
            status.stringValue = "這次沒有答出來\n換個問法，或只選出錯的那幾行。"
            actionButton.title = "再試一次"
        case .failed(.tooLong):
            status.stringValue = "選取的文字太長\n只選出錯的那幾行，再問一次。"
            actionButton.isHidden = true
        case .failed(.unavailable):
            let why = whyUnavailable() ?? ("Apple Intelligence 現在不能用。", true)
            let waiting = why.text == Polisher.preparing || Polisher.languageMismatch != nil ? Polisher.waiting ?? .unknown : nil
            status.stringValue = "這台 Mac 現在不能回答\n" + (waiting?.advice ?? why.text + (why.canOpenSettings ? "到「系統設定 → Apple Intelligence 與 Siri」打開它，再問一次。" : ""))
            actionButton.title = "打開系統設定"
            actionButton.isHidden = !(waiting?.canOpenSettings ?? why.canOpenSettings)
            if waiting?.canOpenSettings ?? false { onPreparing() }
        }
        let message = NSMutableAttributedString(string: status.stringValue, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor])
        let firstLine = (status.stringValue as NSString).range(of: "\n").location
        if firstLine != NSNotFound { message.addAttribute(.font, value: NSFont.systemFont(ofSize: 13, weight: .semibold), range: NSRange(location: 0, length: firstLine)) }
        status.attributedStringValue = message
        textView.string = text
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        scroll.isHidden = text.isEmpty
        caution.isHidden = text.isEmpty
        status.isHidden = !text.isEmpty
        actionButton.bezelColor = actionButton.isEnabled && replaceButton.isHidden ? .controlAccentColor : nil
        fit()
        textView.scrollToBeginningOfDocument(nil)
        if panel.isKeyWindow, panel.firstResponder === panel || (panel.firstResponder as? NSView)?.isHiddenOrHasHiddenAncestor == true {
            panel.makeFirstResponder(textView)
        }
    }

    /// A copied line break would run a command that is pasted into a terminal.
    private func withoutLastBreak(_ s: String) -> String { s.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) }

    @objc func act() {
        switch phase {
        case .answered(let text):
            TextInjector.leaveOnClipboard(withoutLastBreak(text))
            actionButton.title = "已複製"
            announce("已複製")
            copied?.invalidate()
            copied = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { if let self { self.actionButton.title = self.copyTitle } }
            }
        case .failed(.noAnswer): set(.loading); ask()
        case .failed(.unavailable):
            Permissions.openModelSettings()
            close()
        default: break
        }
    }

    /// Closed first: the keyboard has to be back in the app that holds the selection.
    @objc func replace() {
        guard let q = question, q.canReplace else { return }
        close()
        onReplace?(q)
    }

    @objc private func closeClicked() { close() }

    func windowDidBecomeKey(_ notification: Notification) { escLabel.isHidden = false }
    func windowDidResignKey(_ notification: Notification) { escLabel.isHidden = true }

    private func moveFocus(_ step: Int) {
        let loop: [NSView] = [textView] + [actionButton, replaceButton].filter { !$0.isHidden && $0.isEnabled } + [closeButton]
        let now = loop.firstIndex { $0 === panel.firstResponder } ?? 0
        panel.makeFirstResponder(loop[(now + step + loop.count) % loop.count])
    }

    // MARK: layout

    private func build() {
        HUDPanel.style(panel)
        panel.delegate = self
        panel.isMovableByWindowBackground = true
        panel.onTab = { [weak self] in self?.moveFocus($0) }
        panel.onReturn = { [weak self] in
            guard let self else { return }
            if self.panel.firstResponder === self.closeButton { self.close() }
            else if self.replaceButton.isHidden || self.panel.firstResponder === self.actionButton { self.act() }
            else { self.replace() }
        }
        panel.onCancel = { [weak self] in self?.close() }
        panel.onCopy = { [weak self] in if case .answered = self?.phase { self?.act() } }
        panel.setAccessibilityLabel("回答")

        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.maskImage = FixPanelController.roundedMask(14)

        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "關閉")
        closeButton.isBordered = false
        closeButton.contentTintColor = .labelColor
        closeButton.toolTip = "關閉"
        closeButton.setAccessibilityLabel("關閉")
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.widthAnchor.constraint(equalToConstant: 24).isActive = true
        closeButton.heightAnchor.constraint(equalToConstant: 24).isActive = true
        let top = NSStackView(views: [heading, NSView(), closeButton])

        for (label, size) in [(asked, 12.0), (status, 13.0), (caution, 12.0), (escLabel, 12.0)] {
            label.font = .systemFont(ofSize: size)
            label.textColor = .labelColor
            label.preferredMaxLayoutWidth = 448
        }
        asked.maximumNumberOfLines = 2
        asked.cell?.truncatesLastVisibleLine = true
        spinner.style = .spinning
        spinner.controlSize = .small
        status.preferredMaxLayoutWidth = 420
        let waiting = NSStackView(views: [spinner, status])
        waiting.spacing = 8

        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.drawsBackground = false
        textView.font = .systemFont(ofSize: 14)
        textView.textColor = .labelColor
        textView.textContainerInset = NSSize(width: 0, height: 4)
        textView.textContainer?.lineFragmentPadding = 0
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.frame = NSRect(x: 0, y: 0, width: 448, height: 44)
        textView.setAccessibilityLabel("回答，唯讀")
        scroll.documentView = textView
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        textHeight = scroll.heightAnchor.constraint(equalToConstant: 44)
        textHeight.isActive = true

        actionButton.bezelStyle = .push
        actionButton.target = self
        actionButton.action = #selector(act)
        actionButton.heightAnchor.constraint(equalToConstant: 28).isActive = true
        replaceButton.bezelStyle = .push
        replaceButton.bezelColor = .controlAccentColor
        replaceButton.isHidden = true
        replaceButton.target = self
        replaceButton.action = #selector(replace)
        replaceButton.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let bottom = NSStackView(views: [escLabel, NSView(), actionButton, replaceButton])

        let column = NSStackView(views: [top, asked, waiting, scroll, caution, bottom])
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
        for v in [top, asked, scroll, caution, bottom] { v.widthAnchor.constraint(equalToConstant: 448).isActive = true }
        panel.contentView = background
        panel.initialFirstResponder = textView
    }

    /// Answer 44–320 pt; the panel grows upwards from a fixed bottom edge.
    private func fit() {
        panel.contentView?.layoutSubtreeIfNeeded()      // the text has to wrap at its real width before it is measured
        if let container = textView.textContainer, let layout = textView.layoutManager {
            layout.ensureLayout(for: container)
            var height = max(44, ceil(layout.usedRect(for: container).height) + 8)
            if height > 320 {       // end on a whole line
                height = 44
                layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) { line, _, _, _, stop in
                    if line.maxY + 4 > 320 { stop.pointee = true } else { height = max(44, floor(line.maxY + 4)) }
                }
            }
            textHeight.constant = height
        }
        guard let content = panel.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let size = NSSize(width: 480, height: content.fittingSize.height)
        if panel.frame.size != size { panel.setFrame(NSRect(origin: panel.frame.origin, size: size), display: true) }
    }
}

/// ⌘C without a selection copies the whole answer.
final class AnswerPanel: KeyPanel {
    var onCopy: (() -> Void)?
    @objc func copy(_ sender: Any?) { onCopy?() }
}

final class AnswerTextView: NSTextView {
    override func copy(_ sender: Any?) {
        if selectedRange().length > 0 { super.copy(sender) } else { (window as? AnswerPanel)?.copy(sender) }
    }

    /// Read-only text has no use for typing keys: scroll, close, or run the button.
    override func keyDown(with event: NSEvent) {
        guard let panel = window as? KeyPanel else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 36, 48, 53, 76: panel.keyDown(with: event)
        case 49: if event.modifierFlags.contains(.shift) { pageUp(nil) } else { pageDown(nil) }
        case 125: scroll(by: 40)
        case 126: scroll(by: -40)
        default: super.keyDown(with: event)
        }
    }

    private func scroll(by dy: CGFloat) {
        guard let clip = enclosingScrollView?.contentView else { return }
        let y = min(max(0, clip.bounds.origin.y + dy), max(0, frame.height - clip.bounds.height))
        clip.scroll(to: NSPoint(x: 0, y: y))
        enclosingScrollView?.reflectScrolledClipView(clip)
    }
}
