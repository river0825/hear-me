import AppKit
import SwiftUI

/// These windows are never the key window, so the first click has to count.
final class ClickThroughHostingView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Draws the HUD and puts it where `HUDPlacement` says. It never takes the keyboard.
@MainActor
final class HUDPanel {
    private final class Window: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    let panel: NSPanel
    private let neck: NSPanel
    private let hosting: ClickThroughHostingView<HUDView>
    private let pipeline: Pipeline
    private let settings: Settings
    private let onAction: (HUDAction) -> Void
    private let onCancel: () -> Void
    /// Whether Esc really cancels, so that the HUD does not promise what it cannot do.
    var escCancels: () -> Bool = { false }
    /// Tests: draw as if on this display.
    var fakeScreen: ScreenMetrics?
    var fakeReading: CaretLocator.Reading?

    private(set) var place = HUDPlacement(look: .flat, layout: .card, frame: .zero)
    /// "action" and "close", in the window, origin top left.
    private(set) var frames: [String: CGRect] = [:]
    private var reading = CaretLocator.Reading()
    /// Measured once per appearance: a status item that comes or goes must not make the HUD jump.
    private var measured: (ScreenMetrics, MenuBarSpace)?
    /// One dictation stays on one display.
    private var display: CGDirectDisplayID?
    private var wasLive = false
    /// Bumped by every show and hide; a caret that is found late belongs to an old one.
    private var turn = 0
    private var liveTimer: Timer?
    private var polishingSince: Date?
    private var hoverSince: Date?
    private var closeShown = false
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init(pipeline: Pipeline, settings: Settings, onAction: @escaping (HUDAction) -> Void = { _ in }, onCancel: @escaping () -> Void = {}) {
        (self.pipeline, self.settings, self.onAction, self.onCancel) = (pipeline, settings, onAction, onCancel)
        hosting = ClickThroughHostingView(rootView: HUDView(content: HUDContent(pipeline, settings: settings), place: place))
        // Size is set in place(); letting SwiftUI also resize the window fought with it.
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.safeAreaRegions = []    // beside the notch the safe area would push the text down
        (panel, neck) = (Self.window(), Self.window())
        panel.contentView = hosting
        let neckView = NSHostingView(rootView: NotchNeck().fill(.black))
        neckView.sizingOptions = []
        neckView.safeAreaRegions = []
        neck.contentView = neckView
        neck.ignoresMouseEvents = true
        neck.hasShadow = false
        // Without this the HUD stayed on a display that was unplugged, i.e. it disappeared.
        observe(.default, NSApplication.didChangeScreenParametersNotification)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification)
    }

    deinit { for (center, o) in observers { center.removeObserver(o) } }

    private static func window() -> NSPanel {
        let w = Window(contentRect: NSRect(x: 0, y: 0, width: 380, height: 60), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        style(w)
        return w
    }

    static func style(_ panel: NSPanel) {
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.animationBehavior = .none
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.panel.isVisible { self.measured = nil; self.layout() } }
        }))
    }

    /// Tests: a pointer that can be put anywhere.
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }
    /// Where the pointer was when the HUD appeared; nil once it has moved. A pointer that was left there wants nothing.
    private var restingPointer: NSPoint?
    var isHovered: Bool {
        let p = pointer()
        if let r = restingPointer {
            if hypot(p.x - r.x, p.y - r.y) <= 4 { return false }
            restingPointer = nil
        }
        return panel.isVisible && panel.frame.contains(p)
    }

    // MARK: showing

    /// The state changed. Looks for the caret first (0.15 s at most), so that the HUD never jumps after it is there.
    func show() {
        turn += 1
        let mine = turn, isLive = content.isLive
        if pipeline.state != .polishing { polishingSince = nil } else if polishingSince == nil { polishingSince = Date() }
        if isLive, wasLive { return present() }     // from listening to polishing: same place
        (wasLive, closeShown, hoverSince) = (isLive, false, nil)
        Task {
            let found: CaretLocator.Reading
            if let fakeReading { found = fakeReading } else { found = await CaretLocator.read() }
            guard turn == mine else { return }
            reading = found
            (display, measured, restingPointer) = (nil, nil, pointer())
            present()
        }
    }

    /// The text, the loudness or the Esc key changed: same place.
    func relayout() {
        guard panel.isVisible, panel.alphaValue > 0, content.isLive == wasLive else { return }
        layout()
    }

    func hide() {
        turn += 1
        let mine = turn
        wasLive = false
        (closeShown, hoverSince, polishingSince, display) = (false, nil, nil, nil)
        liveTimer?.invalidate()
        guard panel.isVisible else { return }
        panel.ignoresMouseEvents = true
        fade(to: 0) { [weak self] in
            guard let self, self.turn == mine else { return }
            self.panel.orderOut(nil)
            self.neck.orderOut(nil)
        }
    }

    private var content: HUDContent {
        HUDContent(pipeline, settings: settings, escCancels: escCancels(), polishingFor: polishingSince.map { Date().timeIntervalSince($0) } ?? 0)
    }

    private func present() {
        layout()
        if !panel.isVisible { panel.alphaValue = 0; neck.alphaValue = 0 }
        if place.neck == nil { neck.orderOut(nil) } else { neck.orderFrontRegardless() }
        panel.orderFrontRegardless()
        fade(to: 1)
        wasLive ? watchPointer() : liveTimer?.invalidate()
    }

    private func fade(to alpha: CGFloat, then: @escaping () -> Void = {}) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            (panel.alphaValue, neck.alphaValue) = (alpha, alpha)
            return then()
        }
        NSAnimationContext.runAnimationGroup({
            $0.duration = 0.15
            panel.animator().alphaValue = alpha
            neck.animator().alphaValue = alpha
        }, completionHandler: { MainActor.assumeIsolated(then) })
    }

    private func layout() {
        let content = content, (screen, menuBar) = measured ?? measure()
        measured = (screen, menuBar)
        var form = content.form
        func fittingHeight() -> CGFloat {
            // Measured as a card: `place` may still be the small form of the state before.
            draw(content, HUDPlacement.make(form, on: screen))
            hosting.layoutSubtreeIfNeeded()
            return ceil(hosting.fittingSize.height)
        }
        switch form {
        case .card: form = .card(height: fittingHeight())
        case .list: form = .list(height: fittingHeight())
        default: break
        }
        place = HUDPlacement.make(form, on: screen, avoid: reading.avoid, menuBar: menuBar)
        draw(content, place)
        panel.appearance = place.look == .notch ? NSAppearance(named: .darkAqua) : nil
        panel.hasShadow = place.look == .flat
        panel.ignoresMouseEvents = content.isLive && !closeShown
        if panel.frame != place.frame { panel.setFrame(place.frame, display: true) }
        if let n = place.neck { neck.setFrame(n.insetBy(dx: -NotchNeck.fillet, dy: 0), display: true) }
    }

    private func draw(_ content: HUDContent, _ place: HUDPlacement) {
        if !content.hasRedo { frames["redo"] = nil }     // it belongs to an older message
        hosting.rootView = HUDView(content: content, place: place, closeShown: closeShown,
                                   onAction: { [weak self] in self?.act($0) },
                                   onClose: { [weak self] in self?.close() },
                                   onFrame: { [weak self] in self?.frames[$0] = $1 })
    }

    /// Under the button 翻譯／換語氣. nil while the button is not on the screen.
    var menuPlace: (view: NSView, point: NSPoint)? {
        guard panel.isVisible, panel.alphaValue > 0, content.hasRedo, let f = frames["redo"] else { return nil }
        return (hosting, NSPoint(x: f.minX, y: hosting.isFlipped ? f.maxY + 4 : hosting.bounds.height - f.maxY - 4))
    }

    /// How many lines of words fit: fewer on a card that says something else too.
    var linesForWords: Int { if case .list = content.form { return 4 } else { return 2 } }

    /// Under 看其他的.
    var moreWordsPlace: (view: NSView, point: NSPoint)? {
        guard panel.isVisible, let f = frames["more"] else { return nil }
        return (hosting, NSPoint(x: f.minX, y: hosting.isFlipped ? f.maxY + 4 : hosting.bounds.height - f.maxY - 4))
    }

    private func act(_ action: HUDAction) {
        onAction(action)
        // It leads somewhere else; the message has done its job.
        if [.openPermission, .openMicrophone, .openModelSettings].contains(action) { pipeline.dismissResult() }
    }

    private func close() {
        if pipeline.state.isFinished {
            if pipeline.report.isWordsNews, case .done = pipeline.state { settings.sawWordsNews() }
            pipeline.dismissResult()
        } else if closeShown { onCancel() }
    }

    // MARK: listening: clicks go through until the pointer has rested on it

    private func watchPointer() {
        liveTimer?.invalidate()
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.pointerTick() } }
        RunLoop.main.add(t, forMode: .common)
        liveTimer = t
    }

    private func pointerTick() {
        hoverSince = isHovered ? hoverSince ?? Date() : nil
        let show = hoverSince.map { Date().timeIntervalSince($0) >= 0.3 } ?? false && pipeline.canCancel
        let isSlow = polishingSince.map { Date().timeIntervalSince($0) > HUDContent.slow } ?? false
        if show != closeShown || isSlow { closeShown = show; layout() }
    }

    // MARK: where

    private func measure() -> (ScreenMetrics, MenuBarSpace) {
        if let fakeScreen { return (fakeScreen, MenuBarSpace(menusEnd: reading.menusEnd)) }
        guard let screen = pickScreen(), let main = NSScreen.screens.first else { return (ScreenMetrics(frame: .zero, visibleFrame: .zero), .init()) }
        display = screen.displayID
        let items = MenuBarProbe.items(), f = screen.frame
        let inWindowServer = CGRect(x: f.minX, y: main.frame.maxY - f.maxY, width: f.width, height: f.height)
        let shown = MenuBarProbe.isShown(items, on: inWindowServer)
        let m = ScreenMetrics(frame: f, visibleFrame: screen.visibleFrame, safeTop: screen.safeAreaInsets.top,
                              leftWidth: screen.auxiliaryTopLeftArea?.width, rightWidth: screen.auxiliaryTopRightArea?.width,
                              menuBarShown: shown, scale: screen.backingScaleFactor)
        let menusEnd = reading.menusEnd.flatMap { $0 > f.minX && $0 <= f.maxX ? $0 : nil }
        return (m, MenuBarSpace(menusEnd: menusEnd, itemsStart: MenuBarProbe.itemsStart(items, on: inWindowServer, barHeight: m.barHeight)))
    }

    /// The display the user is typing on, then the one the pointer is on.
    private func pickScreen() -> NSScreen? {
        let all = NSScreen.screens
        if let display, let same = all.first(where: { $0.displayID == display }) { return same }
        func holding(_ r: NSRect?) -> NSScreen? {
            guard let r else { return nil }
            return all.first { $0.frame.contains(NSPoint(x: r.midX, y: r.midY)) }
        }
        return holding(reading.caret) ?? holding(reading.element) ?? holding(reading.window)
            ?? all.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? all.first
    }

    /// Where the answer and 改上一句 windows open. `room`: how tall the window may still grow.
    static func panelOrigin(for size: NSSize, room: CGFloat = 0) -> NSPoint? {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else { return nil }
        return HUDPlacement.panelOrigin(size: size, room: room, visible: visible, avoid: CaretLocator.readNow().avoid)
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID? { deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }
}

/// VoiceOver does not follow windows that never take focus, so say it.
@MainActor
func announce(_ text: String) {
    NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
        .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
    ])
}
