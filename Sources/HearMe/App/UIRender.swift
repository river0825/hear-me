import AppKit
import SwiftUI

/// Renders the HUD states and the settings window to PNG files without putting anything on screen.
/// Used for evidence on machines where screen capture is not permitted.
@MainActor
enum UIRender {
    static func render(to dir: URL, settings: Settings, notch: Bool = false) throws -> [URL] {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var written: [URL] = []
        let pipeline = Pipeline(settings: settings)
        let samples: [(String, PipelineState, String, String)] = [
            ("hud-listening", .listening(mode: .dictate), "這次發版要做三件事第一更新登入頁第二", "修掉那個"),
            ("hud-command-empty", .listening(mode: .command), "", ""),
            ("hud-command", .listening(mode: .command), "幫我翻成英文", ""),
            ("hud-polishing", .polishing, "這次發版要做三件事第一更新登入頁第二修掉那個那個閃退的問題第三寫 release notes", ""),
            ("hud-done", .done("這次發版要做三件事：\n1. 更新登入頁\n2. 修掉閃退的問題\n3. 寫 release notes"), "", ""),
            ("hud-notpasted", .notPasted("這個設定頁的介面很清楚，但是按鈕太小。", noPermission: false), "", ""),
            ("hud-nopermission", .notPasted("這個設定頁的介面很清楚，但是按鈕太小。", noPermission: true), "", ""),
            ("hud-remembered", .notice(HUDNotice(title: "記住了", detail: "已貼上的那句不會變。界麵 → 介面", seconds: 5)), "", ""),
            ("hud-remembered-copied", .notice(HUDNotice(title: "記住了，整句已複製", detail: "要換掉原本那句，先選取它再按 ⌘V。", seconds: 5)), "", ""),
            ("hud-nohistory", .notice(HUDNotice(.info, title: "還沒有聽寫記錄", detail: "按住 fn／🌐 鍵說一句話，再回來改。", seconds: 5)), "", ""),
            ("hud-listening-start", .listening(mode: .dictate), "", ""),
            ("hud-nothing", .error(.nothingHeard), "", ""),
            ("hud-error", .error(.startFailed(CaptureError.noInputDevice)), "", ""),
            ("hud-microphone", .error(.startFailed(CaptureError.microphoneDenied)), "", ""),
            ("hud-noselection", .error(.startFailed(DictationError.noSelection)), "", ""),
            ("hud-language", .error(.startFailed(TranscribeError.modelMissing("zh_TW"))), "", ""),
            ("hud-preparing", .error(.modelPreparing), "", ""),
            ("hud-preparing-after", .error(.modelPreparingAfterSpeaking), "", ""),
            ("hud-ready", .notice(.modelReady(hotkey: HotkeyChoice.fn.label)), "", ""),
            ("hud-cancelled", .notice(.cancelled("這次發版要做三件事第一更新登入頁第二修掉那個閃退的問題第三寫 release notes，然後通知大家下週二之前要測完")), "", ""),
            ("hud-cancelled-command", .notice(.commandCancelled), "", ""),
            ("hud-edit-failed", .error(Polisher.editFailure(Explainer.Failure.tooLong)), "", ""),
        ]
        for (name, state, final, volatile) in samples {
            pipeline.debugSet(state: state, finalText: final, volatileText: volatile)
            written.append(try hud(pipeline, settings, notch, to: dir.appendingPathComponent("\(name).png")))
        }
        let long = PromptDraft(lines: [
            PromptLine(text: "我想要加一個 cache，十分鐘內不要重複抓。", section: .goal),
            PromptLine(text: "我現在在做訂單的 dashboard，目前圖表是每次打開頁面都重新抓資料，所以很慢。", section: .context),
            PromptLine(text: "orderService.ts 裡面的 fetchOrders 函式不要改名字，因為別的地方也在用。", section: .constraint),
            PromptLine(text: "跑一下 npm run build。", section: .verify),
        ])
        var english = PromptDraft(lines: [PromptLine(text: "Add a cache.", section: .goal), PromptLine(text: "Run npm test.", section: .verify)], english: true, englishTitles: true)
        var reports: [(String, PasteReport, String)] = [("hud-prompt", PasteReport(long), long.text(oneLine: true)), ("hud-prompt-english", PasteReport(english), english.text(oneLine: true))]
        var news = PasteReport(long); news.isNews = true
        reports.append(("hud-prompt-news", news, long.text(oneLine: true)))
        english.lines[1] = PromptLine(text: "跑一下 npm test。", section: .verify, untranslated: true)
        reports.append(("hud-prompt-partly-english", PasteReport(english), english.text(oneLine: true)))
        var replaced = PasteReport(); replaced.replaced = true
        reports.append(("hud-replaced", replaced, "短一點的文字。"))
        var plain = long; plain.usedModel = false
        reports.append(("hud-prompt-notpolished", PasteReport(plain), plain.text(oneLine: true)))
        let said = "我覺得我們應該先把設定頁改好，再來處理通知。"
        let done = "I think we should fix the settings page first, then deal with notifications."
        reports.append(("hud-translated", PasteReport(.init(text: done), to: .english), done))
        reports.append(("hud-translated-chinese", PasteReport(.init(text: said), to: .traditionalChinese), said))
        reports.append(("hud-nottranslated", PasteReport(.init(text: said, untranslated: [said]), to: .english), said))
        var off = PasteReport(.init(text: said, untranslated: [said]), to: .english)
        off.explain(("Apple Intelligence 沒有打開。", true))
        reports.append(("hud-nottranslated-model-off", off, said))
        for (name, tones, tone, polish) in [("verbatim", [AppToneRule(bundleId: "a.b", tone: .verbatim)], Tone.general, true), ("default-verbatim", [], .verbatim, true), ("cleanup-off", [], .general, false)] {
            let s = Settings(defaults: UserDefaults(suiteName: "hearme-render-\(UUID().uuidString)")!)
            (s.outputLanguage, s.appTones, s.defaultTone, s.polishEnabled) = (.english, tones, tone, polish)
            reports.append(("hud-nottranslated-\(name)", Pipeline(settings: s).notTranslatedReport(said, bundleId: "a.b")!, said))
        }
        for (name, report, text) in reports {
            pipeline.debugSet(state: .done(text), finalText: "", volatileText: "", report: report, mode: report.replaced ? .command : .dictate)
            written.append(try hud(pipeline, settings, notch, to: dir.appendingPathComponent("\(name).png")))
        }
        // Q1156: another version of the pasted text.
        pipeline.redoProblem = { nil }
        let first = Pasted.Version(tone: .general, base: said, text: said)
        let changed = Pasted.Version(tone: .formal, language: .english, base: said, text: done)
        func redone(_ what: String, _ left: [String] = [], byHand: Bool = false) -> PasteReport {
            var r = PasteReport()
            (r.changed, r.untranslated, r.pastedByHand) = (what, left, byHand)
            if byHand { r.hint = "如果原本那段還在，記得刪掉。" }
            return r
        }
        let formal = Pasted.Version(tone: .formal, base: said, text: said + "謝謝您。")
        for (name, report, version) in [("pasted", PasteReport(), first), ("changed", redone("已換成正式（英文）"), changed), ("changed-prompt", redone("已換成 AI 提示"), formal),
                                        ("partly", redone("已換成英文", ["我們先把設定頁改好。"]), changed),
                                        ("restored", redone("已還原"), first), ("by-hand", redone("已貼上英文版", byHand: true), changed)] {
            pipeline.pasted = Pasted(raw: said, localeId: "zh_TW", bundleId: "a.b", appName: nil, first: first, shown: version, pastedByHand: report.pastedByHand)
            var report = report
            report.translated = version.language != .same     // as Pipeline does
            pipeline.debugSet(state: .done(version.text), finalText: "", volatileText: "", report: report)
            written.append(try hud(pipeline, settings, notch, to: dir.appendingPathComponent("hud-redo-\(name).png")))
        }
        let toEnglish = RedoChoice.language(.english)
        for (name, notice) in [("moved", HUDNotice.redoOnClipboard(toEnglish, name: "英文", .moved)), ("unsure", .redoOnClipboard(toEnglish, name: "英文", .unsure)),("terminal", .redoOnClipboard(toEnglish, name: "英文", .terminal)),
                               ("not-read", .redoOnClipboard(toEnglish, name: "英文", .notRead)), ("no-permission", .redoOnClipboard(toEnglish, name: "英文", .noPermission)),
                               ("not-restored", .redoOnClipboard(.restore, name: "", .moved)), ("failed", .redoFailed(toEnglish)), ("same", .redoSame(.tone(.formal))),
                               ("cancelled", .redoCancelled), ("nothing", .nothingToRedo(hotkey: HotkeyChoice.fn.label)), ("not-pasted", .notPastedYet(noPermission: false))] {
            pipeline.debugSet(state: .notice(notice), finalText: "", volatileText: "")
            written.append(try hud(pipeline, settings, notch, to: dir.appendingPathComponent("hud-redo-\(name).png")))
        }
        for (name, choice) in [("english", toEnglish), ("formal", .tone(.formal))] {
            pipeline.redoing = choice
            pipeline.debugSet(state: .polishing, finalText: "", volatileText: "")
            written.append(try hud(pipeline, settings, notch, to: dir.appendingPathComponent("hud-redo-working-\(name).png")))
        }
        (pipeline.redoing, pipeline.pasted) = (nil, nil)
        for (name, why) in [("differ", ModelLanguages.Status.differ(.init(mac: "繁體中文", siri: "英文"))), ("unknown", .unknown), ("same", .same), ("unsupported", .unsupported("泰文"))] {
            var r = PasteReport.notPolished
            r.explain(why)
            pipeline.debugSet(state: .done(said), finalText: "", volatileText: "", report: r)
            written.append(try hud(pipeline, settings, notch, to: dir.appendingPathComponent("hud-model-\(name).png")))
        }
        if notch { return written }     // the windows below have nothing to do with the notch
        let answer = "這個錯誤表示程式對 undefined 呼叫了 map。最可能的原因是 OrderList.tsx 第 24 行的資料還沒載入就先畫出來。先檢查那一行用的變數有沒有初始值。"
        for (name, phase) in [("answer-loading", .loading), ("answer-done", .answered(answer)), ("answer-long", .answered(Array(repeating: answer, count: 8).joined(separator: "\n"))),
                              ("answer-failed", .failed(.noAnswer)), ("answer-toolong", .failed(.tooLong)), ("answer-unavailable", .failed(.unavailable))] as [(String, AnswerPanelController.Phase)] {
            let a = AnswerPanelController()
            a.whyUnavailable = { ("Apple Intelligence 沒有打開。", true) }
            a.preview(Question(selected: "TypeError: undefined", text: "這個錯誤是什麼意思"), phase)
            written.append(try snapshot(a.panel.contentView!, to: dir.appendingPathComponent("\(name).png")))
        }
        let sum = "const sum = items.reduce((a, b) => a + b.price, 0)"
        for (name, q) in [("answer-rewritten", Question(selected: "const total = 0;", text: "把 total 改名叫 sum", rewritten: sum)),
                          ("answer-rewritten-terminal", Question(selected: "const total = 0;", text: "把 total 改名叫 sum", app: "com.apple.Terminal", rewritten: sum)),
                          ("answer-rewritten-text", Question(selected: "會議改到週四下午三點，地點不變，請先看過附件。", text: "改短一點", rewritten: "會議改到週四下午三點，請先看附件。"))] {
            let a = AnswerPanelController()
            a.preview(q, .answered(q.rewritten!))
            written.append(try snapshot(a.panel.contentView!, to: dir.appendingPathComponent("\(name).png")))
        }
        let settingsView = NSHostingView(rootView: SettingsView(settings: settings, height: 1700))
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
        for (name, origin, shows) in [("fix-remembered", FixPanelController.Origin.pasted, FixPanelController.Shown.fixed),
                                      ("fix-remembered-unpasted", .unpasted, .corrected), ("fix-corrected", .pasted, .corrected)] {
            let fix = FixPanelController(store: empty)
            fix.load("這個設定頁的介面很清楚，但是按鈕太小。", origin: origin, shows: shows)
            written.append(try snapshot(fix.panel.contentView!, to: dir.appendingPathComponent("\(name).png")))
        }
        let sections = FixPanelController(store: empty)
        sections.load(long.text(oneLine: false))
        sections.textView.string = long.text(oneLine: false).replacingOccurrences(of: "限制：", with: "背景：")
        sections.refresh()
        written.append(try snapshot(sections.panel.contentView!, to: dir.appendingPathComponent("fix-prompt.png")))
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("demo-corrections.json"))
        return written
    }

    /// The sizes of a 14-inch MacBook Pro as assumed in the design; the app reads the real ones from macOS.
    static let notchScreen = ScreenMetrics(frame: NSRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: NSRect(x: 0, y: 80, width: 1512, height: 869),
                                           safeTop: 32, leftWidth: 663.5, rightWidth: 663.5)
    static let flatScreen = ScreenMetrics(frame: NSRect(x: 0, y: 0, width: 1920, height: 1080), visibleFrame: NSRect(x: 0, y: 0, width: 1920, height: 1050))

    /// The HUD at the top of a stand-in screen with a menu bar and a window under it.
    private static func hud(_ pipeline: Pipeline, _ settings: Settings, _ notch: Bool, to url: URL) throws -> URL {
        let screen = notch ? notchScreen : flatScreen, content = HUDContent(pipeline, settings: settings)
        var form = content.form
        if case .card = form {
            let v = NSHostingView(rootView: HUDView(content: content, place: HUDPlacement.make(form, on: screen)))
            form = .card(height: ceil(v.fittingSize.height))
        }
        let place = HUDPlacement.make(form, on: screen), top = screen.frame.maxY, left = screen.frame.midX - 260
        func at(_ r: NSRect) -> CGSize { CGSize(width: r.minX - left, height: top - r.maxY) }
        let view = ZStack(alignment: .topLeading) {
            Color(nsColor: .windowBackgroundColor)
            Color(nsColor: .underPageBackgroundColor).frame(height: screen.barHeight)
            if let n = place.neck { NotchNeck().fill(.black).frame(width: n.width + NotchNeck.fillet * 2, height: n.height).offset(at(n.insetBy(dx: -NotchNeck.fillet, dy: 0))) }
            HUDView(content: content, place: place).frame(width: place.frame.width, height: place.frame.height).offset(at(place.frame))
        }
        .frame(width: 520, height: top - place.frame.minY + 24, alignment: .topLeading).clipped()
        return try snapshot(NSHostingView(rootView: view), to: url)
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
