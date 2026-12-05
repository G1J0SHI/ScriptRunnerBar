import Foundation

/// One `--long` option, optionally with a short `-x` form. Without `value` it is a flag.
struct OptionSpec: Sendable {
    let long: String
    let short: Character?
    let value: String?
    let help: String

    static func flag(_ long: String, help: String) -> OptionSpec {
        OptionSpec(long: long, short: nil, value: nil, help: help)
    }

    static func option(_ long: String, short: Character? = nil, value: String, help: String) -> OptionSpec {
        OptionSpec(long: long, short: short, value: value, help: help)
    }

    var takesValue: Bool { value != nil }

    var usage: String {
        let name = "--\(long)"
        return value.map { "\(name) <\($0)>" } ?? name
    }

    var listing: String {
        let names = short.map { "-\($0), " } ?? ""
        return names + usage
    }
}

/// A word that is not an option: `<script>`, or `<scripts> ...` when it takes the rest.
struct PositionalSpec: Sendable {
    enum Completion: Sendable {
        case none
        case files
        case scripts
        case scriptAndItsArguments
        case choices([String])
    }

    let name: String
    let help: String
    var isRequired = true
    var isVariadic = false
    var completion = Completion.none

    var usage: String {
        let word = "<\(name)>" + (isVariadic ? " ..." : "")
        return isRequired ? word : "[\(word)]"
    }
}

struct CommandSpec: Sendable {
    var name: String
    var abstract: String
    var discussion = ""
    var aliases: [String] = []
    var options: [OptionSpec] = []
    var positionals: [PositionalSpec] = []
    var passesEverythingAfterTheFirstArgument = false
    var subcommands: [any Command.Type] = []
    var defaultSubcommand: (any Command.Type)?
    var isHidden = false
    var version: String?

    var isGroup: Bool { !subcommands.isEmpty }

    func answers(to word: String) -> Bool { name == word || aliases.contains(word) }
}

/// A command is its spec and what it does with what was typed.
protocol Command: Sendable {
    static var spec: CommandSpec { get }
    static func run(_ input: ParsedInput) throws
}

extension Command {
    static func run(_ input: ParsedInput) throws {}
}

/// Ends the program with this code and nothing more said, like a script's own failing exit status.
struct ExitCode: Error {
    let code: Int32

    static let failure = ExitCode(1)

    init(_ code: Int32) { self.code = code }
}

/// What was typed doesn't fit the command. Carries the command's usage line once the router knows which it was.
struct UsageError: Error {
    let message: String
    var usage: String?

    init(_ message: String) { self.message = message }
}

struct HelpRequested: Error {
    let text: String
}
