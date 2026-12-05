@testable import ScriptRunnerBarCore
import XCTest

final class OutputMarkdownTests: XCTestCase {
    func testACommandOutputAndOutcomeAreFencedAndSummarised() {
        let text = OutputMarkdown.format(command: "~/Scripts/build.sh --fast", output: "compiling\ndone\n", outcome: .success, duration: 3.2)
        XCTAssertEqual(text, """
        ```sh
        $ ~/Scripts/build.sh --fast
        compiling
        done
        ```

        Succeeded in 3.2s

        """)
    }

    func testAFailureSaysWhichExitCode() {
        let text = OutputMarkdown.format(command: "x", output: "boom", outcome: .failure(exitCode: 2), duration: 61)
        XCTAssertTrue(text.hasSuffix("Failed (exit 2) in 1m 01s\n"))
    }

    func testARunStillGoingHasNoOutcomeLine() {
        let text = OutputMarkdown.format(command: "x", output: "partial", outcome: nil, duration: nil)
        XCTAssertEqual(text, "```sh\n$ x\npartial\n```\n")
    }

    func testNoOutputStillGivesAValidBlock() {
        XCTAssertEqual(OutputMarkdown.format(command: "x", output: "\n\n", outcome: nil, duration: nil), "```sh\n$ x\n```\n")
    }

    func testBackticksInTheOutputCannotCloseTheFence() {
        let text = OutputMarkdown.format(command: "x", output: "```swift\nlet a = 1\n```", outcome: nil, duration: nil)
        XCTAssertTrue(text.hasPrefix("````sh\n"))
        XCTAssertTrue(text.hasSuffix("\n````\n"))
    }
}

final class TypicalDurationTests: XCTestCase {
    private func history(_ durations: [TimeInterval], outcome: RunOutcome = .success, script: String = "a") -> RunHistory {
        var history = RunHistory()
        for duration in durations.reversed() { history.record(RunRecord(scriptID: script, outcome: outcome, duration: duration)) }
        return history
    }

    func testTheMedianOfSuccessfulRunsIsTypical() {
        XCTAssertEqual(history([10, 50, 30]).typicalDuration(for: "a"), 30)
        XCTAssertEqual(history([10, 20, 30, 40]).typicalDuration(for: "a"), 25)
    }

    func testTooFewRunsSayNothing() {
        XCTAssertNil(history([10, 20]).typicalDuration(for: "a"))
        XCTAssertNil(RunHistory().typicalDuration(for: "a"))
    }

    func testFailuresAndOtherScriptsDoNotCount() {
        XCTAssertNil(history([1, 1, 1], outcome: .failure(exitCode: 1)).typicalDuration(for: "a"))
        XCTAssertNil(history([1, 1, 1], script: "b").typicalDuration(for: "a"))
    }

    func testOnlyTheMostRecentRunsCount() {
        let old = [Double](repeating: 1000, count: 30)
        let recent = [Double](repeating: 5, count: RunHistory.typicalSampleSize)
        XCTAssertEqual(history(recent + old).typicalDuration(for: "a"), 5)
    }

    func testSlowNeedsToBeWellPastUsual() {
        XCTAssertFalse(RunHistory.isSlow(elapsed: 3, typical: 1), "3 s against 1 s is not news")
        XCTAssertFalse(RunHistory.isSlow(elapsed: 50, typical: 30))
        XCTAssertTrue(RunHistory.isSlow(elapsed: 100, typical: 30))
        XCTAssertTrue(RunHistory.isSlow(elapsed: 700, typical: 300))
    }
}
