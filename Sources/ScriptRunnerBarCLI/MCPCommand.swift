import Foundation
import ScriptRunnerBarCore

enum MCP: Command {
    static let spec = CommandSpec(
        name: "mcp",
        abstract: "Offer your scripts to AI assistants (Model Context Protocol), over stdin and stdout.",
        discussion: """
        Only scripts with a "# @mcp" line in their header are offered, so an assistant never gets everything by default.
        Typed "# @arg" lines become typed inputs. Scripts that ask for confirmation can't be run from here, and secret
        arguments are never accepted as inputs.

        Add it to an assistant's MCP settings as the command  srb mcp  (or  srb mcp --only build,test).
        srb mcp --config  prints those settings with the full path to srb, ready to paste.
        """,
        options: [
            .scriptsDirectory,
            .flag("all", help: "Offer every script, not just the ones marked @mcp."),
            .option("only", value: "names", help: "Offer just these scripts (comma separated names), marked or not."),
            .option("timeout", value: "seconds", help: "Stop a script that runs longer than this many seconds."),
            .flag("config", help: "Print the settings to paste into an assistant's MCP configuration, then exit."),
        ]
    )

    static func run(_ input: ParsedInput) throws {
        if input.flag("config") {
            print(MCPSetup.configJSON(command: MCPSetup.commandPath(bundled: Bundle.main.executablePath ?? "srb")))
            return
        }
        let context = CLIContext(input)
        let timeout: Double = try input.number("timeout") ?? 120
        let server = Self.server(context: context, all: input.flag("all"), only: input.string("only"), timeout: timeout)
        while let line = readLine(strippingNewline: true) {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if let reply = server.handle(line: line) {
                print(reply)
                fflush(stdout)
            }
        }
    }

    static func server(context: CLIContext, all: Bool, only: String?, timeout: TimeInterval) -> MCPServer {
        let wanted = Set((only ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty })
        return MCPServer(
            version: AppVersion.current,
            scripts: {
                context.scripts.filter { script in
                    all || script.exposesToAssistants || [script.filename, script.displayName, (script.filename as NSString).deletingPathExtension]
                        .contains { wanted.contains($0.lowercased()) }
                }
            },
            run: { script, commandLine in execute(script, commandLine: commandLine, context: context, timeout: timeout) }
        )
    }

    private static func execute(_ script: Script, commandLine: String, context: CLIContext, timeout: TimeInterval) -> MCPRunResult {
        if let problem = Preflight.problem(for: script) {
            return MCPRunResult(exitCode: 127, output: "", errors: problem, duration: 0)
        }
        guard script.isExecutable || script.isBuiltIn else {
            return MCPRunResult(exitCode: 126, output: "", errors: "\(script.filename) isn\u{2019}t executable.", duration: 0)
        }
        do {
            let process = try ScriptLauncher.process(for: script, arguments: commandLine, environment: context.environmentVariables)
            let result = try Execution.run(process, capture: true, forwardSignals: false, timeout: timeout)
            context.record(result.outcome, duration: result.duration, for: script)
            var errors = result.standardError
            if result.timedOut { errors += (errors.isEmpty ? "" : "\n") + "Stopped after \(Int(timeout)) seconds." }
            return MCPRunResult(
                exitCode: result.exitCode, output: result.standardOutput, errors: errors, duration: result.duration
            )
        } catch {
            return MCPRunResult(exitCode: 126, output: "", errors: error.localizedDescription, duration: 0)
        }
    }
}
