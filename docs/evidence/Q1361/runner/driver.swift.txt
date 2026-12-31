// Drives a released HearMe.app from outside, on a throw-away CI desktop: real global keys, a real mouse, another app in front.
import AppKit
import ApplicationServices
import Carbon.HIToolbox

setvbuf(stdout, nil, _IONBF, 0)
let out = CommandLine.arguments[1]
let home = CommandLine.arguments[2]
func say(_ s: String) { print(String(format: "%7.2f ", ProcessInfo.processInfo.systemUptime) + s) }
func pause(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
func until(_ s: Double, _ f: () -> Bool) -> Bool { let e = Date().addingTimeInterval(s); while Date() < e { if f() { return true }; pause(0.03) }; return f() }
@discardableResult func sh(_ c: String) -> String {
    let p = Process(), pipe = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/bash"); p.arguments = ["-c", c]
    p.standardOutput = pipe; p.standardError = pipe; try? p.run()
    let d = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}
let src = CGEventSource(stateID: .hidSystemState)
func key(_ k: Int, _ f: CGEventFlags = []) {
    for d in [true, false] { let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(k), keyDown: d)!; e.flags = f; e.post(tap: .cghidEventTap); pause(0.03) }
    pause(0.1)
}
func type(_ s: String) {
    for c in s { for d in [true, false] {
        let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: d)!; e.flags = []
        let u = Array(String(c).utf16); e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u); e.post(tap: .cghidEventTap); pause(0.01) } }
    pause(0.2)
}
func click(_ p: CGPoint) {
    CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)!.post(tap: .cghidEventTap); pause(0.2)
    for t in [CGEventType.leftMouseDown, .leftMouseUp] { CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!.post(tap: .cghidEventTap); pause(0.06) }
    pause(0.15)
}
let fixKeys: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand]
var pid: pid_t = 0
func front() -> String { sh("lsappinfo info -only bundleid $(lsappinfo front)").replacingOccurrences(of: "\"", with: "") }
func attr(_ e: AXUIElement, _ n: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
func kids(_ e: AXUIElement) -> [AXUIElement] { attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
func all(_ e: AXUIElement, _ depth: Int = 0) -> [AXUIElement] { depth > 9 ? [] : [e] + kids(e).flatMap { all($0, depth + 1) } }
func text(_ e: AXUIElement, _ n: String) -> String { attr(e, n) as? String ?? "" }
func rect(_ e: AXUIElement) -> CGRect {
    var p = CGPoint.zero, s = CGSize.zero
    if let v = attr(e, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
    if let v = attr(e, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &s) }
    return CGRect(origin: p, size: s)
}
/// Independent of Accessibility: what the window server shows of the app.
func windows() -> [(CGRect, Int)] {
    (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap {
        guard $0[kCGWindowOwnerPID as String] as? pid_t == pid, let b = $0[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
        return (r, $0[kCGWindowLayer as String] as? Int ?? -1)
    }
}
func panelShown() -> Bool { windows().contains { $0.0.width == 480 } }
func panelText() -> String? {
    for w in kids(AXUIElementCreateApplication(pid)) { if let t = all(w).first(where: { text($0, kAXRoleAttribute) == "AXTextArea" }) { return text(t, kAXValueAttribute) } }
    return nil
}
func shot(_ n: String) { sh("screencapture -x '\(out)/\(n).png'; sips -Z 1000 '\(out)/\(n).png' >/dev/null") }
func result(_ n: String, _ ok: Bool, _ more: String = "") { say("\(ok ? "PASS" : "FAIL") \(n) \(more)") }

let sentence = "這個設定頁的界麵很清楚，但是按鈕太小。", better = "這個設定頁的介面很清楚，但是按鈕太小。"
let data = home + "/Library/Application Support/HearMe"
func seed(_ s: String = sentence) {
    sh("mkdir -p '\(data)'")
    let f = ISO8601DateFormatter()
    let line = "{\"id\":\"\(UUID().uuidString)\",\"date\":\"\(f.string(from: Date()))\",\"mode\":\"dictate\",\"tone\":\"general\",\"raw\":\"\(s)\",\"output\":\"\(s)\",\"audioSeconds\":1,\"transcribeSeconds\":0,\"polishSeconds\":0}\n"
    try? line.write(toFile: data + "/history.jsonl", atomically: true, encoding: .utf8)
    // The store is only read at launch; the file is cleared so that what is written next is ours.
}
func learned() -> String { (try? String(contentsOfFile: data + "/corrections.json", encoding: .utf8)) ?? "-" }
/// Read through Accessibility: osascript would bring up a permission prompt.
func document() -> String {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").first else { return "no TextEdit" }
    for w in kids(AXUIElementCreateApplication(app.processIdentifier)) { if let t = all(w).first(where: { text($0, kAXRoleAttribute) == "AXTextArea" }) { return text(t, kAXValueAttribute) } }
    return "no document"
}

func use(_ name: String, _ open: () -> Void, afterwards: () -> String?) {
    seed()
    let before = front()
    open()
    let shown = until(2, panelShown)
    pause(1.2)
    let stays = panelShown()
    shot(name + "-open")
    result("\(name): panel opens", shown, "windows=\(windows().map { "\(Int($0.0.width))x\(Int($0.0.height))@\($0.1)" })")
    result("\(name): panel is still there after 1.2 s", stays, "front before=\(before) now=\(front())")
    guard stays else { return }
    result("\(name): shows the sentence", panelText() != nil && panelText() != "", "text=\(panelText() ?? "nil")")
    key(kVK_ANSI_A, .maskCommand); type(better); pause(0.5)
    result("\(name): typing goes into the panel", panelText() == better, "text=\(panelText() ?? "nil") front=\(front())")
    shot(name + "-typed")
    key(kVK_Return)
    result("\(name): Enter remembers and closes", until(2) { !panelShown() } && learned().contains("介面"), "learned=\(learned().filter { !$0.isWhitespace })")
    pause(0.8)
    shot(name + "-after")
    result("\(name): same app in front afterwards", front() == before, front())
    if let t = afterwards() { result("\(name): typing goes back to the app", t == "zq", "document=\(t.suffix(40))") }
    if panelShown() { key(kVK_Escape); pause(0.5) }
}
func statusItem() -> AXUIElement? {
    guard let bar = attr(AXUIElementCreateApplication(pid), "AXExtrasMenuBar") else { return nil }
    return kids(bar as! AXUIElement).first
}

func menu(_ title: String) {
    guard let item = statusItem() else { return result("status item found", false) }
    let r = rect(item); say("status item at \(r)")
    click(CGPoint(x: r.midX, y: r.midY)); pause(0.8); shot("menu-open")
    guard let entry = all(item).first(where: { text($0, kAXTitleAttribute).hasPrefix(title) }) else { result("menu entry \(title)", false); key(kVK_Escape); return }
    let e = rect(entry); click(CGPoint(x: e.midX, y: e.midY))
}

say("driver trusted=\(AXIsProcessTrusted()) screens=\(NSScreen.screens.map { "\($0.frame) safeTop=\($0.safeAreaInsets.top)" })")
pid = pid_t(sh("pgrep -x HearMe | head -1")) ?? 0
say("HearMe pid=\(pid) log: \(sh("grep launched ~/Library/Logs/HearMe.log '\(home)'/Library/Logs/HearMe.log 2>/dev/null | tail -1"))")
sh("echo 'start ' > /tmp/probe.txt; open -a TextEdit /tmp/probe.txt"); pause(3)
func q() -> Int { document().filter { $0 == "q" }.count }
let zq = { () -> String? in let n = q(); type("zq"); pause(0.5); return q() == n + 1 ? "zq" : "not typed: \(document())" }


let part = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "menu"
func events() -> String { sh("tail -3 ~/Library/Logs/HearMe-events.log | tr '\\n' '|'") }
/// Every change of the app's windows for a while: a panel that comes and goes must not be missed.
func watch(_ seconds: Double) -> String {
    var seen: [String] = [], last = "?"; let start = Date()
    while Date().timeIntervalSince(start) < seconds {
        let now = windows().filter { $0.0.width > 100 }.map { "\(Int($0.0.width))x\(Int($0.0.height))@\($0.1)" }.joined(separator: ",")
        if now != last { seen.append(String(format: "%.3f[%@]", Date().timeIntervalSince(start), now)); last = now }
        RunLoop.current.run(until: Date().addingTimeInterval(0.004))
    }
    return seen.joined(separator: " ")
}
func post(_ t: CGEventType, _ p: CGPoint) { CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!.post(tap: .cghidEventTap) }
func pick(_ title: String, _ shotName: String) -> Bool {
    guard let item = statusItem() else { say("no status item"); return false }
    let r = rect(item); click(CGPoint(x: r.midX, y: r.midY)); pause(0.8)
    guard let entry = all(item).first(where: { text($0, kAXTitleAttribute).hasPrefix(title) }) else { say("no entry \(title)"); return false }
    let e = rect(entry), p = CGPoint(x: e.minX + 60, y: e.midY)
    say("entry \(title) at \(e) enabled=\(attr(entry, kAXEnabledAttribute) as? Bool ?? false)")
    for i in 0...10 { post(.mouseMoved, CGPoint(x: r.midX + (p.x - r.midX) * Double(i) / 10, y: r.midY + (p.y - r.midY) * Double(i) / 10)); pause(0.03) }
    pause(0.4); shot(shotName)
    post(.leftMouseDown, p); pause(0.05); post(.leftMouseUp, p)
    return true
}
if part == "menu" {
    _ = pick("已記住的更正", "control"); say("CONTROL windows: \(watch(2.5))"); shot("control-after")
    key(kVK_ANSI_W, .maskCommand); pause(0.5)
    sh("open -a TextEdit /tmp/probe.txt"); pause(1.5)
    for round in 1...3 {
        seed(); say("events before: \(events())")
        guard pick("改上一句", "menu-\(round)") else { continue }
        let w = watch(2.5); shot("menu-\(round)-after")
        result("menu round \(round): panel stays", panelShown(), "windows: \(w)"); say("events after: \(events())")
        if panelShown() { let v = panelText() ?? "nil"; type("X"); result("menu round \(round): typing goes in", panelText() != v, panelText() ?? "nil"); key(kVK_ANSI_Z, .maskCommand); key(kVK_Delete); key(kVK_Escape); pause(0.6); if panelShown() { key(kVK_Escape); pause(0.6) } }
    }
}
if part == "hud" {
    for (name, app) in [("textedit", "TextEdit /tmp/probe.txt"), ("terminal", "Terminal")] {
        sh("open -a \(app)"); pause(3)
        for round in 1...3 {
            seed(); sh("touch /tmp/hearme-probe-done"); pause(1.5)
            say("\(name) \(round) HUD windows: \(windows().map { "\($0.0)@\($0.1)" })"); shot("hud-\(name)-\(round)")
            let mine = kids(AXUIElementCreateApplication(pid)).flatMap { all($0) }
            guard let b = mine.first(where: { ["改這句"].contains(text($0, kAXTitleAttribute)) || text($0, kAXDescriptionAttribute) == "改這句" }) else { result("\(name) \(round): HUD has 改這句", false, "\(mine.count) elements"); continue }
            let r = rect(b); say("改這句 at \(r)"); let p = CGPoint(x: r.midX, y: r.midY)
            post(.mouseMoved, p); pause(0.2); post(.leftMouseDown, p); pause(0.05); post(.leftMouseUp, p)
            let w = watch(2); shot("hud-\(name)-\(round)-after")
            result("\(name) \(round): click on 改這句 opens a panel that stays", panelShown(), "windows: \(w) events: \(events())")
            if panelShown() { key(kVK_ANSI_A, .maskCommand); type(better); result("\(name) \(round): typing goes in", panelText() == better, panelText() ?? "nil"); key(kVK_Return); pause(0.8); result("\(name) \(round): Enter closes", !panelShown(), learned().contains("介面") ? "learned" : "not learned") }
        }
    }
}

func button(_ names: [String]) -> CGRect? {
    kids(AXUIElementCreateApplication(pid)).flatMap { all($0) }.first(where: { e in names.contains(text(e, kAXTitleAttribute)) || names.contains(text(e, kAXDescriptionAttribute)) }).map(rect)
}
func deliver(_ kind: String) -> Bool {
    try? kind.write(toFile: "/tmp/hearme-probe-done", atomically: true, encoding: .utf8)
    return until(4) { windows().contains { $0.0.width >= 320 && $0.0.width <= 400 } }
}
func press(_ r: CGRect) { let p = CGPoint(x: r.midX, y: r.midY); post(.mouseMoved, p); pause(0.25); post(.leftMouseDown, p); pause(0.05); post(.leftMouseUp, p) }
func edit(_ n: String) {
    let start = panelText()
    key(kVK_ANSI_A, .maskCommand); type(better); let ok = panelText() == better
    result("\(n): typing goes in", ok, "start=\(start ?? "nil") now=\(panelText() ?? "nil")")
    key(kVK_Return); pause(0.8); result("\(n): Enter closes", !panelShown(), "learned=\(learned().contains("介面")) front=\(front().suffix(24))")
}
if part == "real" {
    for (name, app) in [("textedit", "TextEdit /tmp/probe.txt"), ("terminal", "Terminal")] {
        sh("open -a \(app)"); pause(4)
        for kind in ["plain", "plain-again", "wait-5s", "typed-first", "double-click", "changed", "failed", "shortcut"] {
            let n = "\(name) \(kind)"
            let shown = deliver(kind); pause(0.7); shot("real-\(name)-\(kind)")
            result("\(n): HUD shown", shown, "document=\(name == "textedit" ? String(document().prefix(60)).replacingOccurrences(of: "\n", with: "/") : "-")")
            if kind == "wait-5s" { pause(5) }
            if kind == "typed-first" { type("a"); pause(0.8); say("\(n): after typing, button there=\(button(["改這句"]) != nil)") }
            var how = "button"
            if kind != "shortcut", let r = button(["改這句"]) { press(r); if kind == "double-click" { pause(0.08); post(.leftMouseDown, CGPoint(x: r.midX, y: r.midY)); post(.leftMouseUp, CGPoint(x: r.midX, y: r.midY)) } }
            else { how = "shortcut, no 改這句 button"; key(kVK_ANSI_E, fixKeys) }
            let w = watch(2); shot("real-\(name)-\(kind)-after")
            result("\(n): panel opens and stays (\(how))", panelShown(), "windows: \(w)")
            if panelShown() { edit(n) }
            pause(0.8)
        }
    }
}
if part == "double" {
    sh("open -a TextEdit /tmp/probe.txt"); pause(3)
    for gap in [0.0, 0.08, 0.15, 0.25, 0.4, 0.6] {      // 0: one click, for comparison
        if panelShown() { key(kVK_Escape); pause(0.6); if panelShown() { say("panel still open"); } }
        guard deliver("plain") else { result("gap \(gap): HUD shown", false); continue }
        pause(1)
        guard let r = button(["改這句"]) else { result("gap \(gap): button", false); continue }
        let p = CGPoint(x: r.midX, y: r.midY)
        press(r)
        if gap > 0 { pause(gap)
            for t in [CGEventType.leftMouseDown, .leftMouseUp] { let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!; e.setIntegerValueField(.mouseEventClickState, value: 2); e.post(tap: .cghidEventTap); pause(0.03) } }
        let w = watch(2); shot("double-\(gap)")
        result("double-click gap \(gap): panel stays", panelShown(), "windows: \(w)")
        if panelShown() {
            key(kVK_ANSI_A, .maskCommand); type(better)
            result("double-click gap \(gap): typing goes in", panelText() == better, panelText() ?? "nil")
            key(kVK_Escape); pause(0.6)
        }
    }
}
if part == "double" {
    if deliver("plain") { pause(1); if let r = button(["改這句"]) { press(r); pause(2); let there = panelShown(); press(r); pause(1); result("a click elsewhere 2 s later closes the untouched panel", there && !panelShown()) } }
}
if part == "zhuyin" {
// The real 注音 input method.
sh("open -a TextEdit /tmp/probe.txt"); pause(2)
let sources = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
func id(_ s: TISInputSource) -> String { TISGetInputSourceProperty(s, kTISPropertyInputSourceID).map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String } ?? "" }
let tcim = sources.filter { id($0).hasPrefix("com.apple.inputmethod.TCIM") }
say("TCIM sources: \(tcim.map(id))")
tcim.filter { id($0) == "com.apple.inputmethod.TCIM" || id($0).hasSuffix(".Zhuyin") }.forEach { say("enable \(id($0)) \(TISEnableInputSource($0))") }
if let z = tcim.first(where: { id($0).hasSuffix(".Zhuyin") }) { say("select \(TISSelectInputSource(z))") }
pause(1.5)
func current() -> String { id(TISCopyCurrentKeyboardInputSource().takeRetainedValue()) }
let before8 = document(); for k in [kVK_ANSI_R, kVK_ANSI_U, kVK_ANSI_Comma, kVK_ANSI_4] { key(k) }; pause(0.6); shot("8-control")
say("CONTROL in TextEdit: source=\(current()) before=\(before8) after=\(document())"); key(kVK_Return); pause(0.4)
seed(); key(kVK_ANSI_E, fixKeys); pause(1)
result("8-zhuyin: panel survives the switch of input method", panelShown())
key(kVK_ANSI_A, .maskCommand)
// ㄐㄧㄝˋ ㄇㄧㄢˋ = r u , 4  a u 0 4
for k in [kVK_ANSI_R, kVK_ANSI_U, kVK_ANSI_Comma, kVK_ANSI_4, kVK_ANSI_A, kVK_ANSI_U, kVK_ANSI_0, kVK_ANSI_4] { key(k) }
pause(0.8); shot("8-zhuyin-composing"); say("composing: text=\(panelText() ?? "nil")")
key(kVK_Return); pause(0.6)
result("8-zhuyin: Enter while composing keeps the panel", panelShown(), "text=\(panelText() ?? "nil")"); shot("8-zhuyin-committed")
for round in 1...3 {
    if !panelShown() { seed(); key(kVK_ANSI_E, fixKeys); pause(1) }
    key(kVK_RightArrow, .maskCommand)
    for k in [kVK_ANSI_R, kVK_ANSI_U, kVK_ANSI_Comma, kVK_ANSI_4] { key(k) }
    if round == 1 { key(kVK_Return); pause(0.4) }     // one word committed: an edit to lose
    for k in (round == 3 ? [kVK_ANSI_R, kVK_ANSI_U, kVK_ANSI_Comma, kVK_ANSI_4] : [kVK_ANSI_R, kVK_ANSI_U]) { key(k) }
    pause(0.4); let there = panelText() ?? "nil"; shot("8-esc-\(round)-before")
    key(kVK_Escape); let w = watch(1); shot("8-esc-\(round)-after")
    result("8-zhuyin \(round): Esc while composing keeps the panel", panelShown(), "before=\(there) after=\(panelText() ?? "nil") windows: \(w)")
}
if panelShown() { key(kVK_Escape); pause(0.5); key(kVK_Escape); pause(0.5) }
result("8-zhuyin: Esc afterwards closes it", !panelShown())
if let us = sources.first(where: { id($0) == "com.apple.keylayout.US" || id($0) == "com.apple.keylayout.ABC" }) { TISSelectInputSource(us) }

}
