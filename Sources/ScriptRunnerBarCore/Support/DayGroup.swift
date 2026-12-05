import Foundation

public struct DayGroup<Item> {
    public let title: String
    public let items: [Item]
}

extension DayGroup: Identifiable {
    public var id: String { title }
}

extension DayGroup: Equatable where Item: Equatable {}

public enum DayGrouping {
    /// `items` newest first, grouped under the day each happened: Today, Yesterday, then the date.
    public static func group<Item>(
        _ items: [Item], date: (Item) -> Date, now: Date = Date(), calendar: Calendar = .current
    ) -> [DayGroup<Item>] {
        var days: [(start: Date, items: [Item])] = []
        for item in items {
            let start = calendar.startOfDay(for: date(item))
            if let last = days.last, last.start == start {
                days[days.count - 1].items.append(item)
            } else {
                days.append((start, [item]))
            }
        }
        return days.map { DayGroup(title: title(for: $0.start, now: now, calendar: calendar), items: $0.items) }
    }

    static func title(for day: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = calendar.locale ?? .current
        formatter.timeZone = calendar.timeZone
        let sameYear = calendar.isDate(day, equalTo: now, toGranularity: .year)
        formatter.setLocalizedDateFormatFromTemplate(sameYear ? "EEEEdMMM" : "EEEEdMMMy")
        return formatter.string(from: day)
    }
}
