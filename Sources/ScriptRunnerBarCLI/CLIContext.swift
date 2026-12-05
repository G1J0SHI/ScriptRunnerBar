import Foundation
import ScriptRunnerBarCore

struct CLIError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

extension OptionSpec {
    static let scriptsDirectory = OptionSpec.option(
        "scripts-dir", value: "folder", help: "Use this folder of scripts instead of the one chosen in the app."
    )
}

/// What every command needs: the app's settings (shared through its preferences domain) and the scripts it lists.
struct CLIContext {
    static let appDomain = "com.ScriptRunnerBar.app"

    let preferences: PreferenceStore
    let scriptsDirectory: URL
    let scripts: [Script]
    let dataDirectory: URL?

    /// `SRB_DEFAULTS_SUITE` and `SRB_SCRIPTS_DIR` exist for tests and CI, so they never touch your real settings.
    init(_ input: ParsedInput) {
        self.init(scriptsDirectory: input.string("scripts-dir"))
    }

    init(scriptsDirectory override: String? = nil, environment: [String: String] = ProcessInfo.processInfo.environment) {
        preferences = PreferenceStore(defaults: Self.defaults(suite: environment["SRB_DEFAULTS_SUITE"] ?? Self.appDomain))
        dataDirectory = environment["SRB_DATA_DIR"].map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true) }
        let chosen = override ?? environment["SRB_SCRIPTS_DIR"]
        scriptsDirectory = chosen.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true) }
            ?? preferences.scriptsDirectory
        scripts = ScriptCatalog.load(preferences: preferences, scriptsDirectory: scriptsDirectory)
    }

    /// The settings in `suite`. Run from inside the app bundle, `srb` *is* that domain, and asking for it by name makes
    /// Foundation log a warning on every call, so it reads its own (`.standard`), which is the same data.
    static func defaults(suite: String, bundleIdentifier: String? = Bundle.main.bundleIdentifier) -> UserDefaults {
        suite == bundleIdentifier ? .standard : UserDefaults(suiteName: suite) ?? .standard
    }

    var chains: ChainLibrary {
        dataDirectory.map { ChainLibrary(url: $0.appendingPathComponent("chains.json")) } ?? ChainLibrary()
    }

    var runLogs: RunLogStore {
        dataDirectory.map { RunLogStore(root: $0.appendingPathComponent("Logs", isDirectory: true)) } ?? .standard
    }

    func preflight(_ script: Script) throws {
        if let problem = Preflight.problem(for: script) { throw CLIError(problem) }
    }

    var environmentVariables: [String: String] {
        preferences.userEnvironment.applying(to: ProcessInfo.processInfo.environment)
    }

    /// The one script a name, file name or path means, or an error that says what to do instead.
    func script(_ query: String) throws -> Script {
        do {
            return try ScriptResolver.resolve(query: query, in: scripts)
        } catch LinkError.ambiguous(let ids) {
            let list = ids.map { "  \($0)" }.joined(separator: "\n")
            throw CLIError("\u{201C}\(query)\u{201D} fits more than one script. Use the full path:\n\(list)")
        } catch {
            let near = ScriptSuggestions.nearest(to: query, in: scripts, history: preferences.runHistory).map(\.filename)
            let hint = near.isEmpty ? "" : " Did you mean: \(near.joined(separator: ", "))?"
            throw CLIError("No script matches \u{201C}\(query)\u{201D}.\(hint)")
        }
    }

    func record(_ outcome: RunOutcome, duration: TimeInterval, for script: Script) {
        var history = preferences.runHistory
        history.record(RunRecord(scriptID: script.id, outcome: outcome, duration: duration))
        preferences.runHistory = history
    }
}

enum Terminal {
    static func printError(_ message: String) {
        FileHandle.standardError.write(Data("srb: \(message)\n".utf8))
    }

    static var standardInputIsTerminal: Bool { isatty(STDIN_FILENO) != 0 }

    static var standardInputIsPiped: Bool {
        var info = stat()
        guard fstat(STDIN_FILENO, &info) == 0 else { return false }
        return (info.st_mode & S_IFMT) == S_IFIFO || (info.st_mode & S_IFMT) == S_IFREG
    }

    /// Runs `/usr/bin/open` with these arguments; the way a command line asks the app to do something.
    static func open(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CLIError("Couldn\u{2019}t open it. Is ScriptRunnerBar installed?") }
    }
}
