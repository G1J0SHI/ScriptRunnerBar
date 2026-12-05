import Foundation

public enum PromptDetector {
    /// True when the last line of output asks for something that should be typed hidden,
    /// like `Password:` or `[sudo] password for me:` or `Enter passphrase for key:`.
    public static func asksForSecret(_ output: String) -> Bool {
        let lastLine = output.split(separator: "\n", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        // Built per call, not shared as a static, because `Regex` isn't Sendable.
        return lastLine.contains(/(?i)\b(pass(word|phrase|code)|pin|secret|token)\b[^:\n]{0,40}:\s*$/)
    }
}
