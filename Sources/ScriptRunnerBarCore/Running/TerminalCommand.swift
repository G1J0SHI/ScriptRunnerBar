import Foundation

/// Builds the AppleScript that runs a script in a new Terminal window, for
/// scripts that read input or prompt for sudo, which the app can't give them.
public enum TerminalCommand {
    /// `cd` first, so the script starts where it would in the app.
    public static func shellCommand(for script: Script, arguments: String) -> String {
        let folder = ShellCommand.quote(script.workingDirectory.path)
        return "cd \(folder) && \(ShellCommand.command(forScriptAt: script.url.path, arguments: arguments))"
    }

    /// Call `script.prepareToRun()` first, so a built-in's file exists.
    public static func appleScript(for script: Script, arguments: String) -> String {
        """
        tell application "Terminal"
            activate
            do script \(literal(shellCommand(for: script, arguments: arguments)))
        end tell
        """
    }

    /// An AppleScript string literal: only backslash and double quote need escaping.
    static func literal(_ text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
