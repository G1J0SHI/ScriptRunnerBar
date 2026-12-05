import Foundation
import Synchronization
import XCTest

/// The command line the way you meet it: in a terminal. `/usr/bin/script` gives it a real one, with a foreground group
/// and Control-C, which pipes never have.
final class CLITerminalTests: XCTestCase {
    private struct Session {
        let output: String
        let exitCode: Int?
    }

    private func session(_ fixture: CLIFixture, _ arguments: [String], waitFor marker: String, thenType keys: String) throws -> Session {
        let quoted = ([CLIFixture.binary.path] + arguments).map { "'\($0)'" }.joined(separator: " ")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
        process.arguments = ["-q", "/dev/null", "/bin/zsh", "-c", "\(quoted); echo EXIT:$?"]
        var environment = ProcessInfo.processInfo.environment
        environment["SRB_SCRIPTS_DIR"] = fixture.directory.path
        environment["SRB_DEFAULTS_SUITE"] = fixture.suite
        environment["SRB_DATA_DIR"] = fixture.dataDirectory.path
        process.environment = environment

        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        let collected = Mutex(Data())
        output.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            collected.withLock { $0.append(chunk) }
        }
        try process.run()

        func text() -> String { String(decoding: collected.withLock { $0 }, as: UTF8.self) }
        let deadline = Date().addingTimeInterval(10)
        while !text().contains(marker), process.isRunning, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        input.fileHandleForWriting.write(Data(keys.utf8))
        while process.isRunning, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        if process.isRunning { process.terminate() }
        process.waitUntilExit()
        Thread.sleep(forTimeInterval: 0.1)
        output.fileHandleForReading.readabilityHandler = nil

        let result = text()
        let code = result.components(separatedBy: "EXIT:").last.flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return Session(output: result, exitCode: code)
    }

    func testAScriptCanReadWhatYouTypeAtTheKeyboard() throws {
        let fixture = try CLIFixture()
        try fixture.script("asker.sh", "#!/bin/zsh\nread -r \"name?name: \"\necho \"hello $name\"\n")
        let result = try session(fixture, ["run", "asker"], waitFor: "name:", thenType: "Ada\n")
        XCTAssertTrue(result.output.contains("hello Ada"), result.output)
        XCTAssertEqual(result.exitCode, 0, result.output)
    }

    func testYesAtThePromptRunsAScriptThatConfirms() throws {
        let fixture = try CLIFixture()
        try fixture.script("deploy.sh", "#!/bin/zsh\n# @confirm: Really deploy?\necho deployed\n")
        let result = try session(fixture, ["run", "deploy"], waitFor: "[y/N]", thenType: "y\n")
        XCTAssertTrue(result.output.contains("Really deploy?"), result.output)
        XCTAssertTrue(result.output.contains("deployed"), result.output)
        XCTAssertEqual(result.exitCode, 0, result.output)
    }

    func testAnythingButYesAtThePromptCancels() throws {
        let fixture = try CLIFixture()
        try fixture.script("deploy.sh", "#!/bin/zsh\n# @confirm: Really deploy?\ntouch '\(fixture.path("RAN"))'\n")
        let result = try session(fixture, ["run", "deploy"], waitFor: "[y/N]", thenType: "\n")
        XCTAssertTrue(result.output.contains("Cancelled"), result.output)
        XCTAssertEqual(result.exitCode, 1, result.output)
        XCTAssertFalse(fixture.exists("RAN"))
    }

    func testControlCReachesTheScriptThatIsRunning() throws {
        let fixture = try CLIFixture()
        try fixture.script("waiter.sh", "#!/bin/zsh\ntrap 'echo got-INT; exit 130' INT\necho started\nsleep 30\n")
        let result = try session(fixture, ["run", "waiter"], waitFor: "started", thenType: "\u{03}")
        XCTAssertTrue(result.output.contains("got-INT"), result.output)
        XCTAssertEqual(result.exitCode, 130, result.output)
    }

    func testEachStepOfAChainGetsTheTerminalInTurn() throws {
        let fixture = try CLIFixture()
        try fixture.script("one.sh", "#!/bin/zsh\necho first\n")
        try fixture.script("two.sh", "#!/bin/zsh\ntrap 'echo got-INT; exit 130' INT\necho second\nsleep 30\n")
        _ = try fixture.run(["chain", "add", "pair", "one", "two"])
        let result = try session(fixture, ["chain", "run", "pair"], waitFor: "second", thenType: "\u{03}")
        XCTAssertTrue(result.output.contains("got-INT"), "each step gets the terminal in turn\n\(result.output)")
    }
}
