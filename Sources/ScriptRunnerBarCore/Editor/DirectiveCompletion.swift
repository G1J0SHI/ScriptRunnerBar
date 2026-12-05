import Foundation

public struct DirectiveHelp: Equatable, Sendable {
    public let name: String
    public let summary: String
    public let example: String
}

/// Typing `# @` offers the header lines ScriptRunnerBar understands.
public enum DirectiveCompletion {
    public static let all: [DirectiveHelp] = [
        DirectiveHelp(name: "name", summary: "The name shown in the list", example: "# @name: Daily Standup"),
        DirectiveHelp(name: "description", summary: "One line under the name", example: "# @description: What I did, per day"),
        DirectiveHelp(name: "arg", summary: "A typed argument: choice, number, flag, file, folder, repo or secret",
                      example: "# @arg mode: today|yesterday|week = today"),
        DirectiveHelp(name: "confirm", summary: "Ask before every run", example: "# @confirm: Really deploy to production?"),
        DirectiveHelp(name: "cwd", summary: "The folder the script runs in", example: "# @cwd: ~/Code/project"),
        DirectiveHelp(name: "schedule", summary: "Run on a schedule (needs triggers switched on)", example: "# @schedule weekdays 09:00"),
        DirectiveHelp(name: "watch", summary: "Run when a folder changes (needs triggers switched on)", example: "# @watch ~/Downloads"),
        DirectiveHelp(name: "highlight", summary: "Colour output lines that match", example: "# @highlight \"BUILD FAILED\" red"),
        DirectiveHelp(name: "terminal", summary: "Run in your terminal app (htop, vim, fzf, ssh)", example: "# @terminal"),
        DirectiveHelp(name: "mcp", summary: "Offer this script to AI assistants through srb mcp", example: "# @mcp"),
        DirectiveHelp(name: "requires", summary: "Tools the script needs; checked before it runs", example: "# @requires git jq"),
        DirectiveHelp(name: "notify", summary: "Notify when the output matches", example: "# @notify \"deploy finished\""),
    ]

    public struct Suggestion: Equatable, Sendable {
        public let replacing: Range<Int>
        public let items: [DirectiveHelp]
    }

    /// Suggestions for a comment line like `# @ar` with the caret at its end; nil anywhere else.
    public static func suggestions(forLine line: String, caret: Int) -> Suggestion? {
        let units = Array(line.utf16)
        guard caret >= 0, caret <= units.count else { return nil }
        let head = String(utf16CodeUnits: Array(units[..<caret]), count: caret)
        let trimmed = head.drop { $0 == " " || $0 == "\t" }
        guard let marker = ["#", "//", "--"].first(where: { trimmed.hasPrefix($0) }) else { return nil }
        let afterMarker = trimmed.dropFirst(marker.count).drop { $0 == " " }
        guard afterMarker.first == "@" else { return nil }
        let typed = String(afterMarker.dropFirst())
        guard typed.allSatisfy({ $0.isLetter || $0 == "." }) else { return nil }
        let items = all.filter { typed.isEmpty || $0.name.hasPrefix(typed.lowercased()) }
        guard !items.isEmpty, !all.contains(where: { $0.name == typed }) else { return nil }
        let start = caret - (typed as NSString).length
        return Suggestion(replacing: start..<caret, items: items)
    }
}
