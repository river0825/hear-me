import AppKit
import SwiftUI

/// Pictures of everything about the user's words, with made-up ones.
extension UIRender {
    private static func line(_ heard: String, _ written: String, back: Bool = false, stopped: Bool = false) -> WordLine {
        let s = MyWords.Swap(heard: heard, written: written)
        return WordLine(swap: s, back: back ? .init(swap: s, stopped: stopped) : nil)
    }

    static func words(_ pipeline: Pipeline, _ settings: Settings, _ notch: Bool, to dir: URL) throws -> [URL] {
        var written: [URL] = []
        let all = [line("時光部", "拾光簿"), line("界麵", "介面"), line("清盤計畫", "青磐計畫"), line("密等件", "冪等鍵"), line("New Vora", "Nuvora"), line("物領", "霧嶺")]
        let long = line("南港展覽館二號會場的導覽員培訓手則", "南港展覽館二號會場的導覽員培訓守則")
        func state(_ name: String, _ lines: [WordLine], pasted: Bool = true, language: OutputLanguage = .same, edit: (inout PasteReport) -> Void = { _ in }, busy: Set<String> = []) throws {
            let text = lines.map { $0.back == nil ? $0.swap.written : $0.swap.heard }.joined(separator: "、") + "明天要用。"
            let v = Pasted.Version(tone: .general, language: language, base: text, text: language == .same ? text : "The Glimmerbook event is on Saturday.")
            pipeline.pasted = Pasted(raw: text, localeId: "zh_TW", bundleId: "a.b", appName: nil, first: v, shown: v, isPasted: pasted, words: lines)
            var r = PasteReport()
            r.showsWords = true
            edit(&r)
            (pipeline.isPasting, pipeline.exchanging) = (!busy.isEmpty, busy)
            pipeline.debugSet(state: pasted ? .done(v.text) : .notPasted(v.text, noPermission: false), finalText: "", volatileText: "", report: r)
            written.append(try hud(pipeline, settings, notch, to: dir.appendingPathComponent("words-hud-\(name).png")))
        }
        try state("one", [all[0]])
        try state("three", Array(all.prefix(3)))
        try state("four", Array(all.prefix(4)))
        try state("six", all)
        try state("six-back", all.enumerated().map { $0.offset == 4 ? line("New Vora", "Nuvora", back: true) : $0.element })
        try state("six-all-back", all.map { line($0.swap.heard, $0.swap.written, back: true) })
        try state("one-back", [line("時光部", "拾光簿", back: true)])
        try state("three-one-back", [all[0], line("界麵", "介面", back: true), all[2]])
        try state("second-back", [line("時光布", "拾光簿", back: true, stopped: true)])
        try state("busy", [all[0]], busy: ["拾光簿"])
        try state("long", [long])
        try state("translated", [all[0]], language: .english) { ($0.translated, $0.language) = (true, "英文") }
        try state("not-polished", Array(all.prefix(3))) { $0.fallback = .notPolished }
        try state("not-pasted", [all[0]], pasted: false)
        try state("not-pasted-back", [line("時光部", "拾光簿", back: true)], pasted: false)
        try state("news", []) { $0.isWordsNews = true }
        pipeline.pasted = nil
        for (name, why) in [("moved", Replacer.Outcome.moved), ("terminal", .terminal), ("unsure", .unsure), ("no-permission", .noPermission)] {
            pipeline.debugSet(state: .notice(.wordsOnClipboard(why, back: true, then: "以後聽到「時光部」不會再換。")), finalText: "", volatileText: "")
            written.append(try hud(pipeline, settings, notch, to: dir.appendingPathComponent("words-hud-cannot-\(name).png")))
        }
        return written
    }

    /// The window and the part of the settings, each with its own files in `dir`.
    static func wordsWindow(to dir: URL) throws -> [URL] {
        let now = Date(), day: TimeInterval = 86_400, notes = "com.apple.Notes", mail = "com.apple.mail"
        // A new folder each time: what the last run learned must not be counted again.
        let files = FileManager.default.temporaryDirectory.appendingPathComponent("hearme-render-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: files) }
        func store(_ name: String, _ full: Bool, broken: Bool = false) throws -> MyWords {
            let s = Settings(defaults: UserDefaults(suiteName: "hearme-render-\(UUID().uuidString)")!)
            let c = CorrectionStore(url: files.appendingPathComponent("demo-\(name)-corrections.json")), l = files.appendingPathComponent("demo-\(name)-learned.json")
            if broken { try Data("?".utf8).write(to: l) }
            let w = MyWords(settings: s, corrections: c, learned: LearnedStore(url: l))
            guard full else { return w }
            s.sawWordsNews()
            s.dictionary = ["燈河書屋", "GPT 5"]
            for (a, b) in [("界麵", "介面"), ("介麵", "介面"), ("或與真", "霍雨蓁"), ("霍宇真", "霍雨蓁"), ("霍雨真", "霍雨蓁")] where !c.items.contains(where: { $0.wrong == a }) { c.learn(wrong: a, right: b) }
            w.start(now: now.addingTimeInterval(-5 * day))
            for _ in 0..<2 { w.learned.edited(old: "時光部的活動門票", new: "拾光簿的活動門票", app: notes, now: now.addingTimeInterval(-day)) }
            w.learned.fixed(old: "寄給霍宇真的報價單", new: "寄給霍雨蓁的報價單", app: mail, now: now)
            w.learned.takenBack(heard: "時光布", written: "拾光簿")
            for d in [3.0, 2, 0] {
                for _ in 0..<2 { w.learned.said("密燈件的活動門票", app: notes, now: now.addingTimeInterval(-d * day)) }
                w.learned.said("蜜等劍的活動門票", app: notes, now: now.addingTimeInterval(-d * day))
            }
            w.learned.edited(old: "晴川社那邊", new: "青川舍那邊", app: notes, now: now)
            w.learned.said("物瓴那邊怎麼樣", app: notes, now: now.addingTimeInterval(-day))
            w.wasPut([.init(heard: "時光部", written: "拾光簿")])
            return w
        }
        var written: [URL] = []
        func window(_ name: String, _ w: MyWords, _ set: (MyWordsModel) -> Void = { _ in }) throws {
            let m = MyWordsModel(words: w)
            set(m)
            written.append(try snapshot(NSHostingView(rootView: MyWordsView(model: m).frame(height: 530).background(Color(nsColor: .windowBackgroundColor))), to: dir.appendingPathComponent("words-\(name).png")))
        }
        let full = try store("full", true), none = try store("none", false), broken = try store("broken", false, broken: true)
        try window("known", full)
        try window("edit", full) { m in if let r = m.words.rows.first(where: { $0.text == "拾光簿" }) { m.edit(r) } }
        try window("asked", full) { $0.tab = .asked; $0.showsCounting = true }
        try window("not-found", full) { $0.search = "霧嶺" }
        try window("too-short", full) { $0.newWord = "書"; $0.add() }
        try window("empty", none)
        try window("asked-empty", none) { $0.tab = .asked }
        try window("broken", broken)
        func settings(_ name: String, _ w: MyWords) throws {
            written.append(try snapshot(NSHostingView(rootView: SettingsView(w, height: 1800)), to: dir.appendingPathComponent("\(name).png")))
        }
        try settings("settings", full)
        try settings("settings-not-told", none)
        full.settings.learnsWords = false
        try window("off", full)
        try settings("settings-off", full)
        try window("deleted", full) { m in m.delete(m.rows[0]) }
        return written
    }
}
