import Foundation

public enum ScheduleError: LocalizedError, Equatable {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let reason): reason
        }
    }
}

/// When a script runs by itself: `# @schedule weekdays 09:00`, `every 15m`, `daily 18:30`, `mon,wed 07:30`,
/// a five-field cron line, or `login` and `wake`.
public struct Schedule: Equatable, Sendable {
    public enum Event: String, Sendable {
        case login, wake
    }

    /// Cron's rules: a minute, hour, day of month, month and weekday must each be in its set. When both day of month
    /// and weekday are restricted, either one matching is enough, as cron does it.
    public struct CalendarRule: Equatable, Sendable {
        var minutes: Set<Int>
        var hours: Set<Int>
        var days: Set<Int>
        var months: Set<Int>
        var weekdays: Set<Int>
        var daysRestricted: Bool
        var weekdaysRestricted: Bool
    }

    public enum Trigger: Equatable, Sendable {
        case calendar(CalendarRule)
        case interval(TimeInterval)
        case event(Event)
    }

    public let trigger: Trigger
    public let text: String

    // MARK: - Reading

    public static func parse(_ raw: String) throws -> Schedule {
        let text = raw.trimmingCharacters(in: .whitespaces)
        let words = text.lowercased().split(separator: " ").map(String.init)
        guard let first = words.first else { throw ScheduleError.invalid("A schedule can\u{2019}t be empty.") }

        switch first {
        case "login": return Schedule(trigger: .event(.login), text: text)
        case "wake": return Schedule(trigger: .event(.wake), text: text)
        case "every": return try Schedule(trigger: .interval(interval(words.dropFirst().joined())), text: text)
        case "hourly":
            let minute = words.count > 1 ? try minuteOfHour(words[1]) : 0
            return Schedule(trigger: .calendar(rule(minutes: [minute], hours: Set(0...23))), text: text)
        case "daily": return try Schedule(trigger: .calendar(rule(minutes: time(words, at: 1).minutes, hours: time(words, at: 1).hours)), text: text)
        case "weekdays": return try weekly(words, weekdays: [2, 3, 4, 5, 6], text: text)
        case "weekends": return try weekly(words, weekdays: [1, 7], text: text)
        default:
            if words.count == 5 { return try Schedule(trigger: .calendar(cron(words)), text: text) }
            if let days = try? weekdayList(first) { return try weekly(words, weekdays: days, text: text) }
            throw ScheduleError.invalid("\u{201C}\(text)\u{201D} isn\u{2019}t a schedule. Try \u{201C}weekdays 09:00\u{201D}, \u{201C}every 15m\u{201D} or \u{201C}0 9 * * 1-5\u{201D}.")
        }
    }

    private static func rule(minutes: Set<Int>, hours: Set<Int>, weekdays: Set<Int> = Set(1...7)) -> CalendarRule {
        CalendarRule(minutes: minutes, hours: hours, days: Set(1...31), months: Set(1...12), weekdays: weekdays,
                     daysRestricted: false, weekdaysRestricted: weekdays.count < 7)
    }

    private static func weekly(_ words: [String], weekdays: Set<Int>, text: String) throws -> Schedule {
        let (hours, minutes) = try time(words, at: 1)
        return Schedule(trigger: .calendar(rule(minutes: minutes, hours: hours, weekdays: weekdays)), text: text)
    }

    private static func interval(_ text: String) throws -> TimeInterval {
        guard let unit = text.last, let amount = Double(text.dropLast()), amount > 0 else {
            throw ScheduleError.invalid("Write an interval like \u{201C}every 15m\u{201D}, \u{201C}every 2h\u{201D} or \u{201C}every 1d\u{201D}.")
        }
        let seconds: Double
        switch unit {
        case "m": seconds = amount * 60
        case "h": seconds = amount * 3600
        case "d": seconds = amount * 86400
        default: throw ScheduleError.invalid("Use m for minutes, h for hours or d for days.")
        }
        guard seconds >= 60 else { throw ScheduleError.invalid("The shortest interval is one minute.") }
        return seconds
    }

    private static func minuteOfHour(_ text: String) throws -> Int {
        guard let minute = Int(text.trimmingCharacters(in: CharacterSet(charactersIn: ":"))), (0...59).contains(minute) else {
            throw ScheduleError.invalid("A minute is 0 to 59.")
        }
        return minute
    }

    /// `09:00`, `9:30`, `17:45`, `9am`, `5:30pm`.
    private static func time(_ words: [String], at index: Int) throws -> (hours: Set<Int>, minutes: Set<Int>) {
        guard words.count > index else { throw ScheduleError.invalid("Add a time, like 09:00.") }
        var text = words[index]
        var meridiem: String?
        for suffix in ["am", "pm"] where text.hasSuffix(suffix) {
            meridiem = suffix
            text = String(text.dropLast(2))
        }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count <= 2, var hour = Int(parts[0]), let minute = parts.count == 2 ? Int(parts[1]) : 0, (0...59).contains(minute) else {
            throw ScheduleError.invalid("\u{201C}\(words[index])\u{201D} isn\u{2019}t a time. Use 09:00, 17:30 or 9am.")
        }
        if let meridiem {
            guard (1...12).contains(hour) else { throw ScheduleError.invalid("With am or pm the hour is 1 to 12.") }
            hour = hour % 12 + (meridiem == "pm" ? 12 : 0)
        }
        guard (0...23).contains(hour) else { throw ScheduleError.invalid("An hour is 0 to 23.") }
        return ([hour], [minute])
    }

    private static let weekdayNames = ["sun": 1, "mon": 2, "tue": 3, "wed": 4, "thu": 5, "fri": 6, "sat": 7]

    private static func weekdayIndex(_ name: String) -> Int? {
        weekdayNames[String(name.prefix(3))].flatMap { name.count >= 3 ? $0 : nil }
    }

    /// `mon`, `mon,wed,fri`, `mon-fri`, `monday`.
    private static func weekdayList(_ text: String) throws -> Set<Int> {
        var days = Set<Int>()
        for part in text.split(separator: ",") {
            let bounds = part.split(separator: "-").map(String.init)
            if bounds.count == 2, let low = weekdayIndex(bounds[0]), let high = weekdayIndex(bounds[1]) {
                var day = low
                days.insert(day)
                while day != high {
                    day = day % 7 + 1
                    days.insert(day)
                }
            } else if bounds.count == 1, let day = weekdayIndex(bounds[0]) {
                days.insert(day)
            } else {
                throw ScheduleError.invalid("\u{201C}\(part)\u{201D} isn\u{2019}t a day of the week.")
            }
        }
        return days
    }

    // MARK: - Cron

    private static let monthNames = ["jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6, "jul": 7, "aug": 8, "sep": 9, "oct": 10, "nov": 11, "dec": 12]

    private static func cron(_ fields: [String]) throws -> CalendarRule {
        let minutes = try cronField(fields[0], range: 0...59, names: [:], label: "minute")
        let hours = try cronField(fields[1], range: 0...23, names: [:], label: "hour")
        let days = try cronField(fields[2], range: 1...31, names: [:], label: "day of month")
        let months = try cronField(fields[3], range: 1...12, names: monthNames, label: "month")
        let rawDays = try cronField(fields[4], range: 0...7, names: ["sun": 0, "mon": 1, "tue": 2, "wed": 3, "thu": 4, "fri": 5, "sat": 6], label: "weekday")
        let weekdays = Set(rawDays.map { ($0 % 7) + 1 })
        return CalendarRule(minutes: minutes, hours: hours, days: days, months: months, weekdays: weekdays,
                            daysRestricted: fields[2] != "*", weekdaysRestricted: fields[4] != "*")
    }

    private static func cronField(_ field: String, range: ClosedRange<Int>, names: [String: Int], label: String) throws -> Set<Int> {
        func number(_ text: String) throws -> Int {
            if let value = Int(text) { return value }
            if let value = names[String(text.prefix(3))], text.count >= 3 { return value }
            throw ScheduleError.invalid("\u{201C}\(text)\u{201D} isn\u{2019}t a valid \(label).")
        }
        var result = Set<Int>()
        for part in field.split(separator: ",") {
            let stepParts = part.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            guard stepParts.count <= 2 else { throw ScheduleError.invalid("Too many slashes in \u{201C}\(part)\u{201D}.") }
            let step = stepParts.count == 2 ? Int(stepParts[1]) : 1
            guard let step, step > 0 else { throw ScheduleError.invalid("A step must be a positive number, as in */15.") }
            let low: Int, high: Int
            if stepParts[0] == "*" {
                (low, high) = (range.lowerBound, range.upperBound)
            } else if stepParts[0].contains("-") {
                let bounds = stepParts[0].split(separator: "-").map(String.init)
                guard bounds.count == 2 else { throw ScheduleError.invalid("\u{201C}\(part)\u{201D} isn\u{2019}t a valid range.") }
                (low, high) = try (number(bounds[0]), number(bounds[1]))
            } else {
                low = try number(stepParts[0])
                high = stepParts.count == 2 ? range.upperBound : low
            }
            guard range.contains(low), range.contains(high), low <= high else {
                throw ScheduleError.invalid("The \(label) must be between \(range.lowerBound) and \(range.upperBound).")
            }
            result.formUnion(stride(from: low, through: high, by: step))
        }
        return result
    }

    // MARK: - When next

    /// The first time after `date` this schedule is due; nil for events, which have no clock time.
    public func nextRun(after date: Date, calendar: Calendar = .current) -> Date? {
        switch trigger {
        case .event: nil
        case .interval(let seconds): date.addingTimeInterval(seconds)
        case .calendar(let rule): Self.next(rule, after: date, calendar: calendar)
        }
    }

    private static func next(_ rule: CalendarRule, after date: Date, calendar: Calendar) -> Date? {
        // Whole minutes only: start from the next one.
        guard let start = calendar.date(from: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)),
              let firstMinute = calendar.date(byAdding: .minute, value: 1, to: start) else { return nil }
        var day = calendar.startOfDay(for: firstMinute)
        // Five years covers every month and weekday combination, including a 29th of February.
        for _ in 0..<(366 * 5) {
            if matches(day: day, rule, calendar: calendar) {
                for hour in rule.hours.sorted() {
                    for minute in rule.minutes.sorted() {
                        guard let candidate = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) else { continue }
                        if candidate >= firstMinute, calendar.startOfDay(for: candidate) == day { return candidate }
                    }
                }
            }
            guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            day = tomorrow
        }
        return nil
    }

    private static func matches(day: Date, _ rule: CalendarRule, calendar: Calendar) -> Bool {
        let parts = calendar.dateComponents([.month, .day, .weekday], from: day)
        guard rule.months.contains(parts.month ?? 0) else { return false }
        let dayMatches = rule.days.contains(parts.day ?? 0), weekdayMatches = rule.weekdays.contains(parts.weekday ?? 0)
        if rule.daysRestricted, rule.weekdaysRestricted { return dayMatches || weekdayMatches }
        return dayMatches && weekdayMatches
    }
}
