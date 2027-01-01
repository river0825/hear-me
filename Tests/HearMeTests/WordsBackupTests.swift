import XCTest
@testable import HearMe

/// The first start of a version keeps a copy of the user's words from before it could change any.
final class WordsBackupTests: XCTestCase {
    private var folder: URL!
    private func read(_ version: String, _ name: String) -> String? {
        try? String(contentsOf: folder.appendingPathComponent("backups/before-\(version)/\(name)"), encoding: .utf8)
    }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("hearme-backup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func testTheFirstStartKeepsACopyAndLaterOnesLeaveItAlone() throws {
        let file = folder.appendingPathComponent("corrections.json")
        try "before".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertTrue(WordsBackup.make(before: "0.7.0", dictionary: ["拾光簿", "Nuvora"], in: folder))
        XCTAssertEqual(read("0.7.0", "corrections.json"), "before")
        XCTAssertEqual(read("0.7.0", "dictionary.txt"), "拾光簿\nNuvora\n")
        XCTAssertNil(read("0.7.0", "learned.json"))

        try "after".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertTrue(WordsBackup.make(before: "0.7.0", dictionary: [], in: folder))
        XCTAssertEqual(read("0.7.0", "corrections.json"), "before")
        XCTAssertEqual(read("0.7.0", "dictionary.txt"), "拾光簿\nNuvora\n")
        XCTAssertTrue(WordsBackup.make(before: "0.7.1", dictionary: [], in: folder))
        XCTAssertEqual(read("0.7.1", "corrections.json"), "after")

        let mode = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("backups/before-0.7.0/dictionary.txt").path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
    }

    func testNothingToKeepMakesNoFolder() {
        XCTAssertTrue(WordsBackup.make(before: "0.7.0", dictionary: [], in: folder))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("backups").path))
    }

    /// Half a copy must not look like a whole one.
    func testAFailedCopyIsTriedAgain() throws {
        let file = folder.appendingPathComponent("corrections.json")
        try "before".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        XCTAssertFalse(WordsBackup.make(before: "0.7.0", dictionary: ["拾光簿"], in: folder))
        XCTAssertNil(read("0.7.0", "dictionary.txt"))
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        XCTAssertTrue(WordsBackup.make(before: "0.7.0", dictionary: ["拾光簿"], in: folder))
        XCTAssertEqual(read("0.7.0", "corrections.json"), "before")
    }
}
