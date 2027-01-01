import Foundation

/// A copy of the user's words from before a version first ran, next to the files themselves and on this Mac only.
enum WordsBackup {
    /// True when there is a copy, or nothing to copy. `dictionary` is in the settings and not in a file, so it is
    /// written out, one word a line: that can be pasted back in as it is.
    @discardableResult
    static func make(before version: String, dictionary: [String], in folder: URL = LearnedStore.folder()) -> Bool {
        let fm = FileManager.default
        let all = folder.appendingPathComponent("backups", isDirectory: true), place = all.appendingPathComponent("before-\(version)", isDirectory: true)
        let files = ["corrections.json", "learned.json"].filter { fm.fileExists(atPath: folder.appendingPathComponent($0).path) }
        guard !fm.fileExists(atPath: place.path), !files.isEmpty || !dictionary.isEmpty else { return true }
        // Under another name until it is complete.
        let part = all.appendingPathComponent("unfinished-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: part, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            for f in files { try Data(contentsOf: folder.appendingPathComponent(f)).write(to: part.appendingPathComponent(f)) }
            if !dictionary.isEmpty { try Data((dictionary.joined(separator: "\n") + "\n").utf8).write(to: part.appendingPathComponent("dictionary.txt")) }
            for f in try fm.contentsOfDirectory(atPath: part.path) { try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: part.appendingPathComponent(f).path) }
            try fm.moveItem(at: part, to: place)
            return true
        } catch {
            try? fm.removeItem(at: part)
            return false
        }
    }
}
