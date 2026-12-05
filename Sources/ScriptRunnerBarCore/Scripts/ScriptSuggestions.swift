import Foundation

/// "Did you mean...?" for a name that matched nothing: the search ranking first, then near misses by typing error.
public enum ScriptSuggestions {
    public static func nearest(to query: String, in scripts: [Script], history: RunHistory = RunHistory(), limit: Int = 3) -> [Script] {
        var found = ScriptSearch.rank(scripts, query: query, history: history)
        let wanted = query.lowercased()
        let allowed = max(1, wanted.count / 3)
        let typos = scripts.compactMap { script -> (Script, Int)? in
            guard !found.contains(where: { $0.id == script.id }) else { return nil }
            let names = [script.filename, (script.filename as NSString).deletingPathExtension, script.displayName]
            let distance = names.map { distance(wanted, $0.lowercased()) }.min() ?? .max
            return distance <= allowed ? (script, distance) : nil
        }
        found += typos.sorted { ($0.1, $0.0.filename) < ($1.1, $1.0.filename) }.map(\.0)
        return Array(found.prefix(limit))
    }

    /// Edits to turn one word into the other, where swapping two neighbouring letters counts as one.
    static func distance(_ first: String, _ second: String) -> Int {
        let left = Array(first), right = Array(second)
        if left.isEmpty { return right.count }
        if right.isEmpty { return left.count }
        var table = Array(repeating: Array(repeating: 0, count: right.count + 1), count: left.count + 1)
        for row in 0...left.count { table[row][0] = row }
        for column in 0...right.count { table[0][column] = column }
        for row in 1...left.count {
            for column in 1...right.count {
                let cost = left[row - 1] == right[column - 1] ? 0 : 1
                table[row][column] = min(table[row - 1][column] + 1, table[row][column - 1] + 1, table[row - 1][column - 1] + cost)
                if row > 1, column > 1, left[row - 1] == right[column - 2], left[row - 2] == right[column - 1] {
                    table[row][column] = min(table[row][column], table[row - 2][column - 2] + 1)
                }
            }
        }
        return table[left.count][right.count]
    }
}
