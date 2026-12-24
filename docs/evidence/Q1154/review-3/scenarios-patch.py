import sys
root=sys.argv[1]
p=root+'/Sources/HearMe/App/UITest.swift'
s=open(p).read()
s=s.replace("await scenario(app)\n","await extra(app)\n",1)
i=s.index("    private static func scenario(")
s=s[:i]+'''    private static func extra(_ app: AppDelegate) async {
        let pipeline = app.pipeline!, hud = app.hud!, fix = app.fixPanel!
        await wait(0.5)
        func settle() async { _ = await until { hud.panel.isVisible && hud.panel.alphaValue == 1 }; await wait(0.4) }
        func reset() async { pipeline.debugSet(state: .idle, finalText: "", volatileText: ""); _ = await until { !hud.panel.isVisible }; await wait(0.3) }
        hud.fakeReading = CaretLocator.Reading()
        for (sn, screen) in [("flat", UIRender.flatScreen), ("notch", UIRender.notchScreen)] {
            hud.fakeScreen = screen
            let m = DictationMode.command
            pipeline.debugSet(state: .listening(mode: m), finalText: "", volatileText: "", mode: m)
            pipeline.debugRecording(false); await settle()
            let a = hud.panel.frame; shot(hud.panel, "P-\\(sn)-1-preparing")
            pipeline.debugRecording(true); await settle()
            let b = hud.panel.frame
            pipeline.debugSet(state: .listening(mode: m), finalText: "把這一段改短一點然後語氣客氣一點再翻成英文給客戶看", volatileText: "", mode: m); await settle()
            let c = hud.panel.frame; shot(hud.panel, "P-\\(sn)-3-heard")
            pipeline.debugSet(state: .polishing, finalText: "改短一點", volatileText: "", mode: m); await settle()
            let e = hud.panel.frame; shot(hud.panel, "P-\\(sn)-4-polishing")
            await wait(8.5)
            let g = hud.panel.frame; shot(hud.panel, "P-\\(sn)-5-slow")
            print("\\(sn): same frame all along \\(a == b && b == c && c == e && e == g) \\(a) \\(b) \\(c) \\(e) \\(g)")
            await reset()
        }
        hud.fakeScreen = UIRender.flatScreen
        pipeline.pastePid = getpid()
        let clip = TextInjector.ClipboardSnapshot.take()
        func cancelOne() async {
            pipeline.debugSet(state: .listening(mode: .dictate), finalText: "會議改到", volatileText: "星期五"); await settle()
            app.escape.onCancel?(); await settle()
            app.escape.onDismiss?(); await wait(0.4)
        }
        // untouched windows are closed first
        await cancelOne()
        fix.open("上一句話"); await wait(0.3)
        app.answerPanel.open(Question(selected: "原文", text: "改短", app: nil, rewritten: "短"), takeKeyboard: false); await wait(0.3)
        print("before: fix \\(fix.isOpen) answer \\(app.answerPanel.isOpen) undo \\(pipeline.undo != nil)")
        app.pasteAnywayForTest()
        print("untouched: fix \\(fix.isOpen) answer \\(app.answerPanel.isOpen) undo \\(pipeline.undo != nil)")
        _ = await until(40) { pipeline.state.isFinished }; await settle()
        print("untouched: finished \\(pipeline.state.isFinished)"); await reset()
        // unfinished edit
        await cancelOne()
        fix.open("上一句話"); await wait(0.3)
        fix.textView.string = "上一句畫"
        fix.textDidChange(Notification(name: NSText.didChangeNotification)); await wait(0.6)
        app.pasteAnywayForTest(); await wait(0.4)
        print("edited: fix \\(fix.isOpen) text \\(fix.textView.string) undo \\(pipeline.undo != nil) state idle \\(pipeline.state == .idle) hint: \\(hint(fix))")
        shot(fix.panel, "Q-refused")
        fix.close(); await wait(0.2)
        app.pasteAnywayForTest()
        _ = await until(40) { pipeline.state.isFinished }
        print("after closing: went through \\(pipeline.state.isFinished) undo \\(pipeline.undo != nil)"); await settle(); await reset()
        // translation while the model is prepared
        Polisher.pretend = .unavailable(.modelNotReady)
        for (sn, screen) in [("flat", UIRender.flatScreen), ("notch", UIRender.notchScreen)] {
            hud.fakeScreen = screen
            var r = PasteReport(Translator.Result(text: "字", untranslated: ["字"]), to: .english)
            r.fallback = .notTranslated; r.untranslated = []
            pipeline.debugSet(state: .done("字"), finalText: "", volatileText: "", report: pipeline.makeReport(r)); await settle()
            shot(hud.panel, "R-\\(sn)-not-translated-preparing")
            print("not translated: \\(pipeline.report.title) / \\(pipeline.report.note ?? "-") / action \\(HUDAction.of(pipeline)?.label ?? "-") waiting \\(app.modelWatch.isWaiting)")
            await reset()
        }
        Polisher.pretend = nil
        clip.restore()
    }

'''+s[i:]
open(p,'w').write(s)
p=root+'/Sources/HearMe/App/AppDelegate.swift'
s=open(p).read()
s=s.replace("    func hotkeyPressedForTest()","    func pasteAnywayForTest() { pasteAnyway() }\n    func hotkeyPressedForTest()",1)
open(p,'w').write(s)
p=root+'/Sources/HearMe/Core/Pipeline.swift'
s=open(p).read()
s=s.replace("    /// Test/evidence hook:","    func debugRecording(_ on: Bool) { isRecording = on }\n    /// Test/evidence hook:",1)
open(p,'w').write(s)
