@testable import ScriptRunnerBarCore
import XCTest

final class TerminalBufferTests: XCTestCase {
    private func text(_ runs: [StyledText]) -> String { runs.map(\.text).joined() }

    /// Feeds everything, then flushes: the final screen as plain text.
    private func final(_ tokens: [TerminalToken], liveLines: Int = 8) -> String {
        var buffer = TerminalBuffer(liveLines: liveLines)
        var out = text(buffer.feed(tokens))
        out += text(buffer.flush())
        return out
    }

    private func t(_ string: String, style: ANSIStyle = .plain) -> TerminalToken { .text(StyledText(string, style: style)) }

    // MARK: - Plain output is unchanged

    func testPlainLinesComeOutExactlyAsTheyWentIn() {
        XCTAssertEqual(final([t("one\ntwo\nthree\n")]), "one\ntwo\nthree\n")
    }

    func testAnUnfinishedLastLineIsKeptWithoutANewline() {
        XCTAssertEqual(final([t("one\ntwo")]), "one\ntwo")
    }

    func testEmptyInputGivesNothing() {
        var buffer = TerminalBuffer()
        XCTAssertTrue(buffer.feed([]).isEmpty)
        XCTAssertTrue(buffer.flush().isEmpty)
    }

    func testLinesOlderThanTheWindowAreCommittedAndTheRestStayLive() {
        var buffer = TerminalBuffer(liveLines: 3)
        let committed = text(buffer.feed("1\n2\n3\n4\n5\n"))
        XCTAssertEqual(committed, "1\n2\n3\n")
        XCTAssertEqual(buffer.tailText, "4\n5\n")
    }

    func testCommittedPlusTailAlwaysEqualsTheInput() {
        var buffer = TerminalBuffer(liveLines: 2)
        var committed = ""
        for chunk in ["ab", "c\nd", "e\n\nf", "\n"] { committed += text(buffer.feed(chunk)) }
        XCTAssertEqual(committed + buffer.tailText, "abc\nde\n\nf\n")
    }

    func testWindowsLineEndingsAreNewlines() {
        XCTAssertEqual(final([t("a\r\nb\r\n")]), "a\nb\n")
    }

    // MARK: - Carriage return, backspace, erase

    func testProgressBarRedrawsInPlace() {
        XCTAssertEqual(final([t("10%\r50%\r100%\n")]), "100%\n")
    }

    func testAShorterRewriteLeavesTheRestOfTheOldLine() {
        XCTAssertEqual(final([t("hello\rhi")]), "hillo")
    }

    func testEraseToEndClearsTheOldTail() {
        XCTAssertEqual(final([t("hello\r"), .control(.eraseLine(.toEnd)), t("hi")]), "hi")
    }

    func testEraseWholeLineLeavesTheCursorWhereItWas() {
        XCTAssertEqual(final([t("hello"), .control(.eraseLine(.all)), t("x")]), "     x")
        XCTAssertEqual(final([t("hello\r"), .control(.eraseLine(.all)), t("x")]), "x")
    }

    func testEraseToStartBlanksTheStartAndKeepsPositions() {
        XCTAssertEqual(final([t("abcdef"), .control(.cursorBackward(3)), .control(.eraseLine(.toStart))]), "    ef")
    }

    func testBackspaceOverwrites() {
        XCTAssertEqual(final([t("ab\u{8}c")]), "ac")
    }

    func testBackspaceAtTheStartOfALineDoesNothing() {
        XCTAssertEqual(final([t("\u{8}\u{8}x")]), "x")
    }

    func testWritingPastTheEndPadsWithSpaces() {
        XCTAssertEqual(final([t("a"), .control(.cursorForward(3)), t("b")]), "a   b")
    }

    func testCursorColumnMovesWithinTheLine() {
        XCTAssertEqual(final([t("abcdef"), .control(.cursorColumn(2)), t("X")]), "aXcdef")
    }

    // MARK: - Moving between lines

    func testCursorUpRedrawsAnEarlierLine() {
        let tokens: [TerminalToken] = [t("l1\nl2\n"), .control(.cursorUp(2)), t("X")]
        XCTAssertEqual(final(tokens), "X1\nl2\n")
    }

    func testAMultiLineProgressBlockRedrawsInPlace() {
        let tokens: [TerminalToken] = [
            t("a: 10%\nb: 10%\n"),
            .control(.cursorUp(2)), .control(.eraseLine(.all)), t("a: 100%\n"),
            .control(.eraseLine(.all)), t("b: 100%\n"),
        ]
        XCTAssertEqual(final(tokens), "a: 100%\nb: 100%\n")
    }

    func testCursorUpCannotLeaveTheWindow() {
        var buffer = TerminalBuffer(liveLines: 2)
        _ = buffer.feed("1\n2\n3\n")
        _ = buffer.feed([.control(.cursorUp(50)), t("X")])
        XCTAssertEqual(buffer.tailText, "X\n")
    }

    func testCursorDownStopsAtTheLastLine() {
        XCTAssertEqual(final([t("a\nb"), .control(.cursorUp(1)), .control(.cursorDown(9)), t("X")]), "a\nbX")
    }

    func testEraseDisplayAllClearsTheWindow() {
        XCTAssertEqual(final([t("old\nold2\n"), .control(.eraseDisplay(.all)), t("new")]), "new")
    }

    func testEraseDisplayToEndDropsLinesBelow() {
        let tokens: [TerminalToken] = [t("a\nb\nc"), .control(.cursorUp(2)), .control(.eraseDisplay(.toEnd))]
        XCTAssertEqual(final(tokens), "a")
    }

    // MARK: - Styles

    func testStylesFollowTheirText() {
        var red = ANSIStyle.plain
        red.foreground = .palette(1)
        var buffer = TerminalBuffer()
        _ = buffer.feed([t("plain "), t("red", style: red), t(" plain\n")])
        let tail = buffer.tail
        XCTAssertEqual(tail.map(\.text), ["plain ", "red", " plain\n"])
        XCTAssertEqual(tail[1].style, red)
    }

    func testAnOverwrittenCellTakesTheNewStyle() {
        var red = ANSIStyle.plain
        red.foreground = .palette(1)
        var buffer = TerminalBuffer()
        _ = buffer.feed([t("abc"), t("\r"), t("X", style: red)])
        XCTAssertEqual(buffer.tail.map(\.text), ["X", "bc"])
        XCTAssertEqual(buffer.tail.first?.style, red)
    }

    func testRunsWithTheSameStyleAreMerged() {
        var buffer = TerminalBuffer()
        _ = buffer.feed("a\nb\nc\n")
        XCTAssertEqual(buffer.tail.count, 1)
    }

    // MARK: - Limits

    func testAnEndlessLineIsCommittedInPiecesAndLosesNothing() {
        var buffer = TerminalBuffer(liveLines: 4, maxLineLength: 10)
        let input = String(repeating: "0123456789", count: 25) + "end\n"
        let committed = text(buffer.feed(input))
        XCTAssertFalse(committed.isEmpty, "the first part must not stay live forever")
        XCTAssertEqual(committed + buffer.tailText, input)
        XCTAssertLessThan(buffer.tailText.count, 40)
    }

    func testFlushResetsForTheNextRun() {
        var buffer = TerminalBuffer()
        _ = buffer.feed("abc")
        XCTAssertEqual(text(buffer.flush()), "abc")
        XCTAssertEqual(buffer.tailText, "")
        _ = buffer.feed("x")
        XCTAssertEqual(buffer.tailText, "x")
    }

    // MARK: - Property: without controls, nothing is lost or reordered

    func testRandomPlainTextSurvivesAnyChunking() {
        var generator = SystemRandomNumberGenerator()
        let alphabet = Array("ab c\n\n\u{00E9}\u{1F600}")
        for _ in 0..<200 {
            let input = String((0..<Int.random(in: 0...120, using: &generator)).map { _ in alphabet.randomElement(using: &generator)! })
            var buffer = TerminalBuffer(liveLines: Int.random(in: 1...5, using: &generator))
            var committed = ""
            var rest = Substring(input)
            while !rest.isEmpty {
                let take = rest.prefix(Int.random(in: 1...7, using: &generator))
                committed += text(buffer.feed(String(take)))
                rest = rest.dropFirst(take.count)
            }
            committed += text(buffer.flush())
            XCTAssertEqual(committed, input, "input: \(input.debugDescription)")
        }
    }
}
