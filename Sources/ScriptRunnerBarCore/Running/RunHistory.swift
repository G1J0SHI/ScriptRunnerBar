import Foundation

public struct RunRecord: Codable, Equatable, Sendable {
    public let scriptID: String
    public let outcome: RunOutcome
    public let duration: TimeInterval
    public let finishedAt: Date

    public init(scriptID: String, outcome: RunOutcome, duration: TimeInterval, finishedAt: Date = Date()) {
        self.scriptID = scriptID
        self.outcome = outcome
        self.duration = duration
        self.finishedAt = finishedAt
    }

    /// "Last run 5 minutes ago: Failed (exit 1) after 2s", for the list's badge and the menu bar.
    public func summary(now: Date = Date()) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        let when = formatter.localizedString(for: finishedAt, relativeTo: now)
        return "Last run \(when): \(outcome.statusDescription) after \(RunDuration.string(from: duration))"
    }
}

public struct RunHistory: Codable, Equatable, Sendable {
    public static let limit = 100

    public private(set) var records: [RunRecord] = []

    public init(records: [RunRecord] = []) {
        self.records = Array(records.prefix(Self.limit))
    }

    public mutating func record(_ record: RunRecord) {
        records.insert(record, at: 0)
        if records.count > Self.limit { records.removeLast(records.count - Self.limit) }
    }

    public func lastRecord(for scriptID: String) -> RunRecord? {
        records.first { $0.scriptID == scriptID }
    }

    /// The median of the last few successful runs, or nil until there are enough to say what is usual.
    public func typicalDuration(for scriptID: String) -> TimeInterval? {
        let durations = records.lazy
            .filter { $0.scriptID == scriptID && $0.outcome == .success }
            .prefix(Self.typicalSampleSize)
            .map(\.duration)
            .sorted()
        guard durations.count >= Self.typicalMinimumSamples else { return nil }
        let middle = durations.count / 2
        return durations.count.isMultiple(of: 2) ? (durations[middle - 1] + durations[middle]) / 2 : durations[middle]
    }

    /// Slow means well past usual: twice as long, and at least ten seconds more, so a 1 s script taking 3 s isn't news.
    public static func isSlow(elapsed: TimeInterval, typical: TimeInterval) -> Bool {
        elapsed > max(typical * 2, typical + 10)
    }

    static let typicalSampleSize = 10
    static let typicalMinimumSamples = 3

    public var recentScriptIDs: [String] {
        var seen: Set<String> = []
        return records.map(\.scriptID).filter { seen.insert($0).inserted }
    }

    public mutating func forget(scriptID: String) {
        records.removeAll { $0.scriptID == scriptID }
    }
}
