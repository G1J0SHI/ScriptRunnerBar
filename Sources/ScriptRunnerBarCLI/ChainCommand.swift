import Foundation
import ScriptRunnerBarCore

enum ChainCommand: Command {
    static let spec = CommandSpec(
        name: "chain",
        abstract: "Run scripts one after another, stopping at the first failure.",
        discussion: """
          srb chain add ship build test lint
          srb chain run ship
        """,
        subcommands: [Overview.self, Execute.self, Create.self, Delete.self],
        defaultSubcommand: Overview.self
    )

    private static let nameArgument = PositionalSpec(name: "name", help: "The chain's name.")

    enum Overview: Command {
        static let spec = CommandSpec(name: "list", abstract: "Show the chains you have.", options: [.scriptsDirectory])

        static func run(_ input: ParsedInput) throws {
            let chains = try CLIContext(input).chains.load()
            if chains.isEmpty { return print("No chains yet. Make one with: srb chain add ship build test lint") }
            for chain in chains {
                let steps = chain.steps.map(\.script).joined(separator: " \u{2192} ")
                print("\(chain.name): \(steps)\(chain.continueOnFailure ? "  (keeps going after a failure)" : "")")
            }
        }
    }

    enum Execute: Command {
        static let spec = CommandSpec(
            name: "run", abstract: "Run a chain. Its exit code is the failing step's.", options: [.scriptsDirectory], positionals: [nameArgument]
        )

        static func run(_ input: ParsedInput) throws {
            let context = CLIContext(input)
            let chain = try context.chains.chain(named: input.required("name"))
            let code = ChainCommand.run(chain, context: context)
            if code != 0 { throw ExitCode(code) }
        }
    }

    enum Create: Command {
        static let spec = CommandSpec(
            name: "add",
            abstract: "Make a chain (or replace one with the same name).",
            options: [.scriptsDirectory, .flag("continue", help: "Carry on with the next script even when one fails.")],
            positionals: [nameArgument, PositionalSpec(name: "scripts", help: "The scripts to run, in order.", isVariadic: true, completion: .scripts)]
        )

        static func run(_ input: ParsedInput) throws {
            let context = CLIContext(input)
            let (name, scripts, keepGoing) = (input.required("name"), input.list("scripts"), input.flag("continue"))
            // Each must be exactly one script now, so a chain never fails later because a name was ambiguous.
            for query in scripts { _ = try context.script(query) }
            var chains = try context.chains.load()
            chains.removeAll { $0.name.lowercased() == name.lowercased() }
            chains.append(Chain(name: name, steps: scripts.map { Chain.Step(script: $0) }, continueOnFailure: keepGoing))
            try context.chains.save(chains)
            print("Saved \u{201C}\(name)\u{201D}: \(scripts.joined(separator: " \u{2192} ")). Run it with: srb chain run \(ShellQuote.quote(name))")
        }
    }

    enum Delete: Command {
        static let spec = CommandSpec(name: "remove", abstract: "Delete a chain.", options: [.scriptsDirectory], positionals: [nameArgument])

        static func run(_ input: ParsedInput) throws {
            let context = CLIContext(input)
            let name = input.required("name")
            let chain = try context.chains.chain(named: name)
            try context.chains.save(context.chains.load().filter { $0.name != chain.name })
            print("Removed \u{201C}\(chain.name)\u{201D}.")
        }
    }

    /// Runs each step here, in the terminal. `srb`'s own lines go to stderr so the scripts' output stays clean in a pipe.
    static func run(_ chain: Chain, context: CLIContext) -> Int32 {
        note("\u{25B6} \(chain.name): \(chain.steps.count) step\(chain.steps.count == 1 ? "" : "s")")
        var codes: [Int32] = []
        let result = ChainRunner.run(chain) { index, step in
            note("[\(index + 1)/\(chain.steps.count)] \(step.script)")
            do {
                let script = try context.script(step.script)
                try context.preflight(script)
                try Confirmation.refuseInChain(script)
                let commandLine = try LinkArguments.commandLine(forWords: step.arguments.split(separator: " ").map(String.init), script: script)
                let process = try ScriptLauncher.process(for: script, arguments: commandLine, environment: context.environmentVariables)
                let run = try Execution.run(process, capture: false)
                context.record(run.outcome, duration: run.duration, for: script)
                codes.append(run.exitCode)
                return run.outcome
            } catch {
                note("  \(error.localizedDescription)")
                codes.append(127)
                return .failure(exitCode: 127)
            }
        }
        if result.succeeded {
            note("\u{2714} \(chain.name) finished")
            return 0
        }
        let failed = result.outcomes.indices.filter { result.outcomes[$0] != .success }
        if let stopped = result.stoppedAt {
            note("\u{2716} Stopped at step \(stopped + 1) (\(chain.steps[stopped].script)); \(result.skipped) not run.")
        } else {
            note("\u{2716} \(failed.count) step\(failed.count == 1 ? "" : "s") failed.")
        }
        return codes[failed.last ?? 0] == 0 ? 1 : codes[failed.last ?? 0]
    }

    private static func note(_ text: String) {
        FileHandle.standardError.write(Data((text + "\n").utf8))
    }
}
