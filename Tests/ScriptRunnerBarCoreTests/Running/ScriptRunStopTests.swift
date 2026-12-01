@testable import ScriptRunnerBarCore
import XCTest

@MainActor
final class ScriptRunStopTests: XCTestCase {
    private var fixture: ScriptFixture!
    private var sleepSeconds = 0

    override func setUp() async throws {
        try await super.setUp()
        fixture = try ScriptFixture()
        sleepSeconds = Int.random(in: 600...9000)
    }

    override func tearDown() async throws {
        _ = try? Self.shell("/usr/bin/pkill", ["-KILL", "-f", "sleep \(sleepSeconds)"])
        fixture = nil
        try await super.tearDown()
    }

    func testStopEndsTheProcessesTheScriptStarted() throws {
        let script = try fixture.makeScript("child.sh", "#!/bin/zsh\necho ready\nsleep \(sleepSeconds)\necho never")
        let result = try run(script, stopping: true)

        XCTAssertEqual(result.outcome, .killed)
        XCTAssertLessThan(result.seconds, 3, "Stop must not wait for the child to finish")
        XCTAssertFalse(result.output.contains("never"))
        try assertNoSleepLeft()
    }

    func testAScriptThatIgnoresTerminateIsKilledAfterAGracePeriod() throws {
        let script = try fixture.makeScript("stubborn.sh", "#!/bin/zsh\ntrap '' TERM\necho ready\nsleep \(sleepSeconds)\necho never")
        let result = try run(script, stopping: true)

        XCTAssertEqual(result.outcome, .killed)
        XCTAssertLessThan(result.seconds, 3 + ScriptRun.stopGracePeriod)
        try assertNoSleepLeft()
    }

    func testKillAfterStopDoesNotWaitOutTheGracePeriod() throws {
        let script = try fixture.makeScript("stubborn.sh", "#!/bin/zsh\ntrap '' TERM\necho ready\nsleep \(sleepSeconds)")
        let result = try run(script, stopping: true) { $0.kill() }

        XCTAssertEqual(result.outcome, .killed)
        XCTAssertLessThan(result.seconds, ScriptRun.stopGracePeriod)
    }

    /// Closing a tab or Stop All right after Stop calls stop() again; that
    /// must not kill a script that's still cleaning up.
    func testStoppingTwiceStillAllowsTheGracePeriod() throws {
        let script = try fixture.makeScript("stubborn.sh", "#!/bin/zsh\ntrap '' TERM\necho ready\nsleep \(sleepSeconds)")
        let result = try run(script, stopping: true) { $0.stop() }

        XCTAssertEqual(result.outcome, .killed)
        XCTAssertGreaterThanOrEqual(result.seconds, ScriptRun.stopGracePeriod - 0.3)
    }

    /// The app is gone before a grace-period SIGKILL could fire, so quitting
    /// waits briefly itself, then kills what ignored the request.
    func testStoppingBeforeQuitKillsWhatIgnoresTerminate() throws {
        let script = try fixture.makeScript("stubborn.sh", "#!/bin/zsh\ntrap '' TERM\necho ready\nsleep \(sleepSeconds)")
        let coordinator = RunCoordinator()
        let ready = expectation(description: "ready")
        var output = ""
        try coordinator.start(script, arguments: "", onOutput: { text in
            output += text.plainText
            if output.contains("ready") { ready.fulfill() }
        }, onFinish: { _, _ in })
        wait(for: [ready], timeout: 15)

        let started = ContinuousClock.now
        coordinator.stopAllBeforeQuit(patience: .milliseconds(300))

        XCTAssertLessThan(ContinuousClock.now - started, .seconds(1), "it doesn't wait out the grace period")
        try assertNoSleepLeft()
    }

    /// The child keeps the output pipe open after the shell exits; waiting
    /// for the pipe to close would freeze the app until the child ends.
    func testAScriptThatLeavesAProcessRunningStillFinishesPromptly() throws {
        let script = try fixture.makeScript("daemon.sh", "#!/bin/zsh\necho started\nsleep \(sleepSeconds) &\necho done")
        let result = try run(script)

        XCTAssertEqual(result.outcome, .success)
        XCTAssertLessThan(result.seconds, 3)
        XCTAssertTrue(result.output.contains("started"))
        XCTAssertTrue(result.output.contains("done"))
    }

    func testAFailedLaunchLeavesNoHandlersBehind() throws {
        let script = try fixture.makeScript("ok.sh", "#!/bin/zsh\necho hi")
        try FileManager.default.removeItem(at: script.url.deletingLastPathComponent())
        let run = ScriptRun(script: script, arguments: "")

        XCTAssertThrowsError(try run.start())
        XCTAssertFalse(run.hasHandlersInstalled)
    }

    /// A character split across two writes shows a lost or late chunk as U+FFFD.
    /// Repeated because it's a race with the exit.
    func testOutputIsCompleteAndInOrderWhenTheRunFinishes() throws {
        let script = try fixture.makeScript("tail.sh", "#!/bin/zsh\nprintf 'caf\\xc3'\nsleep 0.05\nprintf '\\xa9 ok'")
        for attempt in 1...25 {
            let output = try run(script).output
            XCTAssertEqual(output, "caf\u{00E9} ok", "attempt \(attempt)")
            if output != "caf\u{00E9} ok" { break }
        }
    }

    // MARK: - Helpers

    private struct Result {
        let output: String
        let outcome: RunOutcome
        let seconds: TimeInterval
    }

    /// `stopping` waits for "ready" (a login shell is slow to start); `seconds` counts from then.
    private func run(_ script: Script, stopping: Bool = false, thenAfterStop: ((ScriptRun) -> Void)? = nil) throws -> Result {
        let run = ScriptRun(script: script, arguments: "")
        let finished = expectation(description: "finished")
        var output = ""
        var outcome: RunOutcome?
        var started = Date()
        run.onOutput = { [weak run] text in
            output += text.plainText
            guard stopping, output.contains("ready"), let run, !run.wasStopped else { return }
            started = Date()
            run.stop()
            if let thenAfterStop { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { thenAfterStop(run) } }
        }
        run.onFinish = {
            outcome = $0
            finished.fulfill()
        }

        try run.start()
        wait(for: [finished], timeout: 15)
        return try Result(output: output, outcome: XCTUnwrap(outcome), seconds: Date().timeIntervalSince(started))
    }

    private func assertNoSleepLeft(file: StaticString = #filePath, line: UInt = #line) throws {
        let deadline = Date().addingTimeInterval(ScriptRun.stopGracePeriod + 2)
        while Date() < deadline {
            if try Self.shell("/usr/bin/pgrep", ["-f", "sleep \(sleepSeconds)"]).status != 0 { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTFail("the script's sleep \(sleepSeconds) is still running", file: file, line: line)
    }

    private static func shell(_ path: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = pipe
        try process.run()
        let output = try String(decoding: pipe.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, output)
    }
}
