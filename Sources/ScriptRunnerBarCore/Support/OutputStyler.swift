import Foundation

/// Light touches on plain output: JSON lines are pretty-printed and coloured, and lines that start
/// with `error` or `warning` get a tint. Anything the script coloured itself is left alone.
public enum OutputStyler {
    public enum Severity: Equatable, Sendable {
        case error
        case warning
    }

    private static let errorWords: Set<String> = ["error", "fatal", "panic", "fail", "failed", "failure", "exception", "traceback"]
    private static let warningWords: Set<String> = ["warning", "warn", "deprecated"]

    private static let errorStyle: ANSIStyle = {
        var style = ANSIStyle.plain
        style.foreground = .palette(1)
        return style
    }()

    private static let warningStyle: ANSIStyle = {
        var style = ANSIStyle.plain
        style.foreground = .palette(3)
        return style
    }()

    public static func style(_ run: StyledText, prettifyJSON: Bool) -> [StyledText] {
        guard !run.text.isEmpty else { return [] }
        var result: [StyledText] = []
        func add(_ text: String, _ style: ANSIStyle) {
            guard !text.isEmpty else { return }
            if let last = result.last, last.style == style {
                result[result.count - 1].text += text
            } else {
                result.append(StyledText(text, style: style))
            }
        }

        let lines = run.text.split(separator: "\n", omittingEmptySubsequences: false)
        for (index, line) in lines.enumerated() {
            let ending = index < lines.count - 1 ? "\n" : ""
            if prettifyJSON, case let pretty = JSONPrettyPrinter.prettify(line: String(line)), pretty != line {
                if run.style == .plain {
                    JSONHighlighter.runs(for: pretty).forEach { add($0.text, $0.style) }
                } else {
                    add(pretty, run.style)
                }
            } else if run.style == .plain, let severity = severity(of: line) {
                add(String(line), severity == .error ? errorStyle : warningStyle)
            } else {
                add(String(line), run.style)
            }
            add(ending, run.style)
        }
        return result
    }

    /// Only the start of a line counts: `error: x`, `[ERROR] x`, `main.swift:3:1: warning: x`, `--- FAIL: TestX`.
    public static func severity(of line: Substring) -> Severity? {
        var rest = line.drop { !$0.isLetter && !$0.isNumber }
        let first = rest.prefix { !$0.isWhitespace }
        if first.hasSuffix(":") {
            let parts = first.dropLast().split(separator: ":", omittingEmptySubsequences: false)
            if parts.count >= 2, parts.dropFirst().allSatisfy({ Int($0) != nil }) {
                rest = rest.dropFirst(first.count).drop { $0.isWhitespace }
            }
        }
        let word = rest.prefix { $0.isLetter }.lowercased()
        if errorWords.contains(word) { return .error }
        if warningWords.contains(word) { return .warning }
        return nil
    }
}
