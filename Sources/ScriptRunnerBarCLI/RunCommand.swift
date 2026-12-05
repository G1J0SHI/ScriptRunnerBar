import Foundation
import ScriptRunnerBarCore

enum Run: Command {
    static let spec = CommandSpec(
        name: "run",
        abstract: "Run a script here, in your terminal.",
        discussion: """
        Put options before the script name; everything after it goes to the script.
        The exit code is the script's. Scripts with typed arguments check them first:

          srb run standup week
          srb run --json build -- --release

        Text piped in goes to the script, and the built-in text tools read it instead of the clipboard:

          git log --oneline | srb run sort-lines reverse
          srb run format-json < response.json

        A script with a "# @confirm" line asks first, in a terminal. With no terminal it is refused, unless you pass --yes.
        """,
        options: [
            .scriptsDirectory,
            .flag("json", help: "Collect the output and print {exitCode, durationSeconds, stdout, stderr} as JSON."),
            .flag("in-app", help: "Run it in the ScriptRunnerBar window instead."),
            .flag("yes", help: "Skip the question a script marked \"# @confirm\" asks."),
        ],
        positionals: [
            PositionalSpec(name: "script", help: "A script's name, file name or path.", completion: .scriptAndItsArguments),
            PositionalSpec(name: "arguments", help: "Arguments for the script.", isRequired: false, isVariadic: true, completion: .scriptAndItsArguments),
        ],
        passesEverythingAfterTheFirstArgument: true
    )

    /// A leading `--` only separates `srb`'s options from the script's; it isn't one of the script's arguments.
    static func scriptArguments(_ words: [String]) -> [String] {
        words.first == "--" ? Array(words.dropFirst()) : words
    }

    static func run(_ input: ParsedInput) throws {
        let context = CLIContext(input)
        let target = try context.script(input.required("script"))
        let commandLine = try LinkArguments.commandLine(forWords: scriptArguments(input.list("arguments")), script: target)
        let json = input.flag("json")

        if input.flag("in-app") {
            var link = ScriptResolver.link(for: target, among: context.scripts)
            link.arguments = commandLine.isEmpty ? nil : commandLine
            try Terminal.open([link.url.absoluteString])
            return
        }
        guard target.isExecutable || target.isBuiltIn else {
            throw CLIError("\(target.filename) isn\u{2019}t executable. Run: chmod +x \(ShellQuote.quote(target.id))")
        }

        try context.preflight(target)
        try Confirmation.require(for: target, assumeYes: input.flag("yes"))
        let isPiped = Terminal.standardInputIsPiped
        var variables = context.environmentVariables
        if isPiped { variables[PipedInput.variable] = PipedInput.value }
        let process = try ScriptLauncher.process(for: target, arguments: commandLine, environment: variables)
        let result = try Execution.run(process, capture: json, inheritInput: isPiped)
        context.record(result.outcome, duration: result.duration, for: target)
        if json {
            print(Render.runJSON(result, script: target))
        }
        if result.exitCode != 0 { throw ExitCode(result.exitCode) }
    }
}

extension Render {
    private struct RunSummary: Encodable {
        let script: String
        let exitCode: Int32
        let durationSeconds: Double
        let stdout: String
        let stderr: String
    }

    static func runJSON(_ result: Execution.Result, script: Script) -> String {
        json(RunSummary(
            script: script.displayName, exitCode: result.exitCode, durationSeconds: (result.duration * 1000).rounded() / 1000,
            stdout: result.standardOutput, stderr: result.standardError
        ))
    }
}

/// Quoting for text shown in a message the user may paste back into a shell.
enum ShellQuote {
    static func quote(_ text: String) -> String {
        text.allSatisfy { $0.isLetter || $0.isNumber || "/._-~".contains($0) } ? text : "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
