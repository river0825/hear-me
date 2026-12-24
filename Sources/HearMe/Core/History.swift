import Foundation

struct HistoryEntry: Codable, Identifiable {
    var id = UUID()
    var date: Date
    var app: String?
    var mode: String
    var tone: String
    var raw: String
    var output: String
    var audioSeconds: Double
    var transcribeSeconds: Double
    var polishSeconds: Double
    /// The output is a translation, so a fix to it is not a fix to what was heard.
    var translated: Bool?
}

/// Append-only JSONL on disk, kept on this machine only (matches "on-device history").
final class History {
    static let shared = History()
    let url: URL

    init(url: URL? = nil) {
        if let url {
            self.url = url
        } else {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("HearMe", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.url = dir.appendingPathComponent("history.jsonl")
        }
    }

    func append(_ e: HistoryEntry) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard var data = try? enc.encode(e) else { return }
        data.append(0x0A)
        if let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }

    /// The dictation was changed after it was pasted: the same line, not another one. Only among the newest.
    func update(_ id: UUID, _ change: (inout HistoryEntry) -> Void) {
        guard var e = recent(20).first(where: { $0.id == id }), let h = try? FileHandle(forUpdating: url) else { return }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0, tail: UInt64 = 256 * 1024, from = size > tail ? size - tail : 0
        try? h.seek(toOffset: from)
        guard let data = try? h.readToEnd(), let at = data.range(of: Data("\"\(id.uuidString)\"".utf8)) else { return }
        let start = data[..<at.lowerBound].lastIndex(of: 0x0A).map { $0 + 1 } ?? data.startIndex
        guard let end = data[at.upperBound...].firstIndex(of: 0x0A) else { return }
        change(&e)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let line = try? enc.encode(e) else { return }
        // In one write, and only then shorter: a crash in between must not lose what comes after.
        let rest = line + data[end...]
        try? h.seek(toOffset: from + UInt64(start - data.startIndex))
        try? h.write(contentsOf: rest)
        if let now = try? h.offset(), now < size { try? h.truncate(atOffset: now) }
    }

    func recent(_ n: Int) -> [HistoryEntry] {
        // The menu is rebuilt on every state change; read the tail, not months of dictation.
        guard let h = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        let tail: UInt64 = 256 * 1024
        try? h.seek(toOffset: size > tail ? size - tail : 0)
        // A cut in the middle of a character or line only spoils the first line, which fails to decode.
        let text = String(decoding: (try? h.readToEnd()) ?? Data(), as: UTF8.self)
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return text.split(separator: "\n").suffix(n).reversed().compactMap { line in
            try? dec.decode(HistoryEntry.self, from: Data(line.utf8))
        }
    }
}
