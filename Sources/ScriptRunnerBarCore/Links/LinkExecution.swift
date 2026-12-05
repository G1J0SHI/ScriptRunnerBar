import Foundation

// MARK: - ScriptResolver

public enum ScriptResolver {
    /// The one script a link means. A name that fits several scripts is refused, never guessed.
    public static func resolve(_ link: ScriptLink, in scripts: [Script]) throws -> Script {
        if let id = link.id {
            guard let script = scripts.first(where: { $0.id == id }) else { throw LinkError.notFound(id) }
            return script
        }
        guard let target = link.target else { throw LinkError.missingTarget }
        let wanted = target.lowercased()
        let matches = scripts.filter { $0.filename.lowercased() == wanted || $0.displayName.lowercased() == wanted }
        switch matches.count {
        case 0: throw LinkError.notFound(target)
        case 1: return matches[0]
        default: throw LinkError.ambiguous(matches.map(\.filename))
        }
    }

    /// For the command line, where `standup` should find `standup.sh`, and a path should find the script at that path.
    /// Still refuses a name that fits several scripts.
    public static func resolve(query: String, in scripts: [Script]) throws -> Script {
        let expanded = (query as NSString).expandingTildeInPath
        let real = URL(fileURLWithPath: expanded).resolvingSymlinksInPath().path
        if let byPath = scripts.first(where: { $0.id == expanded || $0.url.resolvingSymlinksInPath().path == real }) {
            return byPath
        }
        let wanted = query.lowercased()
        let matches = scripts.filter {
            $0.filename.lowercased() == wanted || $0.displayName.lowercased() == wanted
                || ($0.filename as NSString).deletingPathExtension.lowercased() == wanted
        }
        switch matches.count {
        case 0: throw LinkError.notFound(query)
        case 1: return matches[0]
        default: throw LinkError.ambiguous(matches.map(\.id))
        }
    }

    /// A link for this script: its file name when that is unambiguous, then its name, otherwise its exact ID.
    /// A name the parser would refuse (a slash, say) is skipped too, so every link made here can be opened.
    public static func link(for script: Script, among scripts: [Script], arguments: String = "") -> ScriptLink {
        var link = ScriptLink(action: .run)
        for candidate in [script.filename, script.displayName] {
            link.target = candidate
            guard (try? ScriptLink.parse(link.url)) != nil, (try? resolve(link, in: scripts))?.id == script.id else { continue }
            return finish(link, arguments: arguments, script: script)
        }
        link.target = nil
        link.id = script.id
        return finish(link, arguments: arguments, script: script)
    }

    /// Typed arguments become named values, so the link reads `?mode=week`; anything else stays free text.
    private static func finish(_ link: ScriptLink, arguments: String, script: Script) -> ScriptLink {
        var link = link
        let specs = script.argumentSpecs
        guard !arguments.trimmingCharacters(in: .whitespaces).isEmpty else { return link }
        if specs.isEmpty {
            link.arguments = arguments
        } else {
            let values = ArgumentCommandLine.values(from: arguments, specs: specs)
            for spec in specs where spec.kind != .secret {
                if let value = values[spec.name], !value.isEmpty { link.named[spec.name] = value }
            }
        }
        return link
    }
}

// MARK: - LinkArguments

public enum LinkArguments {
    private static let maxWords = 50

    /// The command line a link runs with. Every word is quoted, so `;`, `|`, `$( )` and backticks arrive as
    /// plain text. Declared arguments are checked against their types, and unknown names are refused.
    public static func commandLine(for link: ScriptLink, script: Script, home: String = NSHomeDirectory()) throws -> String {
        let specs = script.argumentSpecs
        guard !specs.isEmpty else {
            if let name = link.named.keys.sorted().first { throw LinkError.unknownArgument(name) }
            return try quotedWords(in: link.arguments ?? "", home: home)
        }

        var values = try ArgumentCommandLine.values(from: quotedWords(in: link.arguments ?? "", home: home), specs: specs)
        for (name, value) in link.named {
            guard let spec = specs.first(where: { $0.name == name }) else { throw LinkError.unknownArgument(name) }
            guard spec.kind != .secret else { throw LinkError.invalidArguments("Secrets can\u{2019}t be passed in a link.") }
            values[name] = value
        }
        do {
            return try ArgumentCommandLine.build(for: specs, values: values)
        } catch {
            throw LinkError.invalidArguments(error.localizedDescription)
        }
    }

    /// Unquoted shell syntax (`;`, `|`, `>`, `$( )`, backticks) is refused with a reason; quoted text is just text.
    /// For the command line, where the shell has already split and expanded the words, so only typing is checked.
    public static func commandLine(forWords words: [String], script: Script) throws -> String {
        let quoted = words.map { ShellCommand.quote($0) }.joined(separator: " ")
        let specs = script.argumentSpecs
        guard !specs.isEmpty else { return quoted }
        do {
            return try ArgumentCommandLine.build(for: specs, values: ArgumentCommandLine.values(from: quoted, specs: specs))
        } catch {
            throw LinkError.invalidArguments(error.localizedDescription)
        }
    }

    private static func quotedWords(in text: String, home: String) throws -> String {
        let words: [String]
        do {
            words = try ShellWords.split(text)
        } catch ShellWords.SplitError.unsupported(let syntax) {
            throw LinkError.invalidArguments(
                "The arguments use \(syntax), which a link won\u{2019}t run. Put the text in quotes if you meant it literally."
            )
        } catch {
            throw LinkError.invalidArguments("The arguments have a quote that is never closed.")
        }
        guard words.count <= maxWords else { throw LinkError.tooLarge }
        return words.map { ShellCommand.quote(expandingHome($0, home: home)) }.joined(separator: " ")
    }

    /// Quotes stop the shell expanding `~`, so a leading one is expanded here.
    private static func expandingHome(_ word: String, home: String) -> String {
        if word == "~" { return home }
        return word.hasPrefix("~/") ? home + word.dropFirst() : word
    }
}

// MARK: - LinkPolicy

/// Who may run what from a link: Off, Ask (the default) or Allowed only, plus the scripts you chose to always allow.
public struct LinkPolicy: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable {
        case off, ask, allowedOnly
    }

    public enum Decision: Equatable, Sendable {
        case run
        case ask
        case refuse(LinkError)
    }

    public var mode: Mode
    public private(set) var allowed: Set<String>

    public init(mode: Mode = .ask, allowed: Set<String> = []) {
        self.mode = mode
        self.allowed = allowed
    }

    public mutating func allow(_ scriptID: String) { allowed.insert(scriptID) }
    public mutating func disallow(_ scriptID: String) { allowed.remove(scriptID) }

    /// Showing and editing only open something, so they are always fine. Running and creating are the risky ones.
    public func decide(_ link: ScriptLink, script: Script?) -> Decision {
        if link.action == .show || link.action == .edit { return .run }
        if mode == .off { return .refuse(.disabled) }
        guard link.action == .run, let script else { return .ask }
        // A script that asks for confirmation always does, however it was started.
        if script.confirmationPrompt != nil { return .ask }
        switch mode {
        case .off: return .refuse(.disabled)
        case .ask: return allowed.contains(script.id) ? .run : .ask
        case .allowedOnly: return allowed.contains(script.id) ? .run : .refuse(.notAllowed)
        }
    }
}
