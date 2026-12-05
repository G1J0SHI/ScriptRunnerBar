import Foundation

public struct DiffLine: Equatable, Sendable {
    public enum Kind: Sendable {
        case same, added, removed
    }

    public let kind: Kind
    public let text: String
    public let oldNumber: Int?
    public let newNumber: Int?
}

/// What changed between two texts, line by line. Reused wherever two versions of something are compared.
public enum LineDiff {
    private static let maxCells = 4_000_000

    public static func diff(old: String, new: String) -> [DiffLine] {
        let before = old.components(separatedBy: "\n"), after = new.components(separatedBy: "\n")
        var lead = 0
        while lead < min(before.count, after.count), before[lead] == after[lead] { lead += 1 }
        var trail = 0
        while trail < min(before.count, after.count) - lead, before[before.count - 1 - trail] == after[after.count - 1 - trail] { trail += 1 }

        let middleOld = Array(before[lead..<(before.count - trail)]), middleNew = Array(after[lead..<(after.count - trail)])
        var result: [DiffLine] = (0..<lead).map { DiffLine(kind: .same, text: before[$0], oldNumber: $0 + 1, newNumber: $0 + 1) }
        result += changes(middleOld, middleNew, oldOffset: lead, newOffset: lead)
        result += (0..<trail).map { offset in
            let (oldIndex, newIndex) = (before.count - trail + offset, after.count - trail + offset)
            return DiffLine(kind: .same, text: before[oldIndex], oldNumber: oldIndex + 1, newNumber: newIndex + 1)
        }
        return result
    }

    /// `+`/`-` lines with a few lines of context, like `diff -u` without the headers.
    public static func unified(_ lines: [DiffLine], context: Int = 3) -> String {
        let changed = Set(lines.indices.filter { lines[$0].kind != .same })
        guard !changed.isEmpty else { return "" }
        let keep = lines.indices.filter { index in (max(0, index - context)...min(lines.count - 1, index + context)).contains { changed.contains($0) } }
        var output: [String] = [], previous = -2
        for index in keep {
            if index != previous + 1 { output.append("@@ line \(lines[index].oldNumber ?? lines[index].newNumber ?? 0) @@") }
            let prefix = switch lines[index].kind {
            case .same: " "
            case .added: "+"
            case .removed: "-"
            }
            output.append(prefix + lines[index].text)
            previous = index
        }
        return output.joined(separator: "\n")
    }

    public static func hasChanges(_ lines: [DiffLine]) -> Bool { lines.contains { $0.kind != .same } }

    // MARK: - Matching the middle

    private static func changes(_ old: [String], _ new: [String], oldOffset: Int, newOffset: Int) -> [DiffLine] {
        func removed(_ index: Int) -> DiffLine { DiffLine(kind: .removed, text: old[index], oldNumber: oldOffset + index + 1, newNumber: nil) }
        func added(_ index: Int) -> DiffLine { DiffLine(kind: .added, text: new[index], oldNumber: nil, newNumber: newOffset + index + 1) }
        if old.isEmpty { return new.indices.map(added) }
        if new.isEmpty { return old.indices.map(removed) }
        guard old.count * new.count <= maxCells else { return old.indices.map(removed) + new.indices.map(added) }

        var table = Array(repeating: Array(repeating: 0, count: new.count + 1), count: old.count + 1)
        for row in stride(from: old.count - 1, through: 0, by: -1) {
            for column in stride(from: new.count - 1, through: 0, by: -1) {
                table[row][column] = old[row] == new[column] ? table[row + 1][column + 1] + 1 : max(table[row + 1][column], table[row][column + 1])
            }
        }
        var result: [DiffLine] = []
        var row = 0, column = 0
        while row < old.count || column < new.count {
            if row < old.count, column < new.count, old[row] == new[column] {
                result.append(DiffLine(kind: .same, text: old[row], oldNumber: oldOffset + row + 1, newNumber: newOffset + column + 1))
                row += 1
                column += 1
            } else if row < old.count, column == new.count || table[row + 1][column] >= table[row][column + 1] {
                // Removed before added, as `diff -u` shows a changed line.
                result.append(removed(row))
                row += 1
            } else {
                result.append(added(column))
                column += 1
            }
        }
        return result
    }
}
