@testable import ScriptRunnerBarCore
import XCTest

final class BoundedTextTests: XCTestCase {
    func testKeepsEverythingUnderTheLimit() {
        var text = BoundedText(limit: 10)
        text.append("hello ")
        text.append("world")
        XCTAssertEqual(text.value, "hello world")
        XCTAssertEqual(text.discardedCount, 0)
    }

    func testDropsTheOldestTextPastTheLimitInBatches() {
        var text = BoundedText(limit: 100)
        text.append(String(repeating: "a", count: 120)) // within 125%: kept
        XCTAssertEqual(text.value.count, 120)

        text.append(String(repeating: "b", count: 10)) // 130: trimmed to the limit
        XCTAssertEqual(text.value.count, 100)
        XCTAssertEqual(text.discardedCount, 30)
        XCTAssertTrue(text.value.hasSuffix(String(repeating: "b", count: 10)), "the newest text is what's kept")
    }

    func testMemoryStaysBoundedForEndlessOutput() {
        var text = BoundedText(limit: 1000)
        for index in 0..<10000 { text.append("line \(index)\n") }
        XCTAssertLessThanOrEqual(text.value.count, 1250)
        XCTAssertTrue(text.value.hasSuffix("line 9999\n"))
        XCTAssertEqual(text.discardedCount + text.value.count, (0..<10000).map { "line \($0)\n".count }.reduce(0, +))
    }

    func testCountsCharactersNotBytesOrScalars() {
        var text = BoundedText(limit: 4)
        text.append("e\u{301}e\u{301}e\u{301}e\u{301}e\u{301}e\u{301}") // 6 characters, 12 scalars
        XCTAssertEqual(text.value.count, 4)
        XCTAssertEqual(text.discardedCount, 2)
    }

    func testRemoveAllStartsOver() {
        var text = BoundedText(limit: 2)
        text.append("abcdef")
        text.removeAll()
        XCTAssertEqual(text.value, "")
        XCTAssertEqual(text.discardedCount, 0)
        text.append("xy")
        XCTAssertEqual(text.value, "xy")
    }
}
