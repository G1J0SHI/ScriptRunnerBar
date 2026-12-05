import Foundation

/// Finds a command the way a script would: on the same search path scripts get, which includes Homebrew.
public enum ToolLookup {
    public static func executable(
        named name: String, environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> String? {
        let path = ShellCommand.environment(from: environment)["PATH"] ?? ""
        return path.split(separator: ":").map { "\($0)/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}
