import Foundation

/// Scripts run through `zsh -l -c '<path> <arguments>'`, so the kernel honours their shebang.
/// A file without one goes to `sh` (not zsh) through zsh's exec fallback.
enum ShellCommand {
    static let shellPath = "/bin/zsh"

    /// A login shell reads `~/.zprofile` but not `~/.zshrc` (no prompt themes in the output).
    /// `path_helper` reorders PATH, so the folders added in Settings are put back in front afterwards.
    static func arguments(for command: String) -> [String] {
        ["-l", "-c", "PATH=\"${\(preferredPathVariable):+$\(preferredPathVariable):}$PATH\"; \(command)"]
    }

    static let preferredPathVariable = "SCRIPTRUNNERBAR_PATH"

    private static let extraPathFolders = ["/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin"]

    /// A Finder-launched app lacks these: adds Homebrew to PATH, a TERM (`tput`
    /// fails without one) and a UTF-8 LANG (`pbcopy` mangles non-ASCII without it).
    static func environment(from base: [String: String]) -> [String: String] {
        var environment = base
        let existing = (base["PATH"] ?? "").split(separator: ":").map(String.init)
        let additions = extraPathFolders.filter { !existing.contains($0) }
        environment["PATH"] = (additions + existing).joined(separator: ":")
        let term = base["TERM"] ?? ""
        environment["TERM"] = (term.isEmpty || term == "dumb") ? "xterm-256color" : term
        environment["LANG"] = base["LANG"] ?? "en_US.UTF-8"
        return environment
    }

    /// Single quotes expand nothing, so a path like `$(rm -rf ~)` stays inert.
    /// An embedded `'` has to close, escape and reopen the quote: `'\''`.
    static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// A saved request passes its name and curl arguments (quoted), then any typed text no placeholder used.
    static func command(for script: Script, arguments: String) -> String {
        guard let request = script.request else { return command(forScriptAt: script.url.path, arguments: arguments) }
        let invocation = script.requestInvocation(typed: arguments)
        let fixed = ([request.name] + (invocation?.curlArguments ?? [])).map(quote).joined(separator: " ")
        return command(forScriptAt: script.url.path, arguments: "\(fixed) \(invocation?.extraArguments ?? arguments)")
    }

    /// The same command, run under the shell's own tracing (`zsh -x`), which prints each command before it runs.
    /// Only shell scripts can be traced; nil for anything else.
    static func traceCommand(for script: Script, arguments: String) -> String? {
        guard script.request == nil, script.isUserFile || script.isBuiltIn,
              let language = SyntaxChecker.language(shebang: script.shebang, filename: script.filename)
        else { return nil }
        let interpreter: String
        switch language {
        case .zsh: interpreter = "/bin/zsh -x"
        case .bash: interpreter = "/usr/bin/env bash -x"
        case .sh: interpreter = "/bin/sh -x"
        default: return nil
        }
        let plain = command(forScriptAt: script.url.path, arguments: arguments)
        return "\(interpreter) \(plain)"
    }

    /// The path is always quoted; the arguments are deliberately left raw, so
    /// `$HOME`, globs and redirects work as the user typed them.
    static func command(forScriptAt path: String, arguments: String) -> String {
        let quotedPath = quote(path)
        let trimmedArguments = arguments.trimmingCharacters(in: .whitespaces)
        return trimmedArguments.isEmpty ? quotedPath : "\(quotedPath) \(trimmedArguments)"
    }
}
