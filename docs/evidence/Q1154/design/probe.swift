// Read-only probe for the HUD design (Q1154). Prints geometry only: no window titles, no text.
// Run: swift docs/evidence/Q1154/design/probe.swift
import AppKit
import ApplicationServices

for s in NSScreen.screens {
    print("screen frame=\(s.frame) visible=\(s.visibleFrame) safeTop=\(s.safeAreaInsets.top) left=\(String(describing: s.auxiliaryTopLeftArea)) right=\(String(describing: s.auxiliaryTopRightArea)) bar=\(s.frame.maxY - s.visibleFrame.maxY)")
}
print("statusBar thickness=\(NSStatusBar.system.thickness) axTrusted=\(AXIsProcessTrusted()) levels: menu=\(NSWindow.Level.mainMenu.rawValue) status=\(NSWindow.Level.statusBar.rawValue)")

let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
for w in list {
    let layer = w[kCGWindowLayer as String] as? Int ?? 0
    guard (20...30).contains(layer), let b = w[kCGWindowBounds as String] as? [String: Any] else { continue }
    print("layer=\(layer) owner=\(w[kCGWindowOwnerName as String] ?? "-") x=\(b["X"]!) y=\(b["Y"]!) w=\(b["Width"]!) h=\(b["Height"]!)")
}

func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    let r = AXUIElementCopyAttributeValue(e, name as CFString, &v)
    if r != .success { print("  \(name): AXError \(r.rawValue)") }
    return r == .success ? v : nil
}
func rect(_ e: AXUIElement) -> CGRect? {
    var p = CGPoint.zero, z = CGSize.zero
    guard let a = attr(e, kAXPositionAttribute), let b = attr(e, kAXSizeAttribute) else { return nil }
    AXValueGetValue(a as! AXValue, .cgPoint, &p)
    AXValueGetValue(b as! AXValue, .cgSize, &z)
    return CGRect(origin: p, size: z)
}
if let app = NSWorkspace.shared.frontmostApplication {
    print("front=\(app.bundleIdentifier ?? "-")")
    let e = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(e, 0.1)
    let t0 = Date()
    if let bar = attr(e, kAXMenuBarAttribute), let kids = attr(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement], let last = kids.last {
        print("menus=\(kids.count) last menu rect=\(String(describing: rect(last))) ms=\(Int(Date().timeIntervalSince(t0) * 1000))")
    }
    let t1 = Date()
    if let f = attr(e, kAXFocusedUIElementAttribute) {
        let el = f as! AXUIElement
        print("focused role=\(attr(el, kAXRoleAttribute) as? String ?? "-") rect=\(String(describing: rect(el)))")
        if let r = attr(el, kAXSelectedTextRangeAttribute) {
            var out: CFTypeRef?
            let err = AXUIElementCopyParameterizedAttributeValue(el, kAXBoundsForRangeParameterizedAttribute as CFString, r, &out)
            var c = CGRect.zero
            if err == .success, let out { AXValueGetValue(out as! AXValue, .cgRect, &c) }
            print("caret err=\(err.rawValue) rect=\(c)")
        }
        print("ms=\(Int(Date().timeIntervalSince(t1) * 1000))")
    }
}
