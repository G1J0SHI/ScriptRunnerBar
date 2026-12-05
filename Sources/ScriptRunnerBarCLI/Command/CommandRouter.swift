import Foundation

/// `--help` text and usage lines, drawn from a command's spec.
enum CommandHelp {
    static let helpOption = OptionSpec.flag("help", help: "Show help information.")

    static func failureHint(_ spec: CommandSpec, path: [String]) -> String {
        usageLine(spec, path: path) + "\nSee \u{2018}\(path.joined(separator: " ")) --help\u{2019} for details."
    }

    static func usageLine(_ spec: CommandSpec, path: [String]) -> String {
        let name = path.joined(separator: " ")
        if spec.isGroup { return "USAGE: \(name) <subcommand>" }
        let options = spec.options.map { "[\($0.usage)]" }
        let positionals = spec.positionals.map(\.usage)
        return (["USAGE: \(name)"] + options + positionals).joined(separator: " ")
    }

    private struct Row {
        let term: String
        let help: String
    }

    static func text(_ spec: CommandSpec, path: [String]) -> String {
        var sections = ["OVERVIEW: \(spec.abstract)", usageLine(spec, path: path)]
        if spec.isGroup {
            let visible = spec.subcommands.map { $0.spec }.filter { !$0.isHidden }
            sections.append(block("SUBCOMMANDS:", visible.map { Row(term: $0.name, help: $0.abstract) }))
        } else if !spec.positionals.isEmpty {
            sections.append(block("ARGUMENTS:", spec.positionals.map { Row(term: $0.usage, help: $0.help) }))
        }
        var options = spec.options.map { Row(term: $0.listing, help: $0.help) }
        if let version = spec.version { options.append(Row(term: "--version", help: "Show the version (\(version)).")) }
        options.append(Row(term: "-h, --help", help: helpOption.help))
        sections.append(block("OPTIONS:", options))
        if !spec.discussion.isEmpty { sections.append(spec.discussion) }
        return sections.joined(separator: "\n\n")
    }

    private static func block(_ title: String, _ rows: [Row]) -> String {
        let width = rows.map(\.term.count).max() ?? 0
        let lines = rows.map { "  " + $0.term.padding(toLength: width, withPad: " ", startingAt: 0) + "  " + $0.help }
        return ([title] + lines).joined(separator: "\n")
    }
}

/// Finds the command words name, reads its options and runs it.
enum CommandRouter {
    static func execute(_ words: [String], root: any Command.Type) throws {
        var command = root
        var path = [root.spec.name]
        var rest = words[...]
        while command.spec.isGroup {
            let spec = command.spec
            if let first = rest.first, first == "-h" || first == "--help" { throw HelpRequested(text: CommandHelp.text(spec, path: path)) }
            if let first = rest.first, first == "--version", let version = spec.version { throw HelpRequested(text: version) }
            if let word = rest.first, let next = spec.subcommands.first(where: { $0.spec.answers(to: word) }) {
                command = next
                path.append(next.spec.name)
                rest = rest.dropFirst()
            } else if let fallback = spec.defaultSubcommand {
                command = fallback
                path.append(fallback.spec.name)
            } else if rest.isEmpty {
                throw HelpRequested(text: CommandHelp.text(spec, path: path))
            } else {
                var failure = UsageError("Unknown command \u{2018}\(rest[rest.startIndex])\u{2019}.")
                failure.usage = CommandHelp.failureHint(spec, path: path)
                throw failure
            }
        }
        let spec = command.spec
        do {
            try command.run(ParsedInput.parse(Array(rest), for: spec))
        } catch var failure as UsageError {
            failure.usage = CommandHelp.failureHint(spec, path: path)
            throw failure
        } catch is HelpRequested {
            throw HelpRequested(text: CommandHelp.text(spec, path: path))
        }
    }

    /// Prints what the failure deserves and returns the exit code.
    static func report(_ error: Error) -> Int32 {
        switch error {
        case let exit as ExitCode:
            return exit.code
        case let help as HelpRequested:
            print(help.text)
            return 0
        case let usage as UsageError:
            let hint = usage.usage.map { "\n\n\($0)" } ?? ""
            Terminal.printError(usage.message + hint)
            return 64
        default:
            Terminal.printError(error.localizedDescription)
            return 1
        }
    }
}
