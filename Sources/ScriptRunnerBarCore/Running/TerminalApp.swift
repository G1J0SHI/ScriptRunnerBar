import Foundation

/// The terminal "Run in Terminal" opens. Each needs a different way in, so this says how, and tests check it
/// without launching anything.
public enum TerminalApp: String, CaseIterable, Identifiable, Sendable {
    case terminal
    case iTerm
    case ghostty

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .terminal: "Terminal"
        case .iTerm: "iTerm"
        case .ghostty: "Ghostty"
        }
    }

    public var bundleIdentifier: String {
        switch self {
        case .terminal: "com.apple.Terminal"
        case .iTerm: "com.googlecode.iterm2"
        case .ghostty: "com.mitchellh.ghostty"
        }
    }

    public enum Invocation: Equatable, Sendable {
        case appleScript(String)
        case open(app: String, arguments: [String])
    }

    /// How to run `command` (a full shell command line, already quoted) in a new window of this terminal.
    public func invocation(running command: String) -> Invocation {
        switch self {
        case .terminal:
            .appleScript("""
            tell application "Terminal"
                activate
                do script \(TerminalCommand.literal(command))
            end tell
            """)
        case .iTerm:
            .appleScript("""
            tell application "iTerm"
                activate
                set newWindow to (create window with default profile)
                tell current session of newWindow to write text \(TerminalCommand.literal(command))
            end tell
            """)
        case .ghostty:
            .open(app: "Ghostty", arguments: ["--args", "-e", ShellCommand.shellPath, "-lc", command])
        }
    }
}
