@testable import ScriptRunnerBarCore
import XCTest

final class ShellCommandTests: XCTestCase {
    func testEnvironmentPrependsTheHomebrewFolders() {
        let environment = ShellCommand.environment(from: ["PATH": "/usr/bin:/bin", "HOME": "/Users/x"])

        XCTAssertEqual(
            environment["PATH"],
            "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin"
        )
        XCTAssertEqual(environment["HOME"], "/Users/x", "everything else passes through untouched")
    }

    func testEnvironmentDoesNotDuplicateFoldersAlreadyPresent() {
        let environment = ShellCommand.environment(from: ["PATH": "/usr/local/bin:/usr/bin"])
        XCTAssertEqual(environment["PATH"], "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin")
    }

    func testEnvironmentCopesWithNoPATHAtAll() {
        let environment = ShellCommand.environment(from: [:])
        XCTAssertEqual(environment["PATH"], "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin")
    }

    func testEnvironmentProvidesATerminalTypeWhenMissing() {
        XCTAssertEqual(ShellCommand.environment(from: [:])["TERM"], "xterm-256color")
    }

    func testEnvironmentKeepsAnExistingTerminalType() {
        XCTAssertEqual(ShellCommand.environment(from: ["TERM": "vt100"])["TERM"], "vt100")
    }

    func testEnvironmentProvidesAUTF8LanguageWhenMissing() {
        XCTAssertEqual(ShellCommand.environment(from: [:])["LANG"], "en_US.UTF-8")
        XCTAssertEqual(ShellCommand.environment(from: ["LANG": "de_DE.UTF-8"])["LANG"], "de_DE.UTF-8")
    }

    func testRunsAsALoginShellSoProfilePATHIsLoaded() {
        let arguments = ShellCommand.arguments(for: "echo hi")
        XCTAssertEqual(arguments.prefix(2), ["-l", "-c"])
        XCTAssertTrue(arguments[2].hasSuffix("; echo hi"), arguments[2])
    }

    func testQuotesAPlainPath() {
        XCTAssertEqual(ShellCommand.quote("/tmp/a.sh"), "'/tmp/a.sh'")
    }

    func testQuotesPathContainingSpaces() {
        let command = ShellCommand.command(forScriptAt: "/Users/me/My Scripts/go.sh", arguments: "")
        XCTAssertEqual(command, "'/Users/me/My Scripts/go.sh'")
    }

    func testEscapesEmbeddedSingleQuote() {
        XCTAssertEqual(ShellCommand.quote("it's.sh"), "'it'\\''s.sh'")
    }

    func testShellMetacharactersInPathAreNeutralised() {
        let quoted = ShellCommand.quote("/tmp/$(rm -rf ~)/x.sh")
        XCTAssertEqual(quoted, "'/tmp/$(rm -rf ~)/x.sh'")
    }

    func testAppendsArgumentsUnquoted() {
        let command = ShellCommand.command(forScriptAt: "/tmp/a.sh", arguments: "--flag *.json")
        XCTAssertEqual(command, "'/tmp/a.sh' --flag *.json")
    }

    func testIgnoresWhitespaceOnlyArguments() {
        let command = ShellCommand.command(forScriptAt: "/tmp/a.sh", arguments: "   ")
        XCTAssertEqual(command, "'/tmp/a.sh'")
    }
}
