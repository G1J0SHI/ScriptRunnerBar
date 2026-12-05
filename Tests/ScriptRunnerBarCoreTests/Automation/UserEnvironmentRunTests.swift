@testable import ScriptRunnerBarCore
import XCTest

/// Real processes: the settings-wide variables and PATH folders reach every script.
@MainActor
final class UserEnvironmentRunTests: XCTestCase {
    func testUserVariablesAndPathApplyToEveryScript() throws {
        let fixture = try ScriptFixture()
        let script = try fixture.makeScript("env.sh", "#!/bin/zsh\nprint -r -- \"$MY_FLAG\"\nprint -r -- \"$PATH\"\n")
        let user = UserEnvironment(extraPath: ["/opt/srb-test-bin"], variables: ["MY_FLAG": "on"])
        let lines = try runToCompletion(script, environment: user).output.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.first, "on")
        XCTAssertTrue(lines.last?.split(separator: ":").contains("/opt/srb-test-bin") == true, lines.last ?? "")
    }

    func testOutputWithoutAFinalNewlineIsKept() throws {
        let fixture = try ScriptFixture()
        let script = try fixture.makeScript("plain.sh", "#!/bin/zsh\nprintf 'no newline at the end'\n")
        XCTAssertEqual(try runToCompletion(script).output, "no newline at the end")
    }
}
