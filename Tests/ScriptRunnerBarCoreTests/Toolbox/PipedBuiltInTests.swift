@testable import ScriptRunnerBarCore
import XCTest

/// Built-ins that read the clipboard read piped text instead, and leave the clipboard alone.
/// `pbcopy` and `pbpaste` are fakes first on the PATH that record any use.
@MainActor
final class PipedBuiltInTests: XCTestCase {
    private var fixture: ScriptFixture!
    private var environment = UserEnvironment()

    private struct Case {
        let tool: String, arguments: [String], input: String, expected: [String]

        init(_ tool: String, _ arguments: [String], _ input: String, _ expected: [String]) {
            (self.tool, self.arguments, self.input, self.expected) = (tool, arguments, input, expected)
        }
    }

    private var copied: URL { fixture.directory.appendingPathComponent("copied") }
    private var pasted: URL { fixture.directory.appendingPathComponent("pasted") }

    override func setUp() async throws {
        try await super.setUp()
        fixture = try ScriptFixture()
        let bin = fixture.directory.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let fakes = [
            "pbcopy": "cat > \(ShellCommand.quote(copied.path))",
            "pbpaste": "touch \(ShellCommand.quote(pasted.path)); print -rn -- 'from the fake clipboard'",
        ]
        for (name, body) in fakes {
            let url = bin.appendingPathComponent(name)
            try "#!/bin/zsh\n\(body)\n".write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
        environment = UserEnvironment(extraPath: [bin.path])
    }

    override func tearDown() async throws {
        fixture = nil
        try await super.tearDown()
    }

    func testEachToolWorksOnPipedTextAndLeavesTheClipboardAlone() throws {
        let jwt = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiI0MiIsIm5hbWUiOiJQaWxsYSJ9.c2lnbmF0dXJl"
        let cases: [Case] = [
            Case("format-json.py", [], #"{"name":"pilla","tags":["a","b"]}"#, [#""name": "pilla","#, "the clipboard was left alone"]),
            Case("json-query.py", [".user.email"], #"{"user":{"email":"dev@example.com"}}"#, ["dev@example.com", "Shown here only"]),
            Case("decode-jwt.py", [], jwt, [#""name": "Pilla""#, "HS256"]),
            Case("encode-decode.py", ["encode"], "hi there", ["aGkgdGhlcmU=", "the clipboard was left alone"]),
            Case("csv-markdown.py", [], "a,b\n1,2\n", ["| a   | b   |", "| 1   | 2   |", "the clipboard was left alone"]),
            Case("hash.sh", [], "abc", ["the piped text", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"]),
            Case("convert-case.py", ["snake"], "userAccountId", ["user_account_id", "the clipboard was left alone"]),
            Case("sort-lines.py", ["sort-unique"], "b\na\nb\n", ["·  a\n   ·  b", "1 duplicate line removed"]),
            Case("text-stats.py", [], "one two three four", ["piped text", "Words       4"]),
            Case("regex-test.py", [#"(\d+)"#], "abc 123", ["abc [123]", "1 match"]),
            Case("color-converter.py", [], "#ff8800", ["rgb(255, 136, 0)", "hsl(32, 100%, 50%)"]),
            Case("clipboard-clean.sh", [], "\u{201C}smart\u{201D} quotes  ", [#""smart" quotes"#, "the clipboard was left alone"]),
            Case("qr-code.sh", [], "https://example.com", ["███"]),
            Case("json-to-types.py", [], #"{"id":1,"name":"x"}"#, ["struct Root: Codable {", "let id: Int"]),
        ]
        for testCase in cases {
            try? FileManager.default.removeItem(at: copied)
            try? FileManager.default.removeItem(at: pasted)
            let run = try runBuiltIn(testCase.tool, testCase.arguments, environment: environment, input: testCase.input)
            XCTAssertEqual(run.outcome, .success, "\(testCase.tool):\n\(run.output)")
            for expected in testCase.expected {
                XCTAssertTrue(run.output.contains(expected), "\(testCase.tool) should show \(expected):\n\(run.output)")
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: pasted.path), "\(testCase.tool) read the clipboard")
            XCTAssertFalse(FileManager.default.fileExists(atPath: copied.path), "\(testCase.tool) wrote the clipboard")
        }
    }

    /// The controls: without piped text the same tools do reach the (fake) clipboard, so the checks above mean something.
    func testWithoutPipedTextTheyStillUseTheClipboard() throws {
        let read = try runBuiltIn("text-stats.py", [], environment: environment)
        XCTAssertTrue(read.output.contains("Source      clipboard"), read.output)
        XCTAssertTrue(FileManager.default.fileExists(atPath: pasted.path), "the fake pbpaste wasn't first on the PATH")

        let written = try runBuiltIn("convert-case.py", ["snake", "Hello World"], environment: environment)
        XCTAssertTrue(written.output.contains("copied to the clipboard"), written.output)
        XCTAssertEqual(try String(contentsOf: copied, encoding: .utf8), "hello_world")
    }

    func testAMessageNamesThePipedTextNotTheClipboard() throws {
        let run = try runBuiltIn("format-json.py", [], environment: environment, input: "not json")
        XCTAssertTrue(run.output.contains("The piped text isn't valid JSON."), run.output)
    }
}
