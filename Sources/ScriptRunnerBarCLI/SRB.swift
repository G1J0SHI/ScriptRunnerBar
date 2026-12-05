import Foundation
import ScriptRunnerBarCore

@main
enum SRB: Command {
    static let spec = CommandSpec(
        name: "srb",
        abstract: "Run and manage your ScriptRunnerBar scripts from the terminal.",
        subcommands: [Run.self, List.self, Search.self, Show.self, Link.self, New.self, Save.self, Edit.self, Check.self, History.self,
                      DoctorCommand.self, ChainCommand.self, Logs.self, MCP.self, ExportBundle.self, ImportBundle.self, Open.self,
                      Completions.self, CompleteWords.self],
        version: AppVersion.current
    )

    static func main() {
        do {
            try CommandRouter.execute(Array(CommandLine.arguments.dropFirst()), root: SRB.self)
        } catch {
            exit(CommandRouter.report(error))
        }
    }
}
