import Foundation

/// One finished run, as remembered across launches.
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
}

/// Recent runs, newest first, capped so storage never grows without bound.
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

    /// Distinct scripts, most recently run first.
    public var recentScriptIDs: [String] {
        var seen: Set<String> = []
        return records.map(\.scriptID).filter { seen.insert($0).inserted }
    }

    public mutating func forget(scriptID: String) {
        records.removeAll { $0.scriptID == scriptID }
    }
}
