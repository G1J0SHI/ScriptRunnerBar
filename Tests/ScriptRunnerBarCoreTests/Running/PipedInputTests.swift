@testable import ScriptRunnerBarCore
import XCTest

/// Sending one run's output to another script: the text arrives on standard input, whole, and then ends.
@MainActor
final class PipedInputTests: XCTestCase {
    private var fixture: ScriptFixture!

    override func setUp() async throws {
        try await super.setUp()
        fixture = try ScriptFixture()
    }

    override func tearDown() async throws {
        fixture = nil
        try await super.tearDown()
    }

    func testTheScriptReadsTheTextAndSeesItEnd() throws {
        let script = try fixture.makeScript("upper.sh", "#!/bin/zsh\necho \"input: $SRB_INPUT\"\ntr a-z A-Z\necho done")
        let result = try run(script, input: "first line\nsecond ✓ line\n")
        XCTAssertEqual(result.outcome, .success)
        XCTAssertEqual(result.output, "input: stdin\nFIRST LINE\nSECOND ✓ LINE\ndone\n")
    }

    func testATextBiggerThanThePipeBufferArrivesWhole() throws {
        let line = String(repeating: "x", count: 99) + "\n"
        let text = String(repeating: line, count: 5000)
        let script = try fixture.makeScript("count.sh", "#!/bin/zsh\nwc -c | tr -d ' '")
        let result = try run(script, input: text)
        XCTAssertEqual(result.output.trimmingCharacters(in: .whitespacesAndNewlines), "\(text.utf8.count)")
    }

    func testAScriptThatIgnoresItsInputDoesNotHangOrCrashTheApp() throws {
        let script = try fixture.makeScript("ignore.sh", "#!/bin/zsh\necho ignored")
        let result = try run(script, input: String(repeating: "y\n", count: 200_000))
        XCTAssertEqual(result.outcome, .success)
        XCTAssertEqual(result.output, "ignored\n")
    }

    func testWithoutInputThereIsNoFlag() throws {
        let script = try fixture.makeScript("flag.sh", "#!/bin/zsh\necho \"[${SRB_INPUT-}]\"")
        let result = try run(script, input: nil)
        XCTAssertEqual(result.output, "[]\n")
    }

    func testAPipedRunTakesNoTypedInput() throws {
        let script = try fixture.makeScript("wait.sh", "#!/bin/zsh\ncat >/dev/null")
        let coordinator = RunCoordinator()
        let finished = expectation(description: "finished")
        let run = try coordinator.start(script, arguments: "", input: "text", onOutput: { _ in }, onFinish: { _, _ in finished.fulfill() })
        XCTAssertFalse(run.acceptsInput, "the input bar would type into a pipe that's already been given its text")
        wait(for: [finished], timeout: 15)
    }

    private func run(_ script: Script, input: String?) throws -> (outcome: RunOutcome, output: String) {
        let coordinator = RunCoordinator()
        let finished = expectation(description: "finished")
        var output = "", outcome: RunOutcome?
        try coordinator.start(script, arguments: "", input: input, onOutput: { output += $0.plainText }, onFinish: { result, _ in
            outcome = result
            finished.fulfill()
        })
        wait(for: [finished], timeout: 20)
        return try (XCTUnwrap(outcome), output)
    }
}
