import Foundation

/// What the placement needs to know about a display. Cocoa coordinates (origin bottom left).
struct ScreenMetrics: Equatable {
    var frame: NSRect
    var visibleFrame: NSRect
    /// `NSScreen.safeAreaInsets.top`: the notch's height, 0 without one.
    var safeTop: CGFloat = 0
    var leftWidth: CGFloat?
    var rightWidth: CGFloat?
    /// False in a full-screen app or while the menu bar hides itself.
    var menuBarShown = true
    var scale: CGFloat = 2

    /// The notch, as macOS reports it; never a list of models.
    var notch: (minX: CGFloat, width: CGFloat)? {
        guard safeTop > 0, let l = leftWidth, let r = rightWidth, l > 0, r > 0 else { return nil }
        let width = frame.width - l - r
        return width > 40 && width < 400 ? (frame.minX + l, width) : nil
    }

    /// How far the lower edge of the menu bar is from the top of the screen.
    var barHeight: CGFloat {
        let menu = menuBarShown ? max(0, frame.maxY - visibleFrame.maxY) : 0
        return notch == nil ? menu : max(safeTop, menu)
    }
}

/// The free part of the menu bar between the front app's menus and the status items; nil: not readable.
struct MenuBarSpace: Equatable {
    var menusEnd: CGFloat?
    var itemsStart: CGFloat?
    func isCrowded(_ r: NSRect) -> Bool {
        (menusEnd.map { $0 > r.minX - 8 } ?? false) || (itemsStart.map { $0 < r.maxX + 8 } ?? false)
    }
}

/// Where the HUD goes: at the notch or under the menu bar, and never over the line being typed in.
/// Pure arithmetic, so every case has a unit test (this Mac has no notch).
struct HUDPlacement: Equatable {
    /// `list`: a wide strip with lines under it, so that its buttons are where they always are.
    enum Form: Equatable { case collapsed(lines: Int), strip(wide: Bool), list(height: CGFloat), card(height: CGFloat) }
    enum Look { case notch, flat }
    enum Layout {
        case card
        /// Icons beside the notch, text under it.
        case aroundNotch
        /// Only the icons beside the notch: the line under it would cover the caret.
        case besideNotch
        /// One capsule or row with everything in it.
        case row
    }

    var look: Look
    var layout: Layout
    var frame: NSRect
    /// Notch only: the black piece that joins the card to the notch. It never takes the mouse.
    var neck: NSRect?
    /// Text lines that fit in a collapsed HUD.
    var lines = 1
    var notchWidth: CGFloat = 0
    var safeTop: CGFloat = 0
    var barHeight: CGFloat = 0

    static let side: CGFloat = 44, line: CGFloat = 28, secondLine: CGFloat = 16, gap: CGFloat = 6, margin: CGFloat = 8
    static let cardWidth: CGFloat = 380, stripSize = NSSize(width: 320, height: 40), maxCard: CGFloat = 240
    /// With two buttons. The longest title here is "已換成 AI 提示": a translated text gets a card.
    static let wideStrip = NSSize(width: 400, height: 40)

    static func make(_ form: Form, on s: ScreenMetrics, avoid: NSRect? = nil, menuBar: MenuBarSpace = .init()) -> HUDPlacement {
        var p: HUDPlacement
        switch form {
        case .collapsed(let lines): p = collapsed(lines, s, avoid, menuBar)
        case .strip(let wide): p = expanded(wide ? wideStrip : stripSize, s, avoid)
        case .list(let height): p = expanded(NSSize(width: wideStrip.width, height: min(maxCard, height)), s, avoid)
        case .card(let height): p = expanded(NSSize(width: cardWidth, height: min(maxCard, height)), s, avoid)
        }
        (p.notchWidth, p.safeTop, p.barHeight) = (s.notch?.width ?? 0, s.safeTop, s.barHeight)
        p.frame = p.frame.aligned(s.scale)
        p.neck = p.neck?.aligned(s.scale)
        return p
    }

    private static func hits(_ r: NSRect, _ avoid: NSRect?) -> Bool { avoid.map { $0.intersects(r) } ?? false }

    private static func collapsed(_ lines: Int, _ s: ScreenMetrics, _ avoid: NSRect?, _ menuBar: MenuBarSpace) -> HUDPlacement {
        let top = s.frame.maxY, bar = s.barHeight, extra = lines > 1 ? secondLine : 0
        if let notch = s.notch {
            let x = notch.minX - side, width = notch.width + side * 2
            let caption = NSRect(x: x, y: top - bar - line - extra, width: width, height: line + extra)
            let sides = NSRect(x: x, y: top - s.safeTop, width: width, height: s.safeTop)
            if hits(caption, avoid) { return HUDPlacement(look: .notch, layout: .besideNotch, frame: sides) }
            if s.menuBarShown, menuBar.isCrowded(sides) {
                return HUDPlacement(look: .notch, layout: .row, frame: caption, neck: neck(notch, s), lines: lines)
            }
            return HUDPlacement(look: .notch, layout: .aroundNotch, frame: caption.union(NSRect(x: x, y: top - bar, width: width, height: bar)), lines: lines)
        }
        let width: CGFloat = 300, x = s.frame.midX - width / 2
        let below = NSRect(x: x, y: top - bar - gap - 26 - (lines > 1 ? 20 : 0), width: width, height: 26 + (lines > 1 ? 20 : 0))
        guard bar >= 22 else {
            return hits(below, avoid) ? bottom(NSSize(width: width, height: 26), s, .row)
                                      : HUDPlacement(look: .flat, layout: .row, frame: below, lines: lines)
        }
        let h = min(bar - 4, 26)
        let inside = NSRect(x: x, y: top - (bar + h) / 2, width: width, height: h)
        if (lines > 1 || menuBar.isCrowded(inside)), !hits(below, avoid) {
            return HUDPlacement(look: .flat, layout: .row, frame: below, lines: lines)
        }
        return HUDPlacement(look: .flat, layout: .row, frame: inside)
    }

    private static func expanded(_ size: NSSize, _ s: ScreenMetrics, _ avoid: NSRect?) -> HUDPlacement {
        let notch = s.notch
        let centre = notch.map { $0.minX + $0.width / 2 } ?? s.frame.midX
        let x = min(max(centre - size.width / 2, s.frame.minX + margin), s.frame.maxX - margin - size.width)
        let r = NSRect(x: x, y: s.frame.maxY - s.barHeight - (notch == nil ? gap : 0) - size.height, width: size.width, height: size.height)
        if hits(r, avoid) { return bottom(size, s, .card) }
        return HUDPlacement(look: notch == nil ? .flat : .notch, layout: .card, frame: r, neck: notch.map { neck($0, s) })
    }

    private static func neck(_ notch: (minX: CGFloat, width: CGFloat), _ s: ScreenMetrics) -> NSRect {
        NSRect(x: notch.minX, y: s.frame.maxY - s.barHeight, width: notch.width, height: s.barHeight)
    }

    private static func bottom(_ size: NSSize, _ s: ScreenMetrics, _ layout: Layout) -> HUDPlacement {
        HUDPlacement(look: .flat, layout: layout,
                     frame: NSRect(x: s.visibleFrame.midX - size.width / 2, y: s.visibleFrame.minY + 16, width: size.width, height: size.height))
    }

    // MARK: what must stay visible

    /// `element`: the focused field; `caret`: the insertion point. nil: unknown, nothing to keep clear.
    static func avoidZone(element: NSRect?, caret: NSRect?) -> NSRect? {
        if let e = element, e.height <= 60 { return e.insetBy(dx: -12, dy: -12) }
        if let c = caret {
            let row = element ?? c.insetBy(dx: -48, dy: 0)
            return NSRect(x: row.minX, y: c.minY - 48, width: row.width, height: c.height + 96)
        }
        if let e = element, e.height <= 200 { return e.insetBy(dx: -12, dy: -12) }
        return nil
    }

    /// Accessibility puts the origin at the top left of the main display.
    static func cocoa(_ r: CGRect, mainHeight: CGFloat) -> NSRect {
        NSRect(x: r.minX, y: mainHeight - r.minY - r.height, width: r.width, height: r.height)
    }

    /// The answer and 改上一句 windows: centred, 56 pt above the Dock, or above the caret when they would cover it.
    static func panelOrigin(size: NSSize, room: CGFloat, visible v: NSRect, avoid: NSRect?) -> NSPoint {
        let home = NSPoint(x: v.midX - size.width / 2, y: v.minY + 56)
        guard let avoid, hits(NSRect(origin: home, size: NSSize(width: size.width, height: max(size.height, room))), avoid),
              v.maxY - (avoid.maxY + 12) >= max(size.height, 360) else { return home }
        return NSPoint(x: home.x, y: avoid.maxY + 12)
    }
}

private extension NSRect {
    func aligned(_ scale: CGFloat) -> NSRect {
        func r(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }
        return NSRect(x: r(minX), y: r(minY), width: r(width), height: r(height))
    }
}
