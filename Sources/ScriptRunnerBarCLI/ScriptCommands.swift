import Foundation
import ScriptRunnerBarCore

private let scriptArgument = PositionalSpec(name: "script", help: "A script's name, file name or path.", completion: .scripts)
private let nameArgument = PositionalSpec(name: "name", help: "The script's name.")

extension OptionSpec {
    fileprivate static let scriptLanguage = OptionSpec.option("language", short: "l", value: "language", help: "zsh, bash, python, ruby, perl, node, swift or applescript.")
    fileprivate static let summary = OptionSpec.option("description", short: "d", value: "text", help: "One line about what it does.")
}

enum Show: Command {
    static let spec = CommandSpec(
        name: "show", abstract: "Print a script's source.", aliases: ["cat"], options: [.scriptsDirectory], positionals: [scriptArgument]
    )

    static func run(_ input: ParsedInput) throws {
        let target = try CLIContext(input).script(input.required("script"))
        try target.prepareToRun()
        try print(String(contentsOf: target.url, encoding: .utf8), terminator: "")
    }
}

enum Link: Command {
    static let spec = CommandSpec(
        name: "link",
        abstract: "Print a scriptrunnerbar:// link to a script, for Raycast, Shortcuts or a browser.",
        options: [.scriptsDirectory, .flag("background", help: "Run without bringing the app forward.")],
        positionals: [
            scriptArgument,
            PositionalSpec(name: "arguments", help: "Arguments to include in the link.", isRequired: false, isVariadic: true),
        ],
        passesEverythingAfterTheFirstArgument: true
    )

    static func run(_ input: ParsedInput) throws {
        let context = CLIContext(input)
        let target = try context.script(input.required("script"))
        let commandLine = try LinkArguments.commandLine(forWords: Run.scriptArguments(input.list("arguments")), script: target)
        var link = ScriptResolver.link(for: target, among: context.scripts, arguments: commandLine)
        link.background = input.flag("background")
        print(link.url.absoluteString)
    }
}

enum New: Command {
    static let spec = CommandSpec(
        name: "new",
        abstract: "Create a script from a template and print its path.",
        options: [.scriptsDirectory, .scriptLanguage, .summary, .flag("edit", help: "Open it in your editor afterwards.")],
        positionals: [nameArgument]
    )

    static func run(_ input: ParsedInput) throws {
        let context = CLIContext(input)
        let url = try Creation.create(
            name: input.required("name"), description: input.string("description") ?? "", language: input.string("language") ?? "zsh",
            body: nil, in: context.scriptsDirectory
        )
        print(url.path)
        if input.flag("edit") { try Editing.open(url) }
    }
}

enum Save: Command {
    static let spec = CommandSpec(
        name: "save",
        abstract: "Turn what you pipe in into a script.",
        discussion: "Save the last command you ran:\n\n  fc -ln -1 | srb save \"Clean branches\"",
        options: [.scriptsDirectory, .scriptLanguage, .summary],
        positionals: [nameArgument]
    )

    static func run(_ input: ParsedInput) throws {
        let name = input.required("name")
        guard !Terminal.standardInputIsTerminal else {
            throw CLIError("Pipe the commands in, for example: fc -ln -1 | srb save \(ShellQuote.quote(name))")
        }
        let piped = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
        let body = piped.split(separator: "\n", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { throw CLIError("Nothing came in on standard input, so there is nothing to save.") }

        let url = try Creation.create(
            name: name, description: input.string("description") ?? "", language: input.string("language") ?? "zsh", body: body,
            in: CLIContext(input).scriptsDirectory
        )
        print(url.path)
    }
}

enum Edit: Command {
    static let spec = CommandSpec(
        name: "edit", abstract: "Open a script in $VISUAL or $EDITOR.", options: [.scriptsDirectory], positionals: [scriptArgument]
    )

    static func run(_ input: ParsedInput) throws {
        let target = try CLIContext(input).script(input.required("script"))
        guard target.isUserFile else { throw CLIError("\(target.displayName) is built in, so it can\u{2019}t be edited. Copy it from the app first.") }
        try Editing.open(target.url)
    }
}

enum Open: Command {
    static let spec = CommandSpec(name: "open", abstract: "Open the ScriptRunnerBar app.")

    static func run(_ input: ParsedInput) throws {
        try Terminal.open(["-b", CLIContext.appDomain])
    }
}

enum Creation {
    static func create(name: String, description: String, language: String, body: String?, in folder: URL) throws -> URL {
        guard let language = ScriptLanguage(name: language) else {
            throw CLIError("Unknown language \u{201C}\(language)\u{201D}. Use zsh, bash, python, ruby, perl, node, swift or applescript.")
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return try ScriptCreator.createScript(named: name, description: description, language: language, in: folder, body: body)
        } catch {
            throw CLIError(error.localizedDescription)
        }
    }
}

enum Editing {
    /// `$VISUAL` or `$EDITOR` (which may carry options, like `code -w`), else the default text editor.
    static func open(_ url: URL, environment: [String: String] = ProcessInfo.processInfo.environment) throws {
        guard let editor = [environment["VISUAL"], environment["EDITOR"]].compactMap(\.self).first(where: { !$0.isEmpty }) else {
            try Terminal.open(["-t", url.path])
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", "exec ${=EDITOR} \"$1\"", "srb", url.path]
        process.environment = environment.merging(["EDITOR": editor]) { _, new in new }
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 { throw ExitCode(process.terminationStatus) }
    }
}
