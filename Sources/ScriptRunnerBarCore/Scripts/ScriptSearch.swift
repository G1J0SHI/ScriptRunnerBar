import Foundation

/// Ranks scripts against the filter, best first: an exact or prefix name match,
/// then a substring, then a loose subsequence that favours word starts
/// ("gst" finds Git Standup). Descriptions and folders only match as plain
/// substrings, so long text doesn't drown the list in accidental hits. Each
/// word typed must match somewhere; recently and often run scripts win ties.
public enum ScriptSearch {
    public static func score(_ script: Script, query: String) -> Int? {
        let terms = query.split(whereSeparator: \.isWhitespace).map { Name(String($0)) }
        guard !terms.isEmpty else { return 0 }
        let names = [script.displayName, script.filename].map(Name.init)
        let texts = [script.subtitle, script.group].compactMap { $0 }.map(Name.init)

        var total = 0
        for term in terms {
            let nameScore = names.compactMap { score(of: term, in: $0) }.max()
            let textScore = texts.contains { $0.folded.contains(term.folded) } ? 100 : nil
            guard let best = [nameScore, textScore].compactMap({ $0 }).max() else { return nil }
            total += best
        }
        return total
    }

    /// The scripts that match, best first; equal scores keep their list order.
    public static func rank(_ scripts: [Script], query: String, history: RunHistory = RunHistory()) -> [Script] {
        let boosts = recencyBoosts(from: history)
        return scripts.enumerated()
            .compactMap { offset, script in
                score(script, query: query).map { (script, $0 + (boosts[script.id] ?? 0), offset) }
            }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 < $1.2 }
            .map(\.0)
    }

    /// Up to +40 for the most recent script, plus up to +20 for frequent ones:
    /// enough to order similar matches, never enough to beat a better match.
    static func recencyBoosts(from history: RunHistory) -> [Script.ID: Int] {
        var boosts: [Script.ID: Int] = [:]
        for (index, id) in history.recentScriptIDs.enumerated() {
            boosts[id] = max(0, 40 - index * 4)
        }
        for record in history.records {
            boosts[record.scriptID, default: 0] += 2
        }
        return boosts.mapValues { min($0, 60) }
    }

    // MARK: - Scoring one name

    /// Text folded for comparison, plus where each word starts.
    struct Name {
        let folded: String
        let characters: [Character]
        let wordStarts: Set<Int>

        init(_ text: String) {
            let original = Array(text.folding(options: .diacriticInsensitive, locale: nil))
            characters = original.map { Character($0.lowercased()) }
            folded = String(characters)
            var starts: Set<Int> = []
            for (index, char) in original.enumerated() {
                let previous = index > 0 ? original[index - 1] : nil
                let afterSeparator = previous.map { !$0.isLetter && !$0.isNumber } ?? true
                let camelHump = previous?.isLowercase == true && char.isUppercase
                if (char.isLetter || char.isNumber) && (afterSeparator || camelHump) { starts.insert(index) }
            }
            wordStarts = starts
        }
    }

    static func score(of term: Name, in name: Name) -> Int? {
        if name.folded == term.folded { return 1000 }
        if name.folded.hasPrefix(term.folded) { return 900 - min(name.characters.count - term.characters.count, 99) }
        if let range = name.folded.range(of: term.folded) {
            let offset = name.folded.distance(from: name.folded.startIndex, to: range.lowerBound)
            let atWordStart = name.wordStarts.contains(offset)
            return (atWordStart ? 750 : 650) - min(offset, 50)
        }
        guard term.characters.count >= 2 else { return nil }
        let candidates = [subsequence(term, in: name, preferWordStarts: true), subsequence(term, in: name, preferWordStarts: false)]
        return candidates.compactMap { $0 }.max()
    }

    /// Matches each typed character in order. Initials ("du" for Disk Usage)
    /// beat a substring buried mid-word; otherwise word starts and runs of
    /// consecutive characters score, gaps cost, and it stays below any substring.
    private static func subsequence(_ term: Name, in name: Name, preferWordStarts: Bool) -> Int? {
        var position = 0
        var previous: Int?
        var score = 300
        var onlyWordStarts = true
        for char in term.characters {
            let remaining = position..<name.characters.count
            let wordStart = preferWordStarts ? remaining.first { name.wordStarts.contains($0) && name.characters[$0] == char } : nil
            guard let found = wordStart ?? remaining.first(where: { name.characters[$0] == char }) else { return nil }
            if name.wordStarts.contains(found) { score += 30 } else { onlyWordStarts = false }
            if let previous, found == previous + 1 { score += 15 }
            score -= min(found - position, 10)
            previous = found
            position = found + 1
        }
        return onlyWordStarts ? 700 + min(term.characters.count * 5, 40) : min(score, 640)
    }
}
