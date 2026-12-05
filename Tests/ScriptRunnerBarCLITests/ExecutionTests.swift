@testable import ScriptRunnerBarCLI
import XCTest

final class ExecutionTests: XCTestCase {
    private func shell(_ command: String) -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", command]
        return process
    }

    func testAScriptThatIgnoresTermIsStillStoppedAtTheTimeout() throws {
        let started = Date()
        let result = try Execution.run(shell("trap '' TERM; sleep 30"), capture: true, forwardSignals: false, timeout: 0.3)
        XCTAssertTrue(result.timedOut)
        XCTAssertLessThan(Date().timeIntervalSince(started), 6, "SIGKILL follows the grace period")
    }

    func testAStopReachesWhatTheScriptStartedToo() throws {
        let result = try Execution.run(shell("sleep 30 & wait"), capture: true, forwardSignals: false, timeout: 0.3)
        XCTAssertTrue(result.timedOut)
        XCTAssertLessThan(result.duration, 6)
    }

    func testABackgroundProcessHoldingThePipeDoesNotHoldUpTheResult() throws {
        let started = Date()
        let result = try Execution.run(shell("sleep 4 & echo done"), capture: true, forwardSignals: false)
        XCTAssertEqual(result.standardOutput, "done\n")
        XCTAssertLessThan(Date().timeIntervalSince(started), 3.5)
    }

    func testRunawayOutputIsCutOffInsteadOfFillingMemory() throws {
        let result = try Execution.run(shell("head -c 12000000 /dev/zero | tr '\\0' a"), capture: true, forwardSignals: false)
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertTrue(result.standardOutput.hasSuffix("\n[output cut off]"))
        XCTAssertLessThan(result.standardOutput.utf8.count, 10_001_000)
    }

    func testOrdinaryOutputAndTheExitCodeArriveUntouched() throws {
        let result = try Execution.run(shell("echo out; echo err >&2; exit 3"), capture: true, forwardSignals: false)
        XCTAssertEqual(result.standardOutput, "out\n")
        XCTAssertEqual(result.standardError, "err\n")
        XCTAssertEqual(result.exitCode, 3)
        XCTAssertFalse(result.timedOut)
    }
}
