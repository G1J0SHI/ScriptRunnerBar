import Foundation

/// Scripts run through `zsh -l -c '<path> <arguments>'`, so the kernel honours
/// the script's own shebang. A file without one is handed to `sh` (not zsh) by
/// zsh's exec fallback.
enum ShellCommand {
    static let shellPath = "/bin/zsh"

    /// A login shell reads `~/.zprofile` (where PATH setup belongs). Not `-i`:
    /// `~/.zshrc` prompt themes would print into every run's output.
    static func arguments(for command: String) -> [String] {
        ["-l", "-c", command]
    }

    /// Homebrew on Apple silicon and Intel; a Finder-launched app lacks both.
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
    static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// What runs for `script`: a saved request passes its name and curl
    /// arguments, each quoted so nothing in them is expanded, then whatever
    /// typed in the app didn't fill a placeholder (extra curl options, say).
    static func command(for script: Script, arguments: String) -> String {
        guard let request = script.request else { return command(forScriptAt: script.url.path, arguments: arguments) }
        let invocation = script.requestInvocation(typed: arguments)
        let fixed = ([request.name] + (invocation?.curlArguments ?? [])).map(quote).joined(separator: " ")
        return command(forScriptAt: script.url.path, arguments: "\(fixed) \(invocation?.extraArguments ?? arguments)")
    }

    /// The path is always quoted; the arguments are deliberately left raw, so
    /// `$HOME`, globs and redirects work as the user typed them.
    static func command(forScriptAt path: String, arguments: String) -> String {
        let quotedPath = quote(path)
        let trimmedArguments = arguments.trimmingCharacters(in: .whitespaces)
        return trimmedArguments.isEmpty ? quotedPath : "\(quotedPath) \(trimmedArguments)"
    }
}
