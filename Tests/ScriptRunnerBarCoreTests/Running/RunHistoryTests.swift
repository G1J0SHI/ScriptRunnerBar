@testable import ScriptRunnerBarCore
import XCTest

final class RunHistoryTests: XCTestCase {
    private func record(_ id: String, _ outcome: RunOutcome = .success, at seconds: TimeInterval = 0) -> RunRecord {
        RunRecord(scriptID: id, outcome: outcome, duration: 1, finishedAt: Date(timeIntervalSince1970: seconds))
    }

    func testASummarySaysWhenHowAndHowLong() {
        let failed = RunRecord(scriptID: "a", outcome: .failure(exitCode: 2), duration: 3, finishedAt: Date(timeIntervalSince1970: 0))
        let summary = failed.summary(now: Date(timeIntervalSince1970: 300))
        XCTAssertTrue(summary.hasPrefix("Last run "), summary)
        XCTAssertTrue(summary.contains("5 minutes ago") && summary.contains("Failed (exit 2)"), summary)
    }

    func testNewestRecordComesFirst() {
        var history = RunHistory()
        history.record(record("/a.sh", at: 1))
        history.record(record("/b.sh", at: 2))

        XCTAssertEqual(history.records.map(\.scriptID), ["/b.sh", "/a.sh"])
    }

    func testLastRecordIsTheMostRecentForThatScript() {
        var history = RunHistory()
        history.record(record("/a.sh", .failure(exitCode: 2), at: 1))
        history.record(record("/b.sh", at: 2))
        history.record(record("/a.sh", .success, at: 3))

        XCTAssertEqual(history.lastRecord(for: "/a.sh")?.outcome, .success)
        XCTAssertNil(history.lastRecord(for: "/never-run.sh"))
    }

    func testRecentScriptIDsAreDistinctNewestFirst() {
        var history = RunHistory()
        for id in ["/a.sh", "/b.sh", "/a.sh", "/c.sh", "/d.sh"] { history.record(record(id)) }

        XCTAssertEqual(history.recentScriptIDs, ["/d.sh", "/c.sh", "/a.sh", "/b.sh"])
    }

    func testHistoryIsCapped() {
        var history = RunHistory()
        for index in 0..<(RunHistory.limit + 5) { history.record(record("/\(index).sh")) }

        XCTAssertEqual(history.records.count, RunHistory.limit)
        XCTAssertEqual(history.records.first?.scriptID, "/\(RunHistory.limit + 4).sh", "the oldest are dropped")
    }

    func testForgetRemovesEveryRecordOfAScript() {
        var history = RunHistory()
        history.record(record("/a.sh"))
        history.record(record("/b.sh"))
        history.record(record("/a.sh"))

        history.forget(scriptID: "/a.sh")

        XCTAssertEqual(history.records.map(\.scriptID), ["/b.sh"])
    }

    func testRoundTripsThroughJSONIncludingFailureCodes() throws {
        var history = RunHistory()
        history.record(record("/a.sh", .failure(exitCode: 127), at: 10))
        history.record(record("/b.sh", .killed, at: 20))

        let decoded = try JSONDecoder().decode(RunHistory.self, from: JSONEncoder().encode(history))

        XCTAssertEqual(decoded, history)
    }
}
