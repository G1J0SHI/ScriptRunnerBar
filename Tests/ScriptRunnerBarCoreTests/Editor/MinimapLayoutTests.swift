@testable import ScriptRunnerBarCore
import XCTest

/// The minimap's geometry: what's drawn where, and what a click or a drag scrolls the editor to.
final class MinimapLayoutTests: XCTestCase {
    private func layout(lines: Int, first: Int = 1, visible: Int = 40, height: Double = 400) -> MinimapLayout {
        MinimapLayout(lineCount: lines, firstVisibleLine: first, visibleLines: visible, height: height)
    }

    // MARK: - A short script

    func testAShortScriptKeepsItsLineHeightInsteadOfBeingStretched() {
        let short = layout(lines: 30, visible: 40)
        XCTAssertEqual(short.y(ofLineIndex: 29), 29 * MinimapLayout.defaultRowHeight, "line 30 sits near the top, not at the bottom")
        XCTAssertEqual(short.offset, 0)
        XCTAssertEqual(short.visibleRows, 0..<30)
    }

    func testWhenTheWholeScriptIsOnScreenTheSliderCoversJustTheScript() {
        let short = layout(lines: 30, visible: 40)
        XCTAssertEqual(short.sliderTop, 0)
        XCTAssertEqual(short.sliderHeight, 30 * MinimapLayout.defaultRowHeight, "not the whole minimap")
        XCTAssertEqual(short.maxFirstLine, 1)
        XCTAssertEqual(short.firstLine(draggingFrom: 1, by: 200), 1, "nothing to scroll")
    }

    // MARK: - A long script

    func testALongScriptScrollsTheMinimapWithTheEditor() {
        let top = layout(lines: 5000, first: 1)
        let middle = layout(lines: 5000, first: 2481)
        let end = layout(lines: 5000, first: 4961)

        XCTAssertEqual(top.offset, 0)
        XCTAssertEqual(end.offset, 5000 * 2 - 400, accuracy: 0.001, "at the end, the last line is at the bottom of the minimap")
        XCTAssertGreaterThan(middle.offset, top.offset)
        XCTAssertLessThan(middle.offset, end.offset)
    }

    func testTheSliderTravelsFromTheVeryTopToTheVeryBottom() {
        let top = layout(lines: 5000, first: 1)
        let end = layout(lines: 5000, first: 4961)
        XCTAssertEqual(top.sliderTop, 0)
        XCTAssertEqual(end.sliderTop + end.sliderHeight, 400, accuracy: 0.001, "no gap left under it at the end")
        XCTAssertEqual(top.sliderHeight, 80, "40 lines at 2 points")
    }

    func testOnlyTheRowsOnScreenAreDrawn() {
        let middle = layout(lines: 5000, first: 2481)
        XCTAssertLessThanOrEqual(middle.visibleRows.count, 201, "a screenful, not 5000 lines")
        XCTAssertLessThanOrEqual(middle.y(ofLineIndex: middle.visibleRows.lowerBound), 0)
        XCTAssertGreaterThanOrEqual(middle.y(ofLineIndex: middle.visibleRows.upperBound - 1) + 2, 400 - 2)
        XCTAssertTrue(middle.visibleRows.contains(2480), "the first line the editor shows is drawn")
    }

    func testTheEditorsFirstLineIsWhereTheSliderStarts() {
        let middle = layout(lines: 5000, first: 2481)
        XCTAssertEqual(middle.line(atY: middle.sliderTop + 0.5), 2481)
    }

    // MARK: - Clicks and drags

    func testAClickPutsTheClickedLineInTheMiddleOfTheEditor() {
        let map = layout(lines: 150, visible: 40)
        let clicked = map.line(atY: 200)
        XCTAssertEqual(clicked, 101)
        XCTAssertEqual(map.firstLine(centeringY: 200), 81, "line 101 with 20 lines above it")
    }

    func testAClickNearEitherEndStopsWhereTheEditorCanGo() {
        let map = layout(lines: 150, visible: 40)
        XCTAssertEqual(map.firstLine(centeringY: 1), 1)
        XCTAssertEqual(map.firstLine(centeringY: 299), 111, "the last line at the bottom of the editor")
        XCTAssertEqual(map.firstLine(centeringY: 390), 111, "below the script")
        XCTAssertEqual(map.firstLine(centeringY: -50), 1)
    }

    func testDraggingTheSliderMovesItByTheDistanceDraggedWithoutAJump() {
        let map = layout(lines: 150, first: 21, visible: 40)
        XCTAssertEqual(map.firstLine(draggingFrom: 21, by: 0), 21, "grabbing it anywhere doesn't move it")
        XCTAssertEqual(map.firstLine(draggingFrom: 21, by: 20), 31, "fits: 2 points per line")
        XCTAssertEqual(map.firstLine(draggingFrom: 21, by: -1000), 1)
        XCTAssertEqual(map.firstLine(draggingFrom: 21, by: 1000), map.maxFirstLine)
    }

    func testDraggingTheWholeTrackOfALongScriptGoesFromTopToEnd() {
        let map = layout(lines: 5000, first: 1)
        let track = 400 - map.sliderHeight
        XCTAssertEqual(map.firstLine(draggingFrom: 1, by: track), map.maxFirstLine)
        XCTAssertEqual(map.firstLine(draggingFrom: 1, by: track / 2), (map.maxFirstLine + 1) / 2, accuracy: 1)
    }

    func testTheSliderKnowsWhenItIsGrabbed() {
        let map = layout(lines: 5000, first: 2481)
        XCTAssertTrue(map.sliderContains(map.sliderTop + 1))
        XCTAssertFalse(map.sliderContains(map.sliderTop - 5))
        XCTAssertFalse(map.sliderContains(map.sliderTop + map.sliderHeight + 5))
    }

    // MARK: - Odd input

    func testOddInputIsClampedRatherThanTrusted() {
        let empty = MinimapLayout(lineCount: 0, firstVisibleLine: -4, visibleLines: 0, height: -10)
        XCTAssertEqual(empty.lineCount, 1)
        XCTAssertEqual(empty.firstLine, 1)
        XCTAssertEqual(empty.sliderHeight, 0, "no height, no slider")
        XCTAssertEqual(empty.line(atY: 500), 1)

        let pastEnd = layout(lines: 100, first: 9999, visible: 40)
        XCTAssertEqual(pastEnd.firstLine, 61, "the editor's extra bottom padding can report a line past the last full screen")
    }
}
