        // ---- recheck ba9ee89 extra (scratch copy only) ----
        func onMain3<T>(_ body: @MainActor () -> T) -> T { DispatchQueue.main.sync { MainActor.assumeIsolated(body) } }
        func access3(late: Double) -> PasteField {
            PasteField(
                selection: { onMain3 { let r = field.selectedRange(); return CFRange(location: r.location, length: r.length) } },
                text: { r in onMain3 { (field.string as NSString).substring(with: NSRange(location: r.location, length: r.length)) } },
                select: { r in DispatchQueue.main.asyncAfter(deadline: .now() + late) { field.setSelectedRange(NSRange(location: r.location, length: r.length)) }; return .done })
        }
        // S3, the same steps as last time.
        let elsewhere = Process(); elsewhere.executableURL = URL(fileURLWithPath: "/bin/sleep"); elsewhere.arguments = ["10"]; try? elsewhere.run()
        do {
            await reset()
            let a = access3(late: 0.3), t0 = Date()
            let o = await Replacer.replace(raw, with: "X", bundleId: "com.apple.TextEdit", target: getpid(), isUntouched: { true }, isInFront: { Date().timeIntervalSince(t0) < 0.15 },
                                           restoreClipboard: false, pid: elsewhere.processIdentifier, field: { a }, onLateRead: {})
            await wait(2)
            print("X S3 app switched while selecting: \(o), selection left: \(field.selectedRange())")
            await key(7)
            print("X S3 then x typed there: \(field.string)")
        }
        // Stopped after selecting, in the same app; the next key comes at once, as KeyHold gives back what it kept.
        for late in [0.0, 0.05, 0.3] {
            await reset()
            let a = access3(late: late), t0 = Date()
            var stopped = false
            let o = await Replacer.replace(raw, with: "X", bundleId: "com.apple.TextEdit", target: getpid(), isUntouched: { true },
                                           isInFront: { defer { stopped = true }; return !stopped }, restoreClipboard: false, pid: getpid(), field: { a }, onLateRead: {})
            let took = Date().timeIntervalSince(t0), left = field.selectedRange()
            await key(7)
            await wait(1)
            print("X late \(late), key at once: \(o) after \(String(format: "%.2f", took)) s, selection when it returned \(left), text: \(field.string)")
        }
        // ---- end extra ----
