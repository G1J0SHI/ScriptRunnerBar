import Foundation
import ScriptRunnerBarCore

/// `# @confirm` on the command line, the way the app treats it: ask a person, never assume.
/// Piped input belongs to the script, so only a real terminal can answer; anything else is refused.
enum Confirmation {
    /// Returns when the script may start; throws when it may not.
    static func require(
        for script: Script,
        assumeYes: Bool,
        canAsk: Bool = Terminal.standardInputIsTerminal && isatty(STDERR_FILENO) != 0,
        answer: () -> String? = { readLine() }
    ) throws {
        guard let prompt = script.confirmationPrompt, !assumeYes else { return }
        guard canAsk else {
            throw CLIError("\(script.displayName) asks for confirmation, and there is no terminal to ask on. Run it with --yes to skip the question.")
        }
        let question = prompt.isEmpty ? "Run \(script.displayName)?" : prompt
        FileHandle.standardError.write(Data("\(question) [y/N] ".utf8))
        guard let reply = answer()?.trimmingCharacters(in: .whitespaces).lowercased(), reply == "y" || reply == "yes" else {
            throw CLIError("Cancelled. \(script.displayName) did not run.")
        }
    }

    /// A chain runs unattended, so a step that wants confirmation stops it, as in the app.
    static func refuseInChain(_ script: Script) throws {
        guard script.confirmationPrompt != nil else { return }
        throw CLIError("\(script.displayName) asks for confirmation, so a chain can\u{2019}t run it. Run it on its own: srb run \(ShellQuote.quote(script.filename))")
    }
}
