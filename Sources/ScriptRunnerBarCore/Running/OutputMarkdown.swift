import Foundation

/// A run formatted for pasting into Slack, a pull request or an issue.
public enum OutputMarkdown {
    public static func format(command: String, output: String, outcome: RunOutcome?, duration: TimeInterval?) -> String {
        let body = output.trimmingCharacters(in: .newlines)
        let fence = String(repeating: "`", count: max(3, longestBacktickRun(in: body) + 1))

        var result = "\(fence)sh\n$ \(command)\n"
        if !body.isEmpty { result += body + "\n" }
        result += fence + "\n"
        if let outcome, let duration {
            result += "\n\(outcome.statusDescription) in \(RunDuration.string(from: duration))\n"
        }
        return result
    }

    private static func longestBacktickRun(in text: String) -> Int {
        var longest = 0
        var current = 0
        for character in text {
            current = character == "`" ? current + 1 : 0
            longest = max(longest, current)
        }
        return longest
    }
}
