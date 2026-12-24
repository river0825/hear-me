        // ---- review-2 extra (scratch copy only) ----
        (works, delay) = (true, 0)
        final class BlindText: NSTextView {
            override func isAccessibilityElement() -> Bool { false }
            override func accessibilitySelectedTextRange() -> NSRange { NSRange(location: 0, length: 0) }
            override func accessibilityValue() -> Any? { nil }
        }
        let realMenu = { (keys: [CGKeyCode]) in
            app.openRedoMenu = open
            DispatchQueue.global().async { usleep(700_000); for k in keys { post(k); usleep(120_000) }; usleep(900_000); post(53) }
            app.fixHotkey.pressed(r)
        }
        await reset()
        print("X field: \(await Replacer.Field.select(raw, in: getpid())) locked=\((CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false) key=\(NSApp.keyWindow != nil)")
        await reset()
        realMenu([125, 36]); _ = await until(4) { pipeline.pasted?.shown.language == .english }; _ = await settled(); await wait(1.5)
        print("X kb english: \(field.string)")
        app.openRedoMenu = open
        realMenu([125, 125, 36]); await wait(3.2); _ = await settled()
        print("X kb down down enter: tone=\(String(describing: pipeline.pasted?.shown.tone)) lang=\(String(describing: pipeline.pasted?.shown.language)) title=\(HUDContent(pipeline, settings: Settings.shared).title) form=\(HUDContent(pipeline, settings: Settings.shared).form)")
        shot(hud.panel, "x1-formal-english")
        realMenu([126, 36]); await wait(3.2); _ = await settled()
        print("X kb up enter: \(field.string) title=\(HUDContent(pipeline, settings: Settings.shared).title)")
        app.openRedoMenu = { menu, _ in menus.append(menu) }
        // near misses
        for (n, x, y) in [("left of 改這句 by 6", -6.0, 12.0), ("between", 56.0, 12.0), ("6 above", 20.0, -6.0), ("title", -120.0, 12.0)] {
            await reset()
            let f = hud.frames["action"]!
            await click(hud.panel, NSPoint(x: f.minX + x, y: hud.panel.frame.height - (f.minY + y)))
            print("X click \(n): \(pipeline.state == .idle ? "closed" : "open") fix=\(app.fixPanel.isOpen)")
            app.fixPanel.close()
        }
        // a field that cannot be read, nothing moved
        let blind = BlindText(frame: field.frame); blind.allowsUndo = true
        for (n, id, t) in [("textedit short", "com.apple.TextEdit", raw), ("vscode", "com.microsoft.VSCode", raw), ("line long", "jp.naver.line.mac", String(repeating: "明天下午三點開會討論設定頁，", count: 16))] {
            await reset(app: id)
            window.contentView = blind; blind.string = before + t; window.makeFirstResponder(blind)
            blind.setSelectedRange(NSRange(location: (blind.string as NSString).length, length: 0))
            let v = Pasted.Version(tone: .general, base: t, text: t)
            pipeline.pasted?.first = v; pipeline.pasted?.shown = v; pipeline.pasted?.raw = t
            pipeline.watchInput(in: NSRunningApplication.current)
            print("X blind field \(n) (\(t.count)): \(await Replacer.Field.select(t, in: getpid()))")
            await choose("翻成英文"); _ = await settled(); await wait(0.3)
            let c = HUDContent(pipeline, settings: Settings.shared)
            print("X blind \(n): touched=\(pipeline.isTouched) title=\(c.title) | \(c.detail) | changed=\(blind.string != before + t)")
        }
        shot(hud.panel, "x2-blind")
        window.contentView = field
        // no model
        pipeline.redoProblem = { HUDNotice.cannotRedo }
        for (n, m, s) in [("differ", "zh-Hant-TW", "en-US"), ("same", "zh-Hant-TW", "zh-TW"), ("unknown", "zh-Hant-TW", nil as String?)] {
            ModelLanguages.pretend = (m, s); Polisher.pretend = .unavailable(.modelNotReady)
            await reset()
            print("X no model \(n): button=\(hud.frames["redo"] != nil) form=\(HUDContent(pipeline, settings: Settings.shared).form)")
            app.fixHotkey.pressed(r); await wait(0.5)
            if case .notice(let x) = pipeline.state { print("X   \(x.title) | \(x.detail) | spoken: \(x.spoken)") }
            shot(hud.panel, "x3-nomodel-\(n)")
        }
        (Polisher.pretend, ModelLanguages.pretend) = (nil, nil)
        for s in ["已貼上", "已還原", "已換成 AI 提示", "已換成正式（英文）", "已換成 AI 提示（英文）"] {
            print("X width \(s) \((s as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)]).width)")
        }
        app.modelWatch.check()
        // ---- end extra ----
