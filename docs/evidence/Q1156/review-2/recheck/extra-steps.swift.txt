        // ---- recheck extra (scratch copy only) ----
        (works, delay) = (true, 0)
        let realMenu = { (keys: [CGKeyCode]) in
            app.openRedoMenu = open
            DispatchQueue.global().async { usleep(700_000); for k in keys { post(k); usleep(120_000) }; usleep(900_000); post(53) }
            app.fixHotkey.pressed(r)
        }
        await reset()
        realMenu([125, 36]); await wait(3.2); _ = await settled()
        print("X kb english: \(field.string)")
        realMenu([125, 125, 36]); await wait(3.2); _ = await settled()
        print("X kb formal: tone=\(String(describing: pipeline.pasted?.shown.tone)) lang=\(String(describing: pipeline.pasted?.shown.language)) title=\(HUDContent(pipeline, settings: Settings.shared).title)")
        shot(hud.panel, "r1-formal")
        realMenu([126, 36]); await wait(3.2); _ = await settled()
        print("X kb restore: \(field.string) title=\(HUDContent(pipeline, settings: Settings.shared).title)")
        app.openRedoMenu = { menu, _ in menus.append(menu) }

        final class NoCopy: NSTextView { override func copy(_ sender: Any?) {} }
        let deaf = NoCopy(frame: field.frame); deaf.allowsUndo = true
        for (n, front, after) in [("end of document", before + raw, ""), ("middle of document", before + raw, "後面還有很多很多字。"), ("app shortened the text", "短。", "後面還有很多很多字。")] {
            await reset()
            window.contentView = deaf; deaf.string = front + after; window.makeFirstResponder(deaf)
            deaf.setSelectedRange(NSRange(location: (front as NSString).length, length: 0))
            pipeline.pasteField = { nil }
            await choose("翻成英文"); _ = await settled(); await wait(0.3)
            let left = deaf.selectedRange()
            await key(7)
            print("X no copy, \(n): caret should be \((front as NSString).length), is \(left); after typing x: \(deaf.string)")
        }
        window.contentView = field

        func onMain<T>(_ body: @MainActor () -> T) -> T { DispatchQueue.main.sync { MainActor.assumeIsolated(body) } }
        func access(late: Double) -> PasteField {
            PasteField(
                selection: { onMain { let r = field.selectedRange(); return CFRange(location: r.location, length: r.length) } },
                text: { r in onMain { (field.string as NSString).substring(with: NSRange(location: r.location, length: r.length)) } },
                select: { r in DispatchQueue.main.asyncAfter(deadline: .now() + late) { field.setSelectedRange(NSRange(location: r.location, length: r.length)) }; return .unclear })
        }
        for late in [0.3, 0.9, 1.3] {
            let a = access(late: late)
            pipeline.pasteField = { a }
            await reset()
            await choose("翻成英文"); _ = await settled()
            let now = field.selectedRange(), t = field.string
            await wait(2.5)
            print("X late \(late): when told \(now), 2.5 s later \(field.selectedRange()), text=\(t) title=\(HUDContent(pipeline, settings: Settings.shared).title)")
            await key(7)
            print("X late \(late): after typing x: \(field.string)")
        }
        // Another app comes to the front while the text is being selected: keys go to it, not to the field.
        let elsewhere = Process(); elsewhere.executableURL = URL(fileURLWithPath: "/bin/sleep"); elsewhere.arguments = ["30"]; try? elsewhere.run()
        await reset()
        let a = access(late: 0.3), t0 = Date()
        let o = await Replacer.replace(raw, with: "X", bundleId: "com.apple.TextEdit", target: getpid(), isUntouched: { true }, isInFront: { Date().timeIntervalSince(t0) < 0.15 },
                                       restoreClipboard: false, pid: elsewhere.processIdentifier, field: { a }, onLateRead: {})
        await wait(2)
        print("X app switched while selecting: \(o), selection left in the field: \(field.selectedRange())")
        await key(7)
        print("X app switched, then x typed there: \(field.string)")
        pipeline.pasteField = nil
        // ---- end extra ----
