@testable import ScriptRunnerBarCore
import XCTest

final class DayGroupTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? .distantPast
    }

    private func group(_ items: [(String, Date)], now: Date) -> [DayGroup<String>] {
        let dates = Dictionary(uniqueKeysWithValues: items)
        return DayGrouping.group(items.map(\.0), date: { dates[$0] ?? .distantPast }, now: now, calendar: calendar)
    }

    func testItemsAreGroupedUnderTodayYesterdayThenTheDate() {
        let now = date(2026, 12, 3, 15)
        let groups = group([("a", date(2026, 12, 3, 14)), ("b", date(2026, 12, 3, 9)), ("c", date(2026, 12, 2, 22)), ("d", date(2026, 11, 28))], now: now)

        XCTAssertEqual(groups.map(\.title), ["Today", "Yesterday", "Saturday, Nov 28"])
        XCTAssertEqual(groups.map(\.items), [["a", "b"], ["c"], ["d"]], "order within a day is kept")
    }

    func testTheYearShowsOnlyWhenItIsNotThisOne() {
        let groups = group([("old", date(2025, 12, 24))], now: date(2026, 12, 3))
        XCTAssertEqual(groups.first?.title, "Wednesday, Dec 24, 2025")
    }

    func testMidnightSeparatesDaysEvenMinutesApart() {
        let groups = group([("late", date(2026, 12, 3, 0)), ("early", date(2026, 12, 2, 23))], now: date(2026, 12, 3, 12))
        XCTAssertEqual(groups.map(\.title), ["Today", "Yesterday"])
    }

    func testNothingGivesNoGroups() {
        XCTAssertEqual(group([], now: date(2026, 12, 3)), [])
    }

    func testEachDayHasItsOwnId() {
        let now = date(2026, 12, 3)
        XCTAssertEqual(Set(group([("a", now), ("b", date(2026, 12, 1))], now: now).map(\.id)).count, 2)
    }
}
