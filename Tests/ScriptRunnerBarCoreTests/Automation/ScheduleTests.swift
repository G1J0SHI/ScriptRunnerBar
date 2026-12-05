@testable import ScriptRunnerBarCore
import XCTest

final class ScheduleTests: XCTestCase {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ zone: String = "UTC") -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone) ?? .gmt
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? Date()
    }

    private func next(_ text: String, after: Date, calendar: Calendar? = nil) throws -> Date? {
        try Schedule.parse(text).nextRun(after: after, calendar: calendar ?? utc)
    }

    // 2026-12-02 is a Wednesday.

    func testDaily() throws {
        XCTAssertEqual(try next("daily 18:30", after: date(2026, 12, 2, 10, 30)), date(2026, 12, 2, 18, 30))
        XCTAssertEqual(try next("daily 18:30", after: date(2026, 12, 2, 18, 30)), date(2026, 12, 3, 18, 30), "strictly after")
        XCTAssertEqual(try next("daily 18:30", after: date(2026, 12, 2, 18, 29)), date(2026, 12, 2, 18, 30))
        XCTAssertEqual(try next("daily 00:00", after: date(2026, 12, 31, 23, 59)), date(2027, 1, 1, 0, 0), "across a year")
    }

    func testSecondsAreIgnoredWhenLookingAhead() throws {
        let start = date(2026, 12, 2, 9, 0).addingTimeInterval(30)
        XCTAssertEqual(try next("daily 09:00", after: start), date(2026, 12, 3, 9, 0))
        XCTAssertEqual(try next("daily 09:01", after: start), date(2026, 12, 2, 9, 1))
    }

    func testWeekdaysAndWeekends() throws {
        XCTAssertEqual(try next("weekdays 09:00", after: date(2026, 12, 2, 10, 30)), date(2026, 12, 3, 9, 0))
        XCTAssertEqual(try next("weekdays 09:00", after: date(2026, 12, 4, 10, 0)), date(2026, 12, 7, 9, 0), "Friday to Monday")
        XCTAssertEqual(try next("weekends 10:00", after: date(2026, 12, 2, 0, 0)), date(2026, 12, 5, 10, 0))
        XCTAssertEqual(try next("weekends 10:00", after: date(2026, 12, 6, 11, 0)), date(2026, 12, 12, 10, 0))
    }

    func testNamedDays() throws {
        XCTAssertEqual(try next("mon,wed 07:30", after: date(2026, 12, 2, 8, 0)), date(2026, 12, 7, 7, 30))
        XCTAssertEqual(try next("fri 17:00", after: date(2026, 12, 2, 0, 0)), date(2026, 12, 4, 17, 0))
        XCTAssertEqual(try next("monday 8:00", after: date(2026, 12, 2, 0, 0)), date(2026, 12, 7, 8, 0))
        XCTAssertEqual(try next("mon-wed 06:00", after: date(2026, 12, 2, 7, 0)), date(2026, 12, 7, 6, 0))
        XCTAssertEqual(try next("sat-mon 06:00", after: date(2026, 12, 2, 7, 0)), date(2026, 12, 5, 6, 0), "a range that wraps the week")
    }

    func testTimeFormats() throws {
        XCTAssertEqual(try next("daily 5:30pm", after: date(2026, 12, 2, 0, 0)), date(2026, 12, 2, 17, 30))
        XCTAssertEqual(try next("daily 9am", after: date(2026, 12, 2, 0, 0)), date(2026, 12, 2, 9, 0))
        XCTAssertEqual(try next("daily 12am", after: date(2026, 12, 2, 1, 0)), date(2026, 12, 3, 0, 0))
        XCTAssertEqual(try next("daily 12pm", after: date(2026, 12, 2, 0, 0)), date(2026, 12, 2, 12, 0))
        XCTAssertEqual(try next("DAILY 09:05", after: date(2026, 12, 2, 0, 0)), date(2026, 12, 2, 9, 5), "case does not matter")
    }

    func testHourlyAndIntervals() throws {
        XCTAssertEqual(try next("hourly", after: date(2026, 12, 2, 10, 30)), date(2026, 12, 2, 11, 0))
        XCTAssertEqual(try next("hourly :15", after: date(2026, 12, 2, 10, 30)), date(2026, 12, 2, 11, 15))
        XCTAssertEqual(try next("every 15m", after: date(2026, 12, 2, 10, 30)), date(2026, 12, 2, 10, 45))
        XCTAssertEqual(try next("every 2h", after: date(2026, 12, 2, 10, 30)), date(2026, 12, 2, 12, 30))
        XCTAssertEqual(try next("every 1d", after: date(2026, 12, 2, 10, 30)), date(2026, 12, 3, 10, 30))
    }

    func testCron() throws {
        XCTAssertEqual(try next("*/15 9-17 * * 1-5", after: date(2026, 12, 2, 10, 30)), date(2026, 12, 2, 10, 45))
        XCTAssertEqual(try next("*/15 9-17 * * 1-5", after: date(2026, 12, 4, 17, 45)), date(2026, 12, 7, 9, 0), "after the last slot of Friday")
        XCTAssertEqual(try next("0 9 * * *", after: date(2026, 12, 2, 10, 0)), date(2026, 12, 3, 9, 0))
        XCTAssertEqual(try next("30 2 1 * *", after: date(2026, 12, 2, 0, 0)), date(2027, 1, 1, 2, 30))
        XCTAssertEqual(try next("0 0 25 12 *", after: date(2026, 12, 26, 0, 0)), date(2027, 12, 25, 0, 0))
        XCTAssertEqual(try next("5,35 * * * *", after: date(2026, 12, 2, 10, 5)), date(2026, 12, 2, 10, 35))
        XCTAssertEqual(try next("0 0 * jan-mar mon-fri", after: date(2026, 12, 2, 0, 0)), date(2027, 1, 1, 0, 0), "names for months and days")
    }

    func testSundayIsZeroOrSevenInCron() throws {
        let sunday = date(2026, 12, 6, 8, 0)
        XCTAssertEqual(try next("0 8 * * 0", after: date(2026, 12, 2, 0, 0)), sunday)
        XCTAssertEqual(try next("0 8 * * 7", after: date(2026, 12, 2, 0, 0)), sunday)
        XCTAssertEqual(try next("0 8 * * sun", after: date(2026, 12, 2, 0, 0)), sunday)
    }

    func testDayOfMonthOrWeekdayWhenBothAreGiven() throws {
        // Cron: the 1st of the month OR any Monday.
        XCTAssertEqual(try next("0 12 1 * mon", after: date(2026, 12, 2, 0, 0)), date(2026, 12, 7, 12, 0))
        XCTAssertEqual(try next("0 12 1 * mon", after: date(2026, 12, 29, 13, 0)), date(2027, 1, 1, 12, 0), "the 1st, a Friday")
    }

    func testALeapDay() throws {
        XCTAssertEqual(try next("0 0 29 2 *", after: date(2026, 12, 2, 0, 0)), date(2028, 2, 29, 0, 0))
    }

    func testAnImpossibleDateHasNoNextRun() throws {
        XCTAssertNil(try next("0 0 31 2 *", after: date(2026, 12, 2, 0, 0)), "there is no 31st of February")
    }

    func testEventsHaveNoClockTime() throws {
        XCTAssertEqual(try Schedule.parse("login").trigger, .event(.login))
        XCTAssertEqual(try Schedule.parse("wake").trigger, .event(.wake))
        XCTAssertNil(try next("login", after: Date()))
    }

    func testBadSchedulesSayWhy() {
        let bad = [
            "", "weekdays", "weekdays 25:00", "daily 9:75", "daily 13pm", "daily banana", "every", "every 0m", "every 30s", "every 10x",
            "*/0 * * * *", "61 * * * *", "* 24 * * *", "* * 0 * *", "* * * 13 *", "* * * * 9", "5-1 * * * *", "1-2-3 * * * *",
            "a b c d e", "banana", "someday 09:00",
        ]
        for text in bad {
            XCTAssertThrowsError(try Schedule.parse(text), text) {
                XCTAssertFalse(($0 as? ScheduleError)?.errorDescription?.isEmpty ?? true, text)
            }
        }
    }

    func testTheNextRunIsAlwaysLaterAndAlwaysFitsTheRule() throws {
        var generator = SeededGenerator(seed: 5)
        let texts = ["daily 18:30", "weekdays 09:00", "*/7 * * * *", "0 9-17/2 * * 1-5", "15 3 1,15 * *", "mon,fri 22:15", "hourly :45"]
        let zones = ["UTC", "America/New_York", "Asia/Kolkata", "Pacific/Auckland"]
        for _ in 0..<400 {
            let zone = zones.randomElement(using: &generator) ?? "UTC"
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: zone) ?? .gmt
            let start = Date(timeIntervalSince1970: Double.random(in: 1_700_000_000...1_830_000_000, using: &generator))
            let text = texts.randomElement(using: &generator) ?? ""
            let schedule = try Schedule.parse(text)
            let found = try XCTUnwrap(schedule.nextRun(after: start, calendar: calendar), "\(text) \(zone)")
            XCTAssertGreaterThan(found, start, "\(text) \(zone)")
            XCTAssertLessThanOrEqual(found.timeIntervalSince(start), 32 * 86400, "\(text) \(zone)")
            let again = try XCTUnwrap(schedule.nextRun(after: found, calendar: calendar))
            XCTAssertGreaterThan(again, found, "runs move forward: \(text) \(zone)")
        }
    }

    func testClocksChangingForDaylightSavingDoNotSkipOrRepeatADay() throws {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        let schedule = try Schedule.parse("daily 02:30")
        var cursor = date(2026, 3, 6, 12, 0, "America/New_York")
        var days: [Int] = []
        for _ in 0..<6 {
            let found = try XCTUnwrap(schedule.nextRun(after: cursor, calendar: newYork))
            days.append(newYork.component(.day, from: found))
            cursor = found
        }
        XCTAssertEqual(days, [7, 8, 9, 10, 11, 12], "one run a day, including the day 02:30 does not exist")
    }
}

@MainActor
final class SchedulerTests: XCTestCase {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        utc.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)) ?? Date()
    }

    private func job(_ id: String, _ text: String) throws -> Scheduler.Job {
        try Scheduler.Job(scriptID: id, schedule: Schedule.parse(text))
    }

    func testRunsWhenDueAndThenWaitsForTheNextTime() throws {
        var now = date(2, 8), ran: [String] = []
        let scheduler = Scheduler(clock: { now }, calendar: utc, run: { ran.append($0) })
        try scheduler.setJobs([job("/s/a.sh", "weekdays 09:00")])

        scheduler.tick(at: date(2, 8, 59))
        XCTAssertEqual(ran, [])
        now = date(2, 9, 0)
        scheduler.tick(at: now)
        XCTAssertEqual(ran, ["/s/a.sh"])
        scheduler.tick(at: date(2, 9, 5))
        XCTAssertEqual(ran.count, 1, "not again the same day")
        XCTAssertEqual(scheduler.upcoming.first?.due, date(3, 9))
        scheduler.tick(at: date(3, 9, 0))
        XCTAssertEqual(ran.count, 2)
        scheduler.stop()
    }

    func testAMacThatSleptThroughSeveralRunsRunsOnce() throws {
        var ran = 0
        let scheduler = Scheduler(clock: { self.date(2, 8) }, calendar: utc, run: { _ in ran += 1 })
        try scheduler.setJobs([job("/s/a.sh", "every 15m")])
        scheduler.tick(at: date(2, 14))
        XCTAssertEqual(ran, 1, "six hours of missed runs are one run")
        XCTAssertEqual(scheduler.upcoming.first?.due, date(2, 14, 15))
        scheduler.stop()
    }

    func testAScriptThatTriggersItselfIsNotRunInALoop() throws {
        var ran = 0
        let scheduler = Scheduler(clock: { self.date(2, 8) }, calendar: utc, minimumGap: 60, run: { _ in ran += 1 })
        try scheduler.setJobs([job("/s/a.sh", "daily 09:00"), job("/s/a.sh", "daily 09:00")])
        scheduler.tick(at: date(2, 9))
        XCTAssertEqual(ran, 1, "two jobs for one script at the same moment run it once")
        scheduler.stop()
    }

    func testLoginAndWakeJobsRunOnTheirEventOnly() throws {
        var ran: [String] = []
        let scheduler = Scheduler(clock: { self.date(2, 8) }, calendar: utc, run: { ran.append($0) })
        try scheduler.setJobs([job("/s/login.sh", "login"), job("/s/wake.sh", "wake"), job("/s/clock.sh", "daily 09:00")])
        scheduler.tick(at: date(2, 8, 30))
        XCTAssertEqual(ran, [], "events never fire from the clock")
        scheduler.fire(.login)
        XCTAssertEqual(ran, ["/s/login.sh"])
        scheduler.fire(.wake)
        XCTAssertEqual(ran, ["/s/login.sh", "/s/wake.sh"])
        XCTAssertEqual(scheduler.upcoming.map(\.scriptID), ["/s/clock.sh"], "only clock jobs have an upcoming time")
        scheduler.stop()
    }

    func testReplacingJobsForgetsTheOldOnes() throws {
        var ran: [String] = []
        let scheduler = Scheduler(clock: { self.date(2, 8) }, calendar: utc, run: { ran.append($0) })
        try scheduler.setJobs([job("/s/old.sh", "daily 09:00")])
        try scheduler.setJobs([job("/s/new.sh", "daily 09:00")])
        scheduler.tick(at: date(2, 9))
        XCTAssertEqual(ran, ["/s/new.sh"])
        scheduler.stop()
        scheduler.tick(at: date(3, 9))
        XCTAssertEqual(ran, ["/s/new.sh"], "stopped means nothing runs")
    }

    func testUpcomingIsSortedByTime() throws {
        let scheduler = Scheduler(clock: { self.date(2, 8) }, calendar: utc, run: { _ in })
        try scheduler.setJobs([job("/s/late.sh", "daily 20:00"), job("/s/soon.sh", "daily 08:30")])
        XCTAssertEqual(scheduler.upcoming.map(\.scriptID), ["/s/soon.sh", "/s/late.sh"])
        scheduler.stop()
    }
}

final class PathWatcherTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("srb-watch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var count: Int { lock.withLock { value } }
        func increment() { lock.withLock { value += 1 } }
    }

    func testManyChangesAreOneEventAfterQuiet() throws {
        let counter = Counter()
        let watcher = PathWatcher(url: directory, debounce: 0.25) { counter.increment() }
        XCTAssertTrue(watcher.start())
        for index in 0..<10 { try "x".write(to: directory.appendingPathComponent("f\(index).txt"), atomically: true, encoding: .utf8) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        XCTAssertEqual(counter.count, 0, "nothing until it has been quiet")
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        XCTAssertEqual(counter.count, 1, "ten files, one event")

        try "y".write(to: directory.appendingPathComponent("later.txt"), atomically: true, encoding: .utf8)
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        XCTAssertEqual(counter.count, 2, "a later change is a new event")
        watcher.stop()
    }

    func testAMissingPathCannotBeWatched() {
        XCTAssertFalse(PathWatcher(url: directory.appendingPathComponent("nope"), onChange: {}).start())
    }

    func testStoppingMeansNoMoreEvents() throws {
        let counter = Counter()
        let watcher = PathWatcher(url: directory, debounce: 0.1) { counter.increment() }
        XCTAssertTrue(watcher.start())
        watcher.stop()
        try "x".write(to: directory.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertEqual(counter.count, 0)
    }

    func testAFileCanBeWatchedToo() throws {
        let file = directory.appendingPathComponent("watched.txt")
        try "one".write(to: file, atomically: true, encoding: .utf8)
        let counter = Counter()
        let watcher = PathWatcher(url: file, debounce: 0.15) { counter.increment() }
        XCTAssertTrue(watcher.start())
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        handle.write(Data("two".utf8))
        try handle.close()
        RunLoop.main.run(until: Date().addingTimeInterval(0.7))
        XCTAssertEqual(counter.count, 1)
        watcher.stop()
    }
}
