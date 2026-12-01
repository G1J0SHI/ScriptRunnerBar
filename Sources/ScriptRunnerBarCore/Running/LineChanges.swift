import Foundation

public enum LineChanges {
    /// Indexes into `current`'s lines. Each previous line matches only once,
    /// so a duplicated line shows up as new.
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
