import Foundation
import ScriptRunnerBarCore

enum Logs: Command {
    static let spec = CommandSpec(
        name: "logs",
        abstract: "Read the saved output of a script's earlier runs in the app.",
        discussion: """
          srb logs build              list its saved runs, newest first
          srb logs build --show 1     print the newest run's output
          srb logs build --grep fail  search every saved run
        """,
        options: [
            .scriptsDirectory,
            .option("show", value: "n", help: "Print the output of run N (1 is the newest)."),
            .option("grep", value: "text", help: "List the lines containing this text, in every saved run."),
        ],
        positionals: [PositionalSpec(name: "script", help: "A script's name, file name or path.", completion: .scripts)]
    )

    static func run(_ input: ParsedInput) throws {
        let context = CLIContext(input)
        let target = try context.script(input.required("script"))
        let show: Int? = try input.number("show")
        let grep = input.string("grep")
        let store = context.runLogs
        let logs = store.logs(for: target.id)
        guard !logs.isEmpty else { return print("No saved runs of \(target.displayName) yet. The app saves one each time it runs the script.") }

        if let show {
            guard (1...logs.count).contains(show) else { throw CLIError("There are \(logs.count) saved runs; choose 1 to \(logs.count).") }
            print(store.output(of: logs[show - 1]), terminator: "")
        } else if let grep {
            let hits = store.search(grep, scriptPath: target.id)
            if hits.isEmpty { throw ExitCode(1) }
            for hit in hits {
                let number = (logs.firstIndex { $0.id == hit.log.id } ?? 0) + 1
                print("run \(number):\(hit.line): \(hit.text)")
            }
        } else {
            for (index, log) in logs.enumerated() {
                let when = log.date.formatted(date: .abbreviated, time: .standard)
                print("\(index + 1)  \(when)  \(log.outcome.statusDescription)  \(RunDuration.string(from: log.duration))")
            }
        }
    }
}
