import XCTest
@testable import HearMe

final class DiagnosticsTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("hearme-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        RunMarker.url = dir.appendingPathComponent("running")
        EventLog.url = dir.appendingPathComponent("events.log")
        EventLog.enabled = true
    }

    override func tearDownWithError() throws {
        EventLog.enabled = false
        RunMarker.end()
        try FileManager.default.removeItem(at: dir)
    }

    func testMarkerTellsWhatTheDeadRunWasDoing() {
        XCTAssertNil(RunMarker.begin(bootedAt: .distantPast), "first launch")
        RunMarker.stage("listening")
        XCTAssertEqual(RunMarker.begin(bootedAt: .distantPast), "listening", "it died while listening")
    }

    func testMarkerIsQuietAfterANormalQuitOrARestart() {
        _ = RunMarker.begin(bootedAt: .distantPast)
        RunMarker.end()
        XCTAssertNil(RunMarker.begin(bootedAt: .distantPast), "normal quit")
        RunMarker.stage("listening")
        XCTAssertNil(RunMarker.begin(bootedAt: Date().addingTimeInterval(60)), "the Mac restarted since")
    }

    func testEventsHoldOnlyFixedFields() {
        EventLog.record("transcribed", seconds: 1.25, chars: 12)
        EventLog.record("paste", app: "com.example.app", detail: "not-read")
        let lines = EventLog.contents().split(separator: "\n").map { $0.split(separator: " ").dropFirst().joined(separator: " ") }
        XCTAssertEqual(lines, ["transcribed 1.2s 12chars", "paste not-read app=com.example.app"])
    }

    func testCrashSummaryKeepsNamesOnly() throws {
        let head = #"{"timestamp":"2026-12-23 10:00:00","app_version":"0.3.0"}"#
        let body = """
        {"exception":{"type":"EXC_BAD_ACCESS","signal":"SIGSEGV"},"asi":{"x":["說過的話"]},
         "usedImages":[{"name":"HearMe","path":"/Users/someone/HearMe.app"}],
         "threads":[{"frames":[{"imageIndex":0,"symbol":"idle"}]},
                    {"triggered":true,"frames":[{"imageIndex":0,"symbol":"Transcriber.feed"},{"imageIndex":0,"imageOffset":42}]}]}
        """
        let file = dir.appendingPathComponent("HearMe-1.ips")
        try (head + "\n" + body).write(to: file, atomically: true, encoding: .utf8)
        try "x".write(to: dir.appendingPathComponent("Other-1.ips"), atomically: true, encoding: .utf8)
        XCTAssertEqual(Diagnostics.crashReports(in: dir).map(\.lastPathComponent), ["HearMe-1.ips"])
        let s = Diagnostics.crashSummary(file)
        XCTAssertTrue(s.contains("EXC_BAD_ACCESS SIGSEGV") && s.contains("HearMe Transcriber.feed") && s.contains("HearMe +42"), s)
        XCTAssertFalse(s.contains("說過的話") || s.contains("/Users/") || s.contains("idle"), s)
    }

    func testBrokenCrashReportIsNotACrash() throws {
        let file = dir.appendingPathComponent("HearMe-2.ips")
        try "garbage".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertTrue(Diagnostics.report(summary: ["版本 0.3.0"], crashDir: dir).contains("HearMe-2.ips：讀不到"))
    }
}
