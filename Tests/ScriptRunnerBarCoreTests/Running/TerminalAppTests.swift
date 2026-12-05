@testable import ScriptRunnerBarCore
import XCTest

final class TerminalAppTests: XCTestCase {
    private let command = "cd '/tmp/my scripts' && '/tmp/my scripts/a.sh' \"quoted\" \\back"

    func testTerminalRunsTheLineWithDoScript() {
        guard case .appleScript(let source) = TerminalApp.terminal.invocation(running: command) else { return XCTFail("expected AppleScript") }
        XCTAssertTrue(source.contains("tell application \"Terminal\""))
        XCTAssertTrue(source.contains("do script \"cd '/tmp/my scripts' && '/tmp/my scripts/a.sh' \\\"quoted\\\" \\\\back\""), source)
    }

    func testITermTypesTheLineIntoANewWindowsSession() {
        guard case .appleScript(let source) = TerminalApp.iTerm.invocation(running: command) else { return XCTFail("expected AppleScript") }
        XCTAssertTrue(source.contains("tell application \"iTerm\""))
        XCTAssertTrue(source.contains("create window with default profile"))
        XCTAssertTrue(source.contains("write text \"cd '/tmp/my scripts'"), source)
    }

    func testGhosttyIsHandedTheWholeLineAsOneArgument() {
        XCTAssertEqual(
            TerminalApp.ghostty.invocation(running: command),
            .open(app: "Ghostty", arguments: ["--args", "-e", ShellCommand.shellPath, "-lc", command]),
            "one argument, so no quoting of ours can be split or reinterpreted"
        )
    }

    /// Reads the AppleScript string literal that follows `marker` the way AppleScript does: a backslash escapes the next
    /// character and the first unescaped quote ends it. Returns what it means, and whatever follows it.
    private func literal(after marker: String, in source: String) -> (value: String, rest: Substring)? {
        guard let start = source.range(of: marker + "\"") else { return nil }
        var value = "", iterator = source[start.upperBound...].makeIterator()
        var consumed = 0
        while let character = iterator.next() {
            consumed += 1
            if character == "\\" {
                guard let escaped = iterator.next() else { return nil }
                consumed += 1
                value.append(escaped)
            } else if character == "\"" {
                return (value, source[start.upperBound...].dropFirst(consumed))
            } else {
                value.append(character)
            }
        }
        return nil
    }

    func testAQuoteCannotBreakOutOfTheAppleScriptString() {
        let hostile = "echo \"; do shell script \"touch /tmp/pwned\"; \" \\ \\\" end"
        let cases: [(TerminalApp, String)] = [(.terminal, "do script "), (.iTerm, "write text ")]
        for (app, marker) in cases {
            guard case .appleScript(let source) = app.invocation(running: hostile) else { return XCTFail("expected AppleScript") }
            guard let parsed = literal(after: marker, in: source) else { return XCTFail("no literal after \(marker) in \(source)") }
            XCTAssertEqual(parsed.value, hostile, "the literal means exactly the command, for \(app)")
            XCTAssertTrue(parsed.rest.hasPrefix("\n"), "and ends at the end of its line, so nothing else was injected: \(parsed.rest)")
        }
    }

    func testIdentityAndThePreference() {
        XCTAssertEqual(TerminalApp.allCases.count, 3)
        XCTAssertEqual(Set(TerminalApp.allCases.map(\.bundleIdentifier)).count, 3, "each has its own bundle id")
        let suite = "srb.tests.terminal.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let preferences = PreferenceStore(defaults: UserDefaults(suiteName: suite) ?? .standard)
        XCTAssertEqual(preferences.terminalApp, .terminal, "Terminal until you choose")
        preferences.terminalApp = .ghostty
        XCTAssertEqual(preferences.terminalApp, .ghostty)
        UserDefaults(suiteName: suite)?.set("not-a-terminal", forKey: "terminalApp")
        XCTAssertEqual(preferences.terminalApp, .terminal, "an unknown value falls back")
    }
}
