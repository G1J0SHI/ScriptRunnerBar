import Foundation

public enum RuleColor: String, CaseIterable, Sendable {
    case red, green, yellow, blue, magenta, cyan, gray
}

/// `# @highlight "BUILD FAILED" red` colours output lines that match; `# @notify "deploy finished"` sends a notification
/// when the output contains it. A match is plain text, ignoring case, unless it is written `/regex/`.
public struct OutputRules: Equatable, Sendable {
    public struct Highlight: Equatable, Sendable {
        public let pattern: Pattern
        public let color: RuleColor
    }

    public struct Pattern: Equatable, Sendable {
        let text: String
        let isRegex: Bool

        init?(_ raw: String) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.count > 2, trimmed.hasPrefix("/"), trimmed.hasSuffix("/") {
                text = String(trimmed.dropFirst().dropLast())
                isRegex = true
                guard (try? NSRegularExpression(pattern: text)) != nil else { return nil }
            } else {
                text = trimmed
                isRegex = false
            }
            guard !text.isEmpty else { return nil }
        }

        func matches(_ line: String) -> Bool {
            if isRegex { return line.range(of: text, options: [.regularExpression, .caseInsensitive]) != nil }
            return line.range(of: text, options: .caseInsensitive) != nil
        }
    }

    public let highlights: [Highlight]
    public let notifications: [Pattern]

    public var isEmpty: Bool { highlights.isEmpty && notifications.isEmpty }

    public init(highlights rawHighlights: [String], notifications rawNotifications: [String]) {
        highlights = rawHighlights.compactMap(Self.parseHighlight)
        notifications = rawNotifications.compactMap { Pattern(Self.unquoted($0)) }
    }

    /// The colour of the first rule that matches this line.
    public func color(for line: String) -> RuleColor? {
        highlights.first { $0.pattern.matches(line) }?.color
    }

    /// The first notification text found in the output, or nil.
    public func notificationMatch(in output: String) -> String? {
        notifications.first { $0.matches(output) }?.text
    }

    private static func unquoted(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2, let quote = trimmed.first, quote == "\"" || quote == "'", trimmed.last == quote else { return trimmed }
        return String(trimmed.dropFirst().dropLast())
    }

    /// `"BUILD FAILED" red`, `'warning' yellow`, `/err(or)?/ red`, or an unquoted single word then a colour.
    private static func parseHighlight(_ raw: String) -> Highlight? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        let patternText: String, colourText: String
        if let quote = trimmed.first, quote == "\"" || quote == "'", let close = trimmed.dropFirst().firstIndex(of: quote) {
            patternText = String(trimmed[trimmed.index(after: trimmed.startIndex)..<close])
            colourText = String(trimmed[trimmed.index(after: close)...])
        } else if let space = trimmed.lastIndex(of: " ") {
            patternText = String(trimmed[..<space])
            colourText = String(trimmed[space...])
        } else {
            return nil
        }
        guard let color = RuleColor(rawValue: colourText.trimmingCharacters(in: .whitespaces).lowercased()),
              let pattern = Pattern(patternText) else { return nil }
        return Highlight(pattern: pattern, color: color)
    }
}

public extension RuleColor {
    var ansi: ANSIColor {
        switch self {
        case .red: .palette(1)
        case .green: .palette(2)
        case .yellow: .palette(3)
        case .blue: .palette(4)
        case .magenta: .palette(5)
        case .cyan: .palette(6)
        case .gray: .palette(8)
        }
    }
}

public extension OutputRules {
    /// The output with every line that matches a `@highlight` rule recoloured. A line that arrives in pieces is coloured
    /// from the piece that holds the match, since the earlier piece was already shown.
    func highlighting(_ tokens: [TerminalToken]) -> [TerminalToken] {
        guard !highlights.isEmpty else { return tokens }
        return tokens.flatMap { token -> [TerminalToken] in
            guard case .text(let run) = token, color(for: run.text) != nil || run.text.contains("\n") else { return [token] }
            let lines = run.text.split(separator: "\n", omittingEmptySubsequences: false)
            var pieces: [TerminalToken] = []
            for (index, line) in lines.enumerated() {
                let text = index < lines.count - 1 ? String(line) + "\n" : String(line)
                guard !text.isEmpty else { continue }
                var style = run.style
                if let match = color(for: String(line)) { style.foreground = match.ansi }
                pieces.append(.text(StyledText(text, style: style)))
            }
            return pieces
        }
    }
}

/// Sends each `@notify` rule's notification once per run, however the output was cut into chunks:
/// the end of the last chunk is kept, so "deploy fini" then "shed" still matches.
public struct OutputNotifier: Sendable {
    private static let windowSize = 1024
    private let patterns: [OutputRules.Pattern]
    private var window = ""
    private var fired: Set<Int> = []

    public init(rules: OutputRules) {
        patterns = rules.notifications
    }

    public var isActive: Bool { !patterns.isEmpty }

    /// The text of each rule that matched for the first time.
    public mutating func feed(_ text: String) -> [String] {
        guard isActive else { return [] }
        window += text
        var matched: [String] = []
        for (index, pattern) in patterns.enumerated() where !fired.contains(index) && pattern.matches(window) {
            fired.insert(index)
            matched.append(pattern.text)
        }
        if window.count > Self.windowSize { window = String(window.suffix(Self.windowSize)) }
        return matched
    }
}
