import AppKit
import SwiftUI

struct HUDView: View {
    @ObservedObject var pipeline: Pipeline
    @ObservedObject var settings: Settings
    var onFix: () -> Void = {}
    var onOpenPermission: () -> Void = {}
    var onRevert: () -> Void = {}
    var onOpenModelSettings: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var icon: (name: String, color: Color) {
        switch pipeline.state {
        case .idle: return ("mic", .gray)
        case .listening: return ("mic.fill", .red)
        case .polishing: return ("sparkles", .orange)
        case .done: return ("checkmark.circle.fill", .green)
        case .notPasted(_, let noPermission): return (noPermission ? "lock.fill" : "exclamationmark.triangle.fill", .orange)
        case .error: return ("exclamationmark.triangle.fill", .orange)
        case .notice(let n): return n.ok ? ("checkmark.circle.fill", .green) : ("info.circle", .gray)
        }
    }

    private var title: String {
        switch pipeline.state {
        case .idle: return ""
        case .listening(let mode): return mode == .command ? "說出要對選取文字做什麼…" : "聽寫中…"
        case .polishing: return "整理中…"
        case .done: return pipeline.report.title
        case .notPasted: return "沒貼上，請按 ⌘V"
        case .error(let m): return m
        case .notice(let n): return n.title
        }
    }

    private var detail: String {
        switch pipeline.state {
        case .listening, .polishing: let heard = String((pipeline.finalText + pipeline.volatileText).suffix(90))
            return heard.isEmpty && pipeline.state == .listening(mode: .command) ? "例如「改短一點」，或「這個錯誤是什麼意思」" : heard
        case .done(let t): return pipeline.report.note ?? String(t.prefix(120))
        case .notPasted(_, let noPermission):
            return noPermission ? "文字已在剪貼簿。允許「輔助使用」後就會自動貼上。" : "文字已在剪貼簿。先點一下要輸入的位置，再按 ⌘V。"
        case .notice(let n): return n.detail
        default: return ""
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon.name).font(.system(size: 16)).foregroundStyle(icon.color).frame(width: 20)
                .modifier(PulseIfListening(active: pipeline.isListening && !reduceMotion))
                .accessibilityHidden(true)
            if rows.isEmpty, !isNews {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    if !detail.isEmpty { small(detail).lineLimit(2) }
                    if let caution { small(caution) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                button
            } else {
                // The text gets the full width; the button only takes the title's line.
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(title).font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity, alignment: .leading)
                        button
                    }
                    if rows.isEmpty { small(detail).lineLimit(2) }
                    ForEach(rows, id: \.self) { small($0).lineLimit(1) }
                    if let caution { small(caution) }
                    if isNews {
                        small("這次更新後，在終端機和寫程式的 App 會先整理再貼上。").fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(width: 380, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color(nsColor: .separatorColor)))
        // It may cover the field the user wants to click: a click beside the button puts it away.
        .contentShape(Rectangle())
        .onTapGesture { pipeline.dismissResult() }
    }

    private var caution: String? { if case .done = pipeline.state { return pipeline.report.caution } else { return nil } }
    private var isNews: Bool { if case .done = pipeline.state { return pipeline.report.isNews } else { return false } }
    private var rows: [String] {
        if case .done = pipeline.state, pipeline.report.note == nil { return pipeline.report.rows } else { return [] }
    }
    private func small(_ s: String) -> some View { Text(s).font(.system(size: 12)).foregroundStyle(Color(nsColor: .labelColor)) }

    @ViewBuilder private var button: some View {
        switch HUDAction.of(pipeline) {
        case .fix:
            HStack(spacing: 6) {
                if case .done = pipeline.state, settings.fixHotkey != .off, !settings.fixHotkeyTaken {
                    Text(settings.fixHotkey.keys).font(.system(size: 11)).foregroundStyle(Color(nsColor: .labelColor))
                }
                hudButton("改這句", action: onFix)
            }
            .fixedSize()
        case .revert: hudButton("改回原來的方式", action: onRevert).fixedSize()
        case .openPermission: hudButton("打開設定", action: onOpenPermission).fixedSize()
        case .openModelSettings: hudButton("打開設定", action: onOpenModelSettings).fixedSize()
        case nil: EmptyView()
        }
    }

    private func hudButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(label).font(.system(size: 12, weight: .medium)).frame(height: 20) }
            .buttonStyle(.bordered).controlSize(.regular)
    }
}

/// The one thing a click on the HUD can do in the current state.
enum HUDAction {
    case fix, openPermission, openModelSettings, revert

    @MainActor
    static func of(_ pipeline: Pipeline) -> HUDAction? {
        switch pipeline.state {
        case .done where pipeline.report.isNews: return .revert
        case .done where pipeline.report.opensSystemSettings: return .openModelSettings
        case .done: return pipeline.mode == .dictate ? .fix : nil    // a command rewrites, it does not mishear
        case .notPasted(_, let noPermission):
            if noPermission { return .openPermission }
            return pipeline.mode == .dictate ? .fix : nil
        default: return nil
        }
    }
}

struct PulseIfListening: ViewModifier {
    let active: Bool
    @State private var on = false
    func body(content: Content) -> some View {
        content
            .opacity(active ? (on ? 0.35 : 1) : 1)
            .animation(active ? .easeInOut(duration: 0.7).repeatForever(autoreverses: true) : .default, value: on)
            .onAppear { on = true }
    }
}

/// The HUD is never the key window, so the first click has to count.
final class ClickThroughHostingView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Small floating, non-activating panel near the bottom of the screen the pointer is on.
@MainActor
final class HUDPanel {
    let panel: NSPanel
    private let hosting: ClickThroughHostingView<HUDView>
    private let pipeline: Pipeline
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init(pipeline: Pipeline, settings: Settings, onFix: @escaping () -> Void = {}, onOpenPermission: @escaping () -> Void = {}, onRevert: @escaping () -> Void = {}, onOpenModelSettings: @escaping () -> Void = {}) {
        self.pipeline = pipeline
        hosting = ClickThroughHostingView(rootView: HUDView(pipeline: pipeline, settings: settings, onFix: onFix, onOpenPermission: onOpenPermission, onRevert: onRevert, onOpenModelSettings: onOpenModelSettings))
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 60),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        // Size is set in show(); letting SwiftUI also resize the window fought with it.
        hosting.sizingOptions = [.intrinsicContentSize]
        Self.style(panel)
        panel.ignoresMouseEvents = true
        panel.contentView = hosting
        // Without this the HUD stayed on a display that was unplugged, i.e. it disappeared.
        observe(.default, NSApplication.didChangeScreenParametersNotification)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification)
    }

    deinit { for (center, o) in observers { center.removeObserver(o) } }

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

    /// Where the HUD and the edit panel sit: centred, 56 pt above the Dock.
    static func origin(for size: NSSize) -> NSPoint? {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens.first
        guard let f = screen?.visibleFrame else { return nil }
        return NSPoint(x: f.midX - size.width / 2, y: f.minY + 56)
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.panel.isVisible { self.show() } }
        }))
    }

    var isHovered: Bool { panel.isVisible && panel.frame.contains(NSEvent.mouseLocation) }

    func show() {
        panel.ignoresMouseEvents = HUDAction.of(pipeline) == nil
        let size = fit()
        if let origin = Self.origin(for: size) { panel.setFrameOrigin(origin) }
        let appearing = !panel.isVisible
        if appearing, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 1 }
        } else {
            panel.orderFrontRegardless()
        }
    }

    /// Text changed: keep the position, adjust the height.
    func relayout() {
        guard panel.isVisible else { return }
        let origin = panel.frame.origin
        _ = fit()
        panel.setFrameOrigin(origin)
    }

    @discardableResult
    private func fit() -> NSSize {
        hosting.layoutSubtreeIfNeeded()
        let fitting = hosting.fittingSize
        let size = NSSize(width: 380, height: max(fitting.height, 40))
        if panel.frame.size != size { panel.setContentSize(size) }
        return size
    }

    func hide() {
        panel.orderOut(nil)
        panel.alphaValue = 1
    }
}

/// VoiceOver does not follow windows that never take focus, so say it.
@MainActor
func announce(_ text: String) {
    NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
        .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
    ])
}
