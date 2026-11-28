@testable import ScriptRunnerBarCore
import XCTest

final class TerminalCommandTests: XCTestCase {
    func testChangesIntoTheScriptsFolderBeforeRunning() {
        let script = Script(url: URL(fileURLWithPath: "/tmp/my scripts/go.sh"))
        let command = TerminalCommand.shellCommand(for: script, arguments: "--fast")
        XCTAssertEqual(command, "cd '/tmp/my scripts' && '/tmp/my scripts/go.sh' --fast")
    }

    func testBuiltInsStartInTheHomeFolder() throws {
        let tool = try XCTUnwrap(Toolbox.scripts.first)
        let script = Script(builtIn: tool, cachedIn: URL(fileURLWithPath: "/cache"))
        let home = FileManager.default.homeDirectoryForCurrentUser.path

        let command = TerminalCommand.shellCommand(for: script, arguments: "")

        XCTAssertEqual(command, "cd '\(home)' && '\(script.url.path)'")
    }

    func testAppleScriptLiteralEscapesQuotesAndBackslashes() {
        XCTAssertEqual(TerminalCommand.literal(#"say "hi" \o/"#), #""say \"hi\" \\o/""#)
    }

    func testAppleScriptCompiles() throws {
        let source = TerminalCommand.appleScript(
            for: Script(url: URL(fileURLWithPath: #"/tmp/we"ird\path/x.sh"#)),
            arguments: #"--name "Jo""#
        )
        // osacompile parses without running, so no Terminal window opens.
        let output = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("srb-\(UUID().uuidString).scpt")
        defer { try? FileManager.default.removeItem(at: output) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osacompile")
        process.arguments = ["-e", source, "-o", output.path]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, source)
    }
}
