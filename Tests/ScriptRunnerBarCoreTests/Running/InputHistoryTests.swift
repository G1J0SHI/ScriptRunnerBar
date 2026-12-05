@testable import ScriptRunnerBarCore
import XCTest

final class InputHistoryTests: XCTestCase {
    func testUpWalksBackwardsAndStopsAtTheOldest() {
        var history = InputHistory()
        ["a", "b", "c"].forEach { history.record($0) }
        XCTAssertEqual(history.previous(current: ""), "c")
        XCTAssertEqual(history.previous(current: ""), "b")
        XCTAssertEqual(history.previous(current: ""), "a")
        XCTAssertEqual(history.previous(current: ""), "a")
    }

    func testDownWalksForwardThenReturnsTheDraft() {
        var history = InputHistory()
        ["a", "b"].forEach { history.record($0) }
        XCTAssertEqual(history.previous(current: "half-typed"), "b")
        XCTAssertEqual(history.previous(current: "ignored"), "a")
        XCTAssertEqual(history.next(), "b")
        XCTAssertEqual(history.next(), "half-typed")
        XCTAssertNil(history.next(), "past the draft there is nothing more")
    }

    func testEmptyHistoryHasNothingToRecall() {
        var history = InputHistory()
        XCTAssertNil(history.previous(current: "x"))
        XCTAssertNil(history.next())
    }

    func testBlankLinesAndImmediateRepeatsAreNotKept() {
        var history = InputHistory()
        ["a", "", "   ", "a", "b", "b"].forEach { history.record($0) }
        XCTAssertEqual(history.previous(current: ""), "b")
        XCTAssertEqual(history.previous(current: ""), "a")
        XCTAssertEqual(history.previous(current: ""), "a")
    }

    func testRecordingStartsTheWalkOverFromTheNewestLine() {
        var history = InputHistory()
        history.record("a")
        _ = history.previous(current: "")
        history.record("b")
        XCTAssertEqual(history.previous(current: ""), "b")
    }

    func testOnlyTheNewestLinesAreKept() {
        var history = InputHistory()
        for number in 0..<(InputHistory.limit + 20) { history.record("line \(number)") }
        var oldest = ""
        while let line = history.previous(current: ""), line != oldest { oldest = line }
        XCTAssertEqual(oldest, "line 20")
    }
}

final class PromptDetectorTests: XCTestCase {
    func testCommonSecretPromptsAreRecognised() {
        let prompts = [
            "Password:", "Password: ", "[sudo] password for jeevan:", "Enter passphrase for key '/Users/me/.ssh/id':",
            "Enter PIN:", "API token:", "Verification code (passcode): ",
        ]
        for prompt in prompts {
            XCTAssertTrue(PromptDetector.asksForSecret("output\n\(prompt)"), prompt)
        }
    }

    func testOrdinaryPromptsAndOutputAreNot() {
        let outputs = [
            "Continue? [y/N]", "Enter your name:", "Password reset complete.", "the password was changed",
            "Password: ok\nnext line", "", "Token expires in 5 minutes",
        ]
        for output in outputs {
            XCTAssertFalse(PromptDetector.asksForSecret(output), output)
        }
    }

    func testOnlyTheLastLineCounts() {
        XCTAssertFalse(PromptDetector.asksForSecret("Password:\nthanks"))
    }
}

final class RunOutcomeHintTests: XCTestCase {
    func testKnownExitCodesExplainThemselves() {
        XCTAssertTrue(RunOutcome.failure(exitCode: 127).hint?.contains("PATH") == true)
        XCTAssertTrue(RunOutcome.failure(exitCode: 126).hint?.contains("chmod +x") == true)
        XCTAssertNotNil(RunOutcome.failure(exitCode: 130).hint)
        XCTAssertNotNil(RunOutcome.failure(exitCode: 137).hint)
    }

    func testOrdinaryFailuresAndSuccessHaveNoHint() {
        XCTAssertNil(RunOutcome.failure(exitCode: 1).hint)
        XCTAssertNil(RunOutcome.success.hint)
        XCTAssertNil(RunOutcome.killed.hint)
    }
}
