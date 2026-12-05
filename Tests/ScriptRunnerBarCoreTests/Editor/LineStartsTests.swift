@testable import ScriptRunnerBarCore
import XCTest

final class LineStartsTests: XCTestCase {
    func testOffsetsAndLinesAgreeBothWays() {
        let starts = LineStarts("one\ntwo\n\nfour")
        XCTAssertEqual(starts.offsets, [0, 4, 8, 9])
        XCTAssertEqual(starts.lineCount, 4)
        for line in 1...4 {
            XCTAssertEqual(starts.line(containing: starts.offset(ofLine: line)), line)
        }
        XCTAssertEqual(starts.line(containing: 6), 2, "inside \"two\"")
        XCTAssertEqual(starts.line(containing: 3), 1, "the newline belongs to the line it ends")
    }

    func testItAgreesWithTheEditorsOwnLineOffsets() {
        let text = "#!/bin/zsh\n# ✓ done 🎉\n\necho \"é\"\nlast"
        let starts = LineStarts(text)
        for line in 1...6 {
            XCTAssertEqual(starts.offset(ofLine: line), EditOperations.offset(ofLine: line, in: text), "line \(line)")
        }
    }

    func testATrailingNewlineMakesAnEmptyLastLineAsTheEditorShows() {
        let starts = LineStarts("a\nb\n")
        XCTAssertEqual(starts.lineCount, 3)
        XCTAssertEqual(starts.line(containing: 4), 3)
    }

    func testEdgesAreClamped() {
        let starts = LineStarts("")
        XCTAssertEqual(starts.lineCount, 1)
        XCTAssertEqual(starts.line(containing: 0), 1)
        XCTAssertEqual(starts.line(containing: -5), 1)
        XCTAssertEqual(starts.offset(ofLine: 0), 0)
        XCTAssertEqual(LineStarts("a\nb").line(containing: 99), 2)
        XCTAssertEqual(LineStarts("a\nb").offset(ofLine: 99), 2)
    }
}
