import Foundation

/// Which lines of a repeated run's output weren't in the previous run's, so a
/// repeating tab can highlight what changed.
public enum LineChanges {
    /// Indexes into `current`'s lines. A line counts as unchanged while the
    /// previous output still has an unused copy of it, so a duplicated line
    /// shows up as new.
    public static func changedLines(from previous: String, to current: String) -> [Int] {
        var unused: [Substring: Int] = [:]
        for line in previous.split(separator: "\n", omittingEmptySubsequences: false) {
            unused[line, default: 0] += 1
        }
        return current.split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { index, line in
            if let count = unused[line], count > 0 {
                unused[line] = count - 1
                return nil
            }
            return line.trimmingCharacters(in: .whitespaces).isEmpty ? nil : index
        }
    }
}
