import Foundation

/// Where each line of a text starts, in UTF-16 offsets (what NSTextView counts in), so turning a position into a
/// line number is a binary search instead of counting newlines on every scroll event.
public struct LineStarts: Equatable, Sendable {
    public let offsets: [Int]

    public init(_ text: String) {
        var offsets = [0], position = 0
        for unit in text.utf16 {
            position += 1
            if unit == 10 { offsets.append(position) }
        }
        self.offsets = offsets
    }

    public var lineCount: Int { offsets.count }

    /// The one-based line a UTF-16 offset falls on. Offsets past the end are on the last line.
    public func line(containing offset: Int) -> Int {
        var low = 0, high = offsets.count
        while low < high {
            let middle = (low + high) / 2
            if offsets[middle] <= offset { low = middle + 1 } else { high = middle }
        }
        return max(low, 1)
    }

    /// Where a one-based line starts, clamped to the lines there are.
    public func offset(ofLine line: Int) -> Int {
        offsets[min(max(line, 1), offsets.count) - 1]
    }
}
