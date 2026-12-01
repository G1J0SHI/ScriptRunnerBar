import Foundation

/// Text that keeps only its newest `limit` characters, trimmed in batches
/// (at 125%) so endless output can't use all the memory.
public struct BoundedText: Sendable {
    public let limit: Int
    public private(set) var value = ""
    public private(set) var discardedCount = 0
    private var count = 0

    public init(limit: Int) {
        self.limit = limit
    }

    public mutating func append(_ text: String) {
        value += text
        count += text.count
        guard count > limit + limit / 4 else { return }
        let excess = count - limit
        value = String(value.dropFirst(excess))
        count -= excess
        discardedCount += excess
    }

    public mutating func removeAll() {
        value = ""
        count = 0
        discardedCount = 0
    }
}
