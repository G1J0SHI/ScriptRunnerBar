@testable import ScriptRunnerBarCore
import XCTest

final class OutputHighlightingTests: XCTestCase {
    private let rules = OutputRules(highlights: ["\"BUILD FAILED\" red", "warning yellow", "/passed \\d+/ green"], notifications: [])

    private func tokens(_ text: String, style: ANSIStyle = .plain) -> [TerminalToken] { [.text(StyledText(text, style: style))] }

    private func runs(_ tokens: [TerminalToken]) -> [(text: String, color: ANSIColor?)] {
        tokens.compactMap { if case .text(let run) = $0 { (run.text, run.style.foreground) } else { nil } }
    }

    func testOnlyMatchingLinesChangeColour() {
        let result = runs(rules.highlighting(tokens("compiling\nBUILD FAILED: 2 errors\nWarning: slow\ndone\n")))
        XCTAssertEqual(result.map(\.text), ["compiling\n", "BUILD FAILED: 2 errors\n", "Warning: slow\n", "done\n"])
        XCTAssertEqual(result.map(\.color), [nil, .palette(1), .palette(3), nil])
    }

    func testTheTextIsNeverChanged() {
        var generator = SeededGenerator(seed: 11)
        let pieces = ["BUILD FAILED", " ok ", "warning", "\n", "\n\n", "passed 12", "x", "\u{1F600}", "\r", ""]
        for _ in 0..<300 {
            var text = ""
            for _ in 0..<Int.random(in: 0...12, using: &generator) { text += pieces.randomElement(using: &generator) ?? "" }
            let input = tokens(text)
            XCTAssertEqual(rules.highlighting(input).plainText, text, "colours only, never the characters: \(text.debugDescription)")
        }
    }

    func testOtherStylesSurviveAndOnlyTheColourIsReplaced() {
        var bold = ANSIStyle.plain
        bold.isBold = true
        bold.foreground = .palette(4)
        guard case .text(let run)? = rules.highlighting(tokens("warning!", style: bold)).first else { return XCTFail("expected text") }
        XCTAssertTrue(run.style.isBold, "still bold")
        XCTAssertEqual(run.style.foreground, .palette(3), "the rule's colour wins over the script's own")
    }

    func testControlsAndNoRulesPassThroughUntouched() {
        let mixed: [TerminalToken] = [.control(.eraseLine(.all)), .text(StyledText("warning\n")), .control(.cursorUp(1))]
        let result = rules.highlighting(mixed)
        XCTAssertEqual(result.first, .control(.eraseLine(.all)))
        XCTAssertEqual(result.last, .control(.cursorUp(1)))
        let none = OutputRules(highlights: [], notifications: [])
        XCTAssertEqual(none.highlighting(mixed), mixed)
        XCTAssertEqual(rules.highlighting(tokens("nothing to see\n")), tokens("nothing to see\n"), "a chunk with no match is not even split")
    }

    func testALineArrivingInPiecesIsColouredFromTheMatchingPiece() {
        XCTAssertEqual(runs(rules.highlighting(tokens("BUILD FAILED"))).map(\.color), [.palette(1)])
        XCTAssertEqual(runs(rules.highlighting(tokens("BUILD FA"))).map(\.color), [nil], "no match yet, and the earlier piece is already shown")
    }

    func testEveryColourMapsToAPaletteEntry() {
        XCTAssertEqual(Set(RuleColor.allCases.map(\.ansi)).count, RuleColor.allCases.count, "no two colours alike")
    }
}

final class OutputNotifierTests: XCTestCase {
    private func notifier(_ rules: [String]) -> OutputNotifier { OutputNotifier(rules: OutputRules(highlights: [], notifications: rules)) }

    func testEachRuleFiresOncePerRun() {
        var notifier = notifier(["deploy finished"])
        XCTAssertEqual(notifier.feed("starting\n"), [])
        XCTAssertEqual(notifier.feed("Deploy Finished ok\n"), ["deploy finished"])
        XCTAssertEqual(notifier.feed("deploy finished again\n"), [], "not a second time")
    }

    func testAMatchSplitAcrossChunksIsStillFound() {
        let text = "xx deploy finished yy"
        for split in 0...text.count {
            var notifier = notifier(["deploy finished"])
            let index = text.index(text.startIndex, offsetBy: split)
            let fired = notifier.feed(String(text[..<index])) + notifier.feed(String(text[index...]))
            XCTAssertEqual(fired, ["deploy finished"], "split at \(split)")
        }
    }

    func testRulesAreIndependentAndRegexWorks() {
        var notifier = notifier(["\"all done\"", "/exit code [1-9]/", "never"])
        XCTAssertEqual(notifier.feed("exit code 3\n"), ["exit code [1-9]"])
        XCTAssertEqual(notifier.feed("all done\n"), ["all done"])
        XCTAssertEqual(notifier.feed("exit code 4\n"), [], "that rule already fired")
    }

    func testOldOutputDoesNotGrowWithoutBound() {
        var notifier = notifier(["needle"])
        for _ in 0..<2000 { XCTAssertEqual(notifier.feed(String(repeating: "hay ", count: 50)), []) }
        XCTAssertEqual(notifier.feed("needle"), ["needle"], "and a match at the very end is still seen")
    }

    func testNoRulesMeansNothingToDo() {
        var notifier = notifier([])
        XCTAssertFalse(notifier.isActive)
        XCTAssertEqual(notifier.feed("anything"), [])
    }
}
