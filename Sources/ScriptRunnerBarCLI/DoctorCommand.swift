import Foundation
import ScriptRunnerBarCore

struct DoctorCheck: Equatable {
    enum Level: String {
        case ok, warning, problem
    }

    let level: Level
    let title: String
    let hint: String?

    init(_ level: Level, _ title: String, hint: String? = nil) {
        self.level = level
        self.title = title
        self.hint = hint
    }
}

/// What `srb doctor` looks at, passed in so tests can describe any machine.
struct DoctorEnvironment {
    var scriptsDirectory: URL
    var scriptCount: Int
    var path: [String]
    var home: String
    var appInstalled: Bool
    var toolExists: (String) -> Bool
    var directoryExists: (String) -> Bool

    static func current(context: CLIContext) -> DoctorEnvironment {
        let manager = FileManager.default
        let apps = ["/Applications", NSHomeDirectory() + "/Applications"]
        return DoctorEnvironment(
            scriptsDirectory: context.scriptsDirectory,
            scriptCount: context.scripts.filter(\.isUserFile).count,
            path: (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init),
            home: NSHomeDirectory(),
            appInstalled: apps.contains { manager.fileExists(atPath: "\($0)/ScriptRunnerBar.app") },
            toolExists: { ToolLookup.executable(named: $0) != nil },
            directoryExists: { var isDirectory: ObjCBool = false; return manager.fileExists(atPath: $0, isDirectory: &isDirectory) && isDirectory.boolValue }
        )
    }
}

enum Doctor {
    static let optionalTools = ["git", "gh", "python3", "node", "jq", "shellcheck", "docker"]

    static func checks(_ environment: DoctorEnvironment) -> [DoctorCheck] {
        var checks: [DoctorCheck] = []

        let folder = environment.scriptsDirectory.path
        if environment.directoryExists(folder) {
            checks.append(DoctorCheck(.ok, "Scripts folder: \(folder) (\(environment.scriptCount) scripts)"))
        } else {
            checks.append(DoctorCheck(.problem, "Scripts folder is missing: \(folder)", hint: "Create it, or choose another in ScriptRunnerBar \u{2192} Settings."))
        }

        checks.append(environment.toolExists("zsh")
            ? DoctorCheck(.ok, "zsh is installed")
            : DoctorCheck(.problem, "zsh was not found", hint: "ScriptRunnerBar runs scripts through zsh."))

        checks.append(environment.appInstalled
            ? DoctorCheck(.ok, "ScriptRunnerBar app is installed")
            : DoctorCheck(.warning, "ScriptRunnerBar app wasn\u{2019}t found in Applications", hint: "Run ./Scripts/install.sh from the source folder."))

        let local = environment.home + "/.local/bin"
        checks.append(environment.path.contains(local)
            ? DoctorCheck(.ok, "\(local) is on your PATH")
            : DoctorCheck(.warning, "\(local) isn\u{2019}t on your PATH", hint: "Add to ~/.zshrc:  export PATH=\"$HOME/.local/bin:$PATH\""))

        let missing = optionalTools.filter { !environment.toolExists($0) }
        checks.append(missing.isEmpty
            ? DoctorCheck(.ok, "Common tools found: \(optionalTools.joined(separator: ", "))")
            : DoctorCheck(.warning, "Optional tools missing: \(missing.joined(separator: ", "))", hint: "Only the scripts that use them are affected."))
        return checks
    }

    static func render(_ checks: [DoctorCheck]) -> String {
        checks.map { check in
            let mark = switch check.level {
            case .ok: "\u{2713}"
            case .warning: "!"
            case .problem: "\u{2717}"
            }
            return "\(mark) \(check.title)" + (check.hint.map { "\n    \($0)" } ?? "")
        }.joined(separator: "\n")
    }
}

enum DoctorCommand: Command {
    static let spec = CommandSpec(
        name: "doctor", abstract: "Check that everything is set up, and say how to fix what isn\u{2019}t.", options: [.scriptsDirectory]
    )

    static func run(_ input: ParsedInput) throws {
        let checks = Doctor.checks(.current(context: CLIContext(input)))
        print(Doctor.render(checks))
        if checks.contains(where: { $0.level == .problem }) { throw ExitCode.failure }
    }
}

enum Completions: Command {
    static let spec = CommandSpec(
        name: "completions",
        abstract: "Print the Tab-completion script for your shell.",
        discussion: "zsh:  srb completions zsh > ~/.zfunc/_srb   (with ~/.zfunc on fpath before compinit)",
        positionals: [
            PositionalSpec(name: "shell", help: "zsh, bash or fish.", isRequired: false, completion: .choices(["zsh", "bash", "fish"])),
        ]
    )

    static func run(_ input: ParsedInput) throws {
        let shell = input.argument("shell") ?? "zsh"
        guard let kind = CommandCompletion.Shell(rawValue: shell) else {
            throw CLIError("Unknown shell \u{201C}\(shell)\u{201D}. Use zsh, bash or fish.")
        }
        print(CommandCompletion.script(for: kind))
    }
}

enum CompleteWords: Command {
    static let spec = CommandSpec(
        name: "__complete",
        abstract: "What Tab offers: the word being completed, then the words before it.",
        positionals: [PositionalSpec(name: "words", help: "The word being completed, then those before it.", isRequired: false, isVariadic: true)],
        isHidden: true
    )

    static func run(_ input: ParsedInput) throws {
        let words = input.list("words")
        let candidates = CommandCompletion.candidates(
            current: words.first ?? "", finished: Array(words.dropFirst()), root: SRB.self, scripts: { CLIContext().scripts }
        )
        for candidate in candidates { print(candidate) }
    }
}
