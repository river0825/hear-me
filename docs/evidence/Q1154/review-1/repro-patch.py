p='Sources/HearMe/App/UITest.swift'
s=open(p).read()
s=s.replace("await scenario(app)\n","await extra(app)\n",1)
i=s.index("    private static func scenario(")
s=s[:i]+'''    private static func extra(_ app: AppDelegate) async {
        let pipeline = app.pipeline!, hud = app.hud!
        await wait(0.5)
        func settle() async { _ = await until { hud.panel.isVisible && hud.panel.alphaValue == 1 }; await wait(0.6) }
        func reset() async { pipeline.debugSet(state: .idle, finalText: "", volatileText: ""); _ = await until { !hud.panel.isVisible }; await wait(0.3) }
        let results: [(String, PipelineState)] = [("notPasted", .notPasted("字", noPermission: false)), ("noPermission", .notPasted("字", noPermission: true)), ("preparing", .error(.modelPreparing)), ("nomic", .error(.startFailed(CaptureError.noInputDevice)))]
        for (sn, screen) in [("flat", UIRender.flatScreen), ("notch", UIRender.notchScreen)] {
            hud.fakeScreen = screen; hud.fakeReading = CaretLocator.Reading()
            for (n, r) in results {
                pipeline.debugSet(state: r, finalText: "", volatileText: ""); await settle()
                let direct = hud.panel.frame.height
                await reset()
                pipeline.debugSet(state: .listening(mode: .dictate), finalText: "一二三", volatileText: ""); await settle()
                pipeline.debugSet(state: .polishing, finalText: "一二三", volatileText: ""); await settle()
                let live = hud.panel.frame.height
                hud.panel.alphaValue = hud.panel.alphaValue
                pipeline.debugSet(state: r, finalText: "一二三", volatileText: ""); await settle()
                print("\\(sn) \\(n): from idle \\(direct), live \\(live), after polishing \\(hud.panel.frame.height)")
                shot(hud.panel, "A-\\(sn)-\\(n)-after-polishing")
                await reset()
            }
        }
        // the real start on a Mac without a microphone
        hud.fakeScreen = UIRender.flatScreen
        pipeline.start(mode: .dictate)
        _ = await until(25) { pipeline.state.isFinished }
        await settle()
        print("real start: \\(pipeline.state) height \\(hud.panel.frame.height)")
        shot(hud.panel, "B-real-start-error")
        await reset()
        // pointer that never moves
        let m = NSEvent.mouseLocation
        let under = ScreenMetrics(frame: NSRect(x: m.x - 960, y: m.y + 60 - 1080, width: 1920, height: 1080), visibleFrame: NSRect(x: m.x - 960, y: m.y + 60 - 1080, width: 1920, height: 1050))
        hud.fakeScreen = under
        pipeline.notify(.nothingHeard)
        await settle()
        print("still pointer inside result: \\(hud.isHovered) frame \\(hud.panel.frame) mouse \\(m)")
        await wait(12)
        print("3 s message after 12 s: visible \\(hud.panel.isVisible)")
        await reset()
        hud.fakeScreen = ScreenMetrics(frame: NSRect(x: m.x - 960, y: m.y + 15 - 1080, width: 1920, height: 1080), visibleFrame: NSRect(x: m.x - 960, y: m.y + 15 - 1080, width: 1920, height: 1050))
        pipeline.debugSet(state: .listening(mode: .dictate), finalText: "一二三", volatileText: ""); await settle()
        print("still pointer inside listening: hovered \\(hud.isHovered), takes clicks \\(!hud.panel.ignoresMouseEvents)")
        shot(hud.panel, "C-listening-still-pointer")
        await reset()
        // cancel and take back
        hud.fakeScreen = UIRender.flatScreen
        pipeline.pastePid = getpid()
        let clip = TextInjector.ClipboardSnapshot.take()
        pipeline.debugSet(state: .listening(mode: .dictate), finalText: "會議改到", volatileText: "星期五"); await settle()
        app.escape.onCancel?()
        await settle()
        await press(hud, "action")
        print("after paste anyway: \\(pipeline.state) \\(hud.place.layout)")
        _ = await until(40) { pipeline.state.isFinished }
        await settle()
        print("then: \\(pipeline.state) title \\(pipeline.report.title) note \\(pipeline.report.note ?? "-") height \\(hud.panel.frame.height)")
        shot(hud.panel, "D-after-paste-anyway")
        clip.restore()
        await reset()
    }

'''+s[i:]
open(p,'w').write(s)
