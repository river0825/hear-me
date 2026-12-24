import AppKit
import ApplicationServices

/// Finds out where the user is typing, so the HUD can stay clear of it.
/// Reads positions only: never the text of the field, and nothing of it goes into a log.
struct CaretLocator: Sendable {
    struct Reading: Sendable, Equatable {
        var element: NSRect?
        var caret: NSRect?
        var window: NSRect?
        /// Right edge of the front app's menus.
        var menusEnd: CGFloat?
        var avoid: NSRect? { HUDPlacement.avoidZone(element: element, caret: caret) }
    }

    private let pid: pid_t
    private let mainHeight: CGFloat
    private let screens: [NSRect]

    /// nil when Hear Me itself is in front, or without the Accessibility permission.
    @MainActor init?() {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(),
              Permissions.accessibilityTrusted(prompt: false), let main = NSScreen.screens.first else { return nil }
        (pid, mainHeight, screens) = (app.processIdentifier, main.frame.maxY, NSScreen.screens.map(\.frame))
    }

    /// A slow app must not hold up the HUD: 0.15 s in all, then go on without knowing.
    @MainActor static func read() async -> Reading {
        guard let locator = CaretLocator() else { return Reading() }
        return await withTimeout(0.15) { locator.now(until: Date().addingTimeInterval(0.15)) } ?? Reading()
    }

    /// For a window that is about to take the keyboard: it has to be known before that.
    @MainActor static func readNow() -> Reading { CaretLocator()?.now(until: Date().addingTimeInterval(0.15)) ?? Reading() }

    private func now(until deadline: Date) -> Reading {
        var out = Reading()
        let app = AXUIElementCreateApplication(pid)
        func get(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
            guard Date() < deadline else { return nil }
            AXUIElementSetMessagingTimeout(e, 0.1)
            var v: CFTypeRef?
            return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
        }
        func element(_ e: AXUIElement, _ name: String) -> AXUIElement? {
            get(e, name).flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
        }
        func rect(_ e: AXUIElement) -> NSRect? {
            var p = CGPoint.zero, s = CGSize.zero
            guard let pv = get(e, kAXPositionAttribute), let sv = get(e, kAXSizeAttribute),
                  CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID(),
                  AXValueGetValue(pv as! AXValue, .cgPoint, &p), AXValueGetValue(sv as! AXValue, .cgSize, &s) else { return nil }
            return usable(CGRect(origin: p, size: s))
        }
        if let window = element(app, kAXFocusedWindowAttribute) { out.window = rect(window) }
        if let field = element(app, kAXFocusedUIElementAttribute) {
            out.element = rect(field)
            // A browser reports the caret of a page that is scrolled away; it has to be inside its window.
            if let c = caret(field, get), c.height <= 200, out.window.map({ $0.insetBy(dx: -2, dy: -2).intersects(c) }) ?? true { out.caret = c }
            // The whole window or page is "focused": that says nothing about where the caret is.
            if out.caret == nil, let e = out.element, e.height > 200 { out.element = nil }
        }
        if let bar = element(app, kAXMenuBarAttribute), let items = get(bar, kAXChildrenAttribute) as? [AXUIElement], let last = items.last {
            out.menusEnd = rect(last)?.maxX
        }
        return out
    }

    private func caret(_ field: AXUIElement, _ get: (AXUIElement, String) -> CFTypeRef?) -> NSRect? {
        guard let v = get(field, kAXSelectedTextRangeAttribute), CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(v as! AXValue, .cfRange, &range), range.location >= 0 else { return nil }
        func bounds(_ r: CFRange) -> NSRect? {
            var r = r, out: CFTypeRef?, box = CGRect.zero
            guard let arg = AXValueCreate(.cfRange, &r),
                  AXUIElementCopyParameterizedAttributeValue(field, kAXBoundsForRangeParameterizedAttribute as CFString, arg, &out) == .success,
                  let out, CFGetTypeID(out) == AXValueGetTypeID(), AXValueGetValue(out as! AXValue, .cgRect, &box) else { return nil }
            return usable(box)
        }
        // The end of the selection is where typing goes on; many apps have no box for an empty range.
        let end = range.location + range.length
        return bounds(CFRange(location: end, length: 0)) ?? (end > 0 ? bounds(CFRange(location: end - 1, length: 1)) : nil)
    }

    private func usable(_ r: CGRect) -> NSRect? {
        guard [r.minX, r.minY, r.width, r.height].allSatisfy(\.isFinite), r.height > 0, r.width >= 0 else { return nil }
        let c = HUDPlacement.cocoa(CGRect(x: r.minX, y: r.minY, width: max(r.width, 1), height: r.height), mainHeight: mainHeight)
        return screens.contains { $0.intersects(c) } ? c : nil
    }
}

/// What the window server says about the menu bar. Positions only, so no screen recording permission is needed.
enum MenuBarProbe {
    struct Item { var layer: Int, owner: String, pid: pid_t, bounds: CGRect }

    static func items() -> [Item]? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return nil }
        return list.compactMap { w in
            guard let layer = w[kCGWindowLayer as String] as? Int, layer == 24 || layer == 25,
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
            return Item(layer: layer, owner: w[kCGWindowOwnerName as String] as? String ?? "", pid: w[kCGWindowOwnerPID as String] as? pid_t ?? 0, bounds: r)
        }
    }

    /// `screen` in the window server's coordinates (origin top left of the main display).
    static func isShown(_ items: [Item]?, on screen: CGRect) -> Bool {
        guard let items else { return true }
        return items.contains { $0.layer == 24 && $0.owner == "Window Server" && abs($0.bounds.width - screen.width) < 2
            && abs($0.bounds.minX - screen.minX) < 2 && abs($0.bounds.minY - screen.minY) < 2 }
    }

    static func itemsStart(_ items: [Item]?, on screen: CGRect, barHeight: CGFloat, excluding pid: pid_t = getpid()) -> CGFloat? {
        items?.filter { $0.layer == 25 && $0.pid != pid && $0.bounds.width > 1 && $0.bounds.width < 400 && $0.bounds.height <= barHeight + 6
            && screen.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY)) && $0.bounds.minY < screen.minY + barHeight }.map(\.bounds.minX).min()
    }
}
