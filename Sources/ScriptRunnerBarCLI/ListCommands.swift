import Foundation
import ScriptRunnerBarCore

extension OptionSpec {
    fileprivate static let json = OptionSpec.flag("json", help: "Print JSON.")
    fileprivate static let limit = OptionSpec.option("limit", short: "l", value: "count", help: "How many to show.")
}

enum List: Command {
    static let spec = CommandSpec(
        name: "list",
        abstract: "List your scripts.",
        aliases: ["ls"],
        options: [
            .scriptsDirectory,
            .flag("json", help: "Print JSON, with each script's arguments, for other tools."),
            .flag("favorites", help: "Only favorites."),
            .flag("built-in", help: "Only built-in scripts."),
        ]
    )

    static func run(_ input: ParsedInput) {
        let context = CLIContext(input)
        let favoriteIDs = context.preferences.favorites
        let (onlyFavorites, onlyBuiltIn) = (input.flag("favorites"), input.flag("built-in"))
        let scripts = context.scripts.filter { (!onlyFavorites || favoriteIDs.contains($0.id)) && (!onlyBuiltIn || $0.isBuiltIn) }
        print(input.flag("json")
            ? Render.scriptsJSON(scripts, favorites: favoriteIDs)
            : Render.scriptsTable(scripts, favorites: favoriteIDs, history: context.preferences.runHistory))
    }
}

enum Search: Command {
    static let spec = CommandSpec(
        name: "search",
        abstract: "Find scripts by name or description, best match first.",
        options: [.scriptsDirectory, .json, .limit],
        positionals: [PositionalSpec(name: "query", help: "Words to look for.", isVariadic: true)]
    )

    static func run(_ input: ParsedInput) throws {
        let context = CLIContext(input)
        let history = context.preferences.runHistory
        let limit: Int = try input.number("limit") ?? 10
        let found = Array(ScriptSearch.rank(context.scripts, query: input.list("query").joined(separator: " "), history: history).prefix(max(1, limit)))
        let favorites = context.preferences.favorites
        print(input.flag("json") ? Render.scriptsJSON(found, favorites: favorites) : Render.scriptsTable(found, favorites: favorites, history: history))
    }
}

enum History: Command {
    static let spec = CommandSpec(
        name: "history",
        abstract: "What ran lately, newest first.",
        options: [.scriptsDirectory, .json, .limit],
        positionals: [PositionalSpec(name: "script", help: "Only this script.", isRequired: false, completion: .scripts)]
    )

    static func run(_ input: ParsedInput) throws {
        let context = CLIContext(input)
        var records = context.preferences.runHistory.records
        if let script = input.argument("script") {
            let id = try context.script(script).id
            records = records.filter { $0.scriptID == id }
        }
        let limit: Int = try input.number("limit") ?? 20
        records = Array(records.prefix(max(1, limit)))
        print(input.flag("json") ? Render.historyJSON(records, scripts: context.scripts) : Render.historyTable(records, scripts: context.scripts))
    }
}
