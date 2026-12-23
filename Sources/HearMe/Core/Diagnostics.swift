import Foundation

/// A small file that exists while the app is running, holding what it was doing. If it is still there at the
/// next launch, the previous run did not end normally.
enum RunMarker {
    static var url = Log.fileURL.deletingLastPathComponent().appendingPathComponent("HearMe.running")
    private static var active = false

    /// Call once at launch. Returns what the previous run was doing when it died; nil if it ended normally or
    /// the Mac has restarted since (a power cut is not a crash).
    static func begin(bootedAt: Date = bootTime()) -> String? {
        active = true
        let parts = ((try? String(contentsOf: url, encoding: .utf8)) ?? "").split(separator: " ").map(String.init)
        stage("idle")
        guard parts.count == 2, let written = ISO8601DateFormatter().date(from: parts[1]), written >= bootedAt else { return nil }
        return parts[0]
    }

    /// Does nothing in command-line runs, which never call `begin`.
    static func stage(_ name: StaticString) {
        guard active else { return }
        try? Data("\(name) \(ISO8601DateFormatter().string(from: Date()))".utf8).write(to: url)
    }

    static func end() {
        active = false
        try? FileManager.default.removeItem(at: url)
    }

    static func bootTime() -> Date {
        var tv = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &tv, &size, nil, 0) == 0 else { return .distantPast }
        return Date(timeIntervalSince1970: TimeInterval(tv.tv_sec))
    }
}

/// The only log that leaves the Mac, and only when the user exports it. Every field is a fixed name, a number,
/// a bundle id or an error code, so dictated text cannot get in: `StaticString` rejects anything built at run time.
enum EventLog {
    static var url = Log.fileURL.deletingLastPathComponent().appendingPathComponent("HearMe-events.log")
    private static let queue = DispatchQueue(label: "hearme.events")
    /// Off in command-line runs and tests.
    static var enabled = false

    static func record(_ name: StaticString, seconds: Double? = nil, chars: Int? = nil, app: String? = nil,
                       error: Error? = nil, detail: StaticString? = nil) {
        guard enabled else { return }
        var line = "\(ISO8601DateFormatter().string(from: Date())) \(name)"
        if let detail { line += " \(detail)" }
        if let seconds { line += String(format: " %.1fs", seconds) }
        if let chars { line += " \(chars)chars" }
        if let app { line += " app=\(app)" }
        if let e = error as NSError? { line += " error=\(e.domain)#\(e.code)" }
        queue.async {
            var old = (try? Data(contentsOf: url)) ?? Data()
            if old.count > 200_000 { old = Data(old.suffix(100_000).drop { $0 != 0x0A }.dropFirst()) }
            old.append(Data((line + "\n").utf8))
            try? old.write(to: url)
        }
    }

    static func contents() -> String { queue.sync { (try? String(contentsOf: url, encoding: .utf8)) ?? "" } }
}

/// What a developer needs to find a crash, with nothing the user said in it. Plain text the user can read first.
enum Diagnostics {
    static let crashDir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Logs/DiagnosticReports")

    static func fileName(at date: Date = Date()) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd-HHmm"
        return "HearMe-診斷-\(f.string(from: date)).txt"
    }

    static func report(summary: [String], crashDir: URL = crashDir) -> String {
        let crashes = crashReports(in: crashDir).prefix(10).map { crashSummary($0) }
        return """
        Hear Me 診斷資料
        不含你說的話、剪貼簿、字典與更正。

        [系統]
        \(summary.joined(separator: "\n"))

        [當機報告]
        \(crashes.isEmpty ? "沒有" : crashes.joined(separator: "\n\n"))

        [事件]
        \(EventLog.contents())
        """
    }

    static func crashReports(in dir: URL = crashDir) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        return files.filter { $0.lastPathComponent.hasPrefix("HearMe") && $0.pathExtension == "ips" }.sorted { date($0) > date($1) }
    }

    /// Exception type and the function names of the crashed thread; everything else in the report stays out.
    static func crashSummary(_ url: URL) -> String {
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let parts = text.split(separator: "\n", maxSplits: 1)
        func json(_ s: Substring) -> [String: Any] { (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:] }
        guard parts.count == 2 else { return "\(url.lastPathComponent)：讀不到" }
        let head = json(parts[0]), body = json(parts[1])
        let exception = body["exception"] as? [String: Any] ?? [:]
        let images = body["usedImages"] as? [[String: Any]] ?? []
        func frames(_ raw: Any?) -> [String] {
            (raw as? [[String: Any]] ?? []).prefix(40).map { f in
                let i = f["imageIndex"] as? Int ?? -1
                let image = images.indices.contains(i) ? images[i]["name"] as? String ?? "?" : "?"
                return "  \(image) \(f["symbol"] as? String ?? "+\(f["imageOffset"] as? Int ?? 0)")"
            }
        }
        let threads = body["threads"] as? [[String: Any]] ?? []
        let crashed = threads.first { $0["triggered"] as? Bool == true }
        var lines = ["\(head["timestamp"] as? String ?? "?") 版本 \(head["app_version"] as? String ?? "?") \(exception["type"] as? String ?? "?") \(exception["signal"] as? String ?? "")"]
        lines += frames(crashed?["frames"])
        let thrown = frames(body["lastExceptionBacktrace"])
        if !thrown.isEmpty { lines += ["  丟出例外的位置："] + thrown }
        return lines.joined(separator: "\n")
    }
}
