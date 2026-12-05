@testable import ScriptRunnerBarCore
import XCTest

final class OutputStylerTests: XCTestCase {
    private func color(_ run: StyledText) -> ANSIColor? { run.style.foreground }
    private func styled(_ text: String, style: ANSIStyle = .plain, json: Bool = true) -> [StyledText] {
        OutputStyler.style(StyledText(text, style: style), prettifyJSON: json)
    }

    // MARK: - Severity

    func testLinesThatStartWithErrorOrWarningAreRecognised() {
        let errors = [
            "error: nope", "Error: ENOENT", "[ERROR] boom", "FATAL: out of memory", "--- FAIL: TestX",
            "Traceback (most recent call last):", "main.swift:12:5: error: bad", "panic: runtime error",
        ]
        for line in errors {
            XCTAssertEqual(OutputStyler.severity(of: Substring(line)), .error, line)
        }
        let warnings = ["warning: unused", "WARN something", "main.swift:3:1: warning: x", "[deprecated] old api", "Warning: be careful"]
        for line in warnings {
            XCTAssertEqual(OutputStyler.severity(of: Substring(line)), .warning, line)
        }
    }

    func testOrdinaryLinesThatMerelyMentionTheWordsAreNot() {
        let lines = [
            "0 errors, 0 warnings", "Compiling errorHandler.swift", "no error found", "build succeeded",
            "", "   ", "errors: 0", "a failure of imagination",
        ]
        for line in lines {
            XCTAssertNil(OutputStyler.severity(of: Substring(line)), line)
        }
    }

    func testAnErrorLineIsTintedAndTheTextIsUnchanged() {
        let runs = styled("fine\nerror: bad\nfine again\n")
        XCTAssertEqual(runs.map(\.text).joined(), "fine\nerror: bad\nfine again\n")
        let red = runs.first { $0.text.contains("error: bad") }
        XCTAssertEqual(red.flatMap(color), .palette(1))
        XCTAssertNil(runs.first.flatMap(color))
    }

    func testAWarningIsTintedDifferentlyFromAnError() {
        XCTAssertEqual(styled("warning: x\n").first.flatMap(color), .palette(3))
    }

    func testOutputTheScriptColouredItselfIsLeftAlone() {
        var green = ANSIStyle.plain
        green.foreground = .palette(2)
        let runs = styled("error: but I chose green\n", style: green)
        XCTAssertEqual(runs, [StyledText("error: but I chose green\n", style: green)])
    }

    func testAChunkWithoutAFinalNewlineKeepsItsEnd() {
        XCTAssertEqual(styled("a\nb").map(\.text).joined(), "a\nb")
        XCTAssertEqual(styled("a\n\n\nb\n").map(\.text).joined(), "a\n\n\nb\n")
        XCTAssertTrue(styled("").isEmpty)
    }

    // MARK: - JSON

    func testAJSONLineIsPrettyPrintedAndColoured() {
        let runs = styled("{\"name\":\"x\",\"n\":1,\"ok\":true}\n")
        let text = runs.map(\.text).joined()
        XCTAssertTrue(text.contains("\n  \"name\" : \"x\""), text)
        XCTAssertEqual(runs.first { $0.text == "\"name\"" }.flatMap(color), .palette(6), "keys are cyan")
        XCTAssertEqual(runs.first { $0.text == "\"x\"" }.flatMap(color), .palette(2), "strings are green")
        XCTAssertEqual(runs.first { $0.text == "1" }.flatMap(color), .palette(3), "numbers are yellow")
        XCTAssertEqual(runs.first { $0.text == "true" }.flatMap(color), .palette(5), "literals are magenta")
    }

    func testNotPrettifyingLeavesJSONAsIs() {
        XCTAssertEqual(styled("{\"a\":1}\n", json: false).map(\.text).joined(), "{\"a\":1}\n")
    }

    func testTextAroundJSONLinesIsKept() {
        let text = styled("before\n{\"a\":1}\nafter\n").map(\.text).joined()
        XCTAssertTrue(text.hasPrefix("before\n{"))
        XCTAssertTrue(text.hasSuffix("}\nafter\n"))
    }

    func testHighlighterKeepsEveryCharacter() {
        let samples = ["{\n  \"a\" : [\n    1,\n    -2.5e3,\n    null\n  ],\n  \"q\" : \"say \\\"hi\\\"\"\n}", "\"unterminated", "[true,false]", "word 12 -"]
        for sample in samples {
            XCTAssertEqual(JSONHighlighter.runs(for: sample).map(\.text).joined(), sample)
        }
    }

    func testAnEscapedQuoteDoesNotEndTheString() {
        let runs = JSONHighlighter.runs(for: "\"a \\\" b\"")
        XCTAssertEqual(runs.count, 1)
        XCTAssertEqual(runs.first.flatMap(color), .palette(2))
    }
}
