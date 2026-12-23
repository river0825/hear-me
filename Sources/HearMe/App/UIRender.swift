import AppKit
import SwiftUI

/// Renders the HUD states and the settings window to PNG files without putting anything on screen.
/// Used for evidence on machines where screen capture is not permitted.
@MainActor
enum UIRender {
    static func render(to dir: URL, settings: Settings) throws -> [URL] {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var written: [URL] = []
        let pipeline = Pipeline(settings: settings)
        let samples: [(String, PipelineState, String, String)] = [
            ("hud-listening", .listening(mode: .dictate), "這次發版要做三件事第一更新登入頁第二", "修掉那個"),
            ("hud-command", .listening(mode: .command), "幫我翻成英文", ""),
            ("hud-polishing", .polishing, "這次發版要做三件事第一更新登入頁第二修掉那個那個閃退的問題第三寫 release notes", ""),
            ("hud-done", .done("這次發版要做三件事：\n1. 更新登入頁\n2. 修掉閃退的問題\n3. 寫 release notes"), "", ""),
            ("hud-notpasted", .notPasted("這個設定頁的介面很清楚，但是按鈕太小。", noPermission: false), "", ""),
            ("hud-nopermission", .notPasted("這個設定頁的介面很清楚，但是按鈕太小。", noPermission: true), "", ""),
            ("hud-remembered", .notice(HUDNotice(title: "記住了", detail: "已貼上的那句不會變。界麵 → 介面", seconds: 5)), "", ""),
            ("hud-remembered-copied", .notice(HUDNotice(title: "記住了，整句已複製", detail: "要換掉原本那句，先選取它再按 ⌘V。", seconds: 5)), "", ""),
            ("hud-nohistory", .notice(HUDNotice(ok: false, title: "還沒有聽寫記錄", detail: "按住 fn／🌐 鍵說一句話，再回來改。", seconds: 3)), "", ""),
            ("hud-error", .error("這台電腦沒有麥克風輸入裝置"), "", ""),
        ]
        for (name, state, final, volatile) in samples {
            pipeline.debugSet(state: state, finalText: final, volatileText: volatile)
            let view = NSHostingView(rootView: HUDView(pipeline: pipeline, settings: settings))
            written.append(try snapshot(view, to: dir.appendingPathComponent("\(name).png")))
        }
        let settingsView = NSHostingView(rootView: SettingsView(settings: settings))
        written.append(try snapshot(settingsView, to: dir.appendingPathComponent("settings.png")))
        let store = CorrectionStore(url: dir.appendingPathComponent("demo-corrections.json"))
        store.learn(wrong: "登入業", right: "登入頁")
        store.learn(wrong: "Irannote", right: "IronNote")
        let correctionView = NSHostingView(rootView: CorrectionView(store: store))
        written.append(try snapshot(correctionView, to: dir.appendingPathComponent("corrections.png")))
        let empty = CorrectionStore(url: dir.appendingPathComponent("none.json"))
        written.append(try snapshot(NSHostingView(rootView: CorrectionView(store: empty)), to: dir.appendingPathComponent("corrections-empty.png")))
        let old = "這個設定頁的界麵很清楚，但是按鈕太小。"
        for (name, new, needsPaste) in [
            ("fix-open", old, false), ("fix-edited", "這個設定頁的介面很清楚，但是按鈕太小。", false),
            ("fix-unpasted", "這個設定頁的介面很清楚，但是按鈕太小。", true), ("fix-deleted", "設定頁的界麵很清楚，但是按鈕太小。", false),
        ] {
            let fix = FixPanelController(store: empty)
            fix.load(old, origin: needsPaste ? .unpasted : .pasted)
            fix.textView.string = new
            fix.refresh()
            written.append(try snapshot(fix.panel.contentView!, to: dir.appendingPathComponent("\(name).png")))
        }
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("demo-corrections.json"))
        return written
    }

    private static func snapshot(_ view: NSView, to url: URL) throws -> URL {
        view.layoutSubtreeIfNeeded()
        var size = view.fittingSize
        if size.width < 1 || size.height < 1 { size = NSSize(width: 620, height: 720) }
        view.frame = NSRect(origin: .zero, size: size)
        // A window gives the view a backing store and the system appearance; it is never ordered front.
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw NSError(domain: "HearMe", code: 2, userInfo: [NSLocalizedDescriptionKey: "no bitmap rep"])
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "HearMe", code: 3, userInfo: [NSLocalizedDescriptionKey: "png encode failed"])
        }
        try png.write(to: url)
        return url
    }
}
