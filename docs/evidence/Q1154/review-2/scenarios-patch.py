p='Sources/HearMe/App/UITest.swift'
s=open(p).read()
s=s.replace("await scenario(app)\n","await extra(app)\n",1)
i=s.index("    private static func scenario(")
s=s[:i]+'''    private static func extra(_ app: AppDelegate) async {
        let pipeline = app.pipeline!, hud = app.hud!
        await wait(0.5)
        func settle() async { _ = await until { hud.panel.isVisible && hud.panel.alphaValue == 1 }; await wait(0.4) }
        func reset() async { pipeline.debugSet(state: .idle, finalText: "", volatileText: ""); _ = await until { !hud.panel.isVisible }; await wait(0.3) }
        func f() -> String { let r = hud.panel.frame; return "y \\(r.minY) h \\(r.height)" }
        hud.fakeReading = CaretLocator.Reading()
        for (sn, screen) in [("flat", UIRender.flatScreen), ("notch", UIRender.notchScreen)] {
            hud.fakeScreen = screen
            for mode in [DictationMode.dictate, .command] {
                pipeline.debugSet(state: .listening(mode: mode), finalText: "", volatileText: "", mode: mode)
                pipeline.debugRecording(false); await settle()
                let a = f(); shot(hud.panel, "P-\\(sn)-\\(mode.rawValue)-1-preparing")
                pipeline.debugRecording(true); await settle()
                let b = f(); shot(hud.panel, "P-\\(sn)-\\(mode.rawValue)-2-open")
                pipeline.debugSet(state: .listening(mode: mode), finalText: "改短一點", volatileText: "", mode: mode); await settle()
                let c = f(); shot(hud.panel, "P-\\(sn)-\\(mode.rawValue)-3-heard")
                pipeline.debugSet(state: .polishing, finalText: "改短一點", volatileText: "", mode: mode); await settle()
                print("\\(sn) \\(mode.rawValue): preparing [\\(a)] open [\\(b)] heard [\\(c)] polishing [\\(f())]")
                await reset()
            }
        }
        // real start twice in a row, without a microphone
        hud.fakeScreen = UIRender.flatScreen
        for i in 1...2 {
            let t = Date()
            pipeline.start(mode: .dictate)
            var titles: [String] = []
            while !pipeline.state.isFinished, Date().timeIntervalSince(t) < 25 {
                let x = HUDContent(pipeline, settings: .shared).title
                if titles.last != x { titles.append(x) }
                await wait(0.01)
            }
            await settle()
            print("real start \\(i): \\(titles) then finished after \\(String(format: "%.2f", Date().timeIntervalSince(t) - 0.4)) s, \\(f())")
        }
        await reset()
        // cancelled, card gone, taken back from the menu
        pipeline.pastePid = getpid()
        let clip = TextInjector.ClipboardSnapshot.take()
        func cancelOne() async {
            pipeline.debugSet(state: .listening(mode: .dictate), finalText: "會議改到", volatileText: "星期五"); await settle()
            app.escape.onCancel?(); await settle()
        }
        func menuHas() -> Bool { app.menuTitlesForTest().contains("還是要貼上") }
        await cancelOne()
        await click(hud.panel, NSPoint(x: 250, y: 20)); await wait(0.4)
        print("click beside the button: card still there \\(hud.panel.isVisible), undo \\(pipeline.undo != nil)")
        app.escape.onDismiss?(); await wait(0.5)
        print("second Esc: card \\(hud.panel.isVisible), menu has it \\(menuHas())")
        pipeline.pasteAnyway(); await settle()
        _ = await until(40) { pipeline.state.isFinished }; await settle()
        print("from the menu: finished \\(pipeline.state.isFinished) \\(f()) menu has it \\(menuHas())")
        shot(hud.panel, "Q-paste-anyway-from-menu"); await reset()
        // the 改上一句 window is open when it is taken back
        await cancelOne()
        app.escape.onDismiss?(); await wait(0.4)
        app.fixHotkey.onPress?(); await wait(0.4)
        print("fix window open \\(app.fixPanel.isOpen), undo \\(pipeline.undo != nil), menu has it \\(menuHas())")
        app.menuPasteAnywayForTest(); await wait(0.3)
        print("taken back with the fix window open: window still open \\(app.fixPanel.isOpen), state finished \\(pipeline.state.isFinished)")
        _ = await until(40) { pipeline.state.isFinished }; await settle()
        print("fix window text now: \\(app.fixPanel.isOpen ? app.fixPanel.textView.string : "-")")
        app.fixPanel.close(); await reset()
        // a new dictation drops it; a minute drops it
        await cancelOne()
        pipeline.start(mode: .dictate)
        print("new dictation: undo \\(pipeline.undo != nil)")
        _ = await until(25) { pipeline.state.isFinished }; await reset()
        await cancelOne(); await wait(55)
        print("after 55 s: undo \\(pipeline.undo != nil)"); await wait(7)
        print("after 62 s: undo \\(pipeline.undo != nil), menu has it \\(menuHas())")
        // translation asked for while the model is prepared
        Polisher.pretend = .unavailable(.modelNotReady)
        var r = PasteReport(Translator.Result(text: "字", untranslated: ["字"]), to: .english)
        r.fallback = .notTranslated; r.untranslated = []
        pipeline.debugSet(state: .done("字"), finalText: "", volatileText: "", report: pipeline.makeReport(r)); await settle()
        shot(hud.panel, "R-not-translated-preparing")
        print("not translated: \\(pipeline.report.title) / \\(pipeline.report.note ?? "-") / button \\(HUDAction.of(pipeline)?.label ?? "-")")
        Polisher.pretend = nil
        clip.restore(); await reset()
    }

'''+s[i:]
open(p,'w').write(s)
p='Sources/HearMe/App/AppDelegate.swift'
s=open(p).read()
s=s.replace("    func hotkeyPressedForTest()","    func menuTitlesForTest() -> [String] { statusItem.menu?.items.map(\\.title) ?? [] }\n    func menuPasteAnywayForTest() { pasteAnyway() }\n    func hotkeyPressedForTest()",1)
open(p,'w').write(s)
p='Sources/HearMe/Core/Pipeline.swift'
s=open(p).read()
s=s.replace("    /// Test/evidence hook:","    func debugRecording(_ on: Bool) { isRecording = on }\n    /// Test/evidence hook:",1)
open(p,'w').write(s)
