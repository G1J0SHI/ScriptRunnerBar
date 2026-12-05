import Foundation

struct ScriptMetadata: Equatable, Sendable {
    var name: String?
    var description: String?
    var argumentsHint: String?
    var confirmation: String?
    var arguments: [ArgumentSpec] = []
    var workingDirectory: String?
    var requires: [String] = []
    var schedules: [String] = []
    var watches: [String] = []
    var highlights: [String] = []
    var notifications: [String] = []
    var exposesToAssistants = false
    var wantsTerminal = false

    static let empty = ScriptMetadata()
}

enum ScriptMetadataParser {
    private static let maxLinesScanned = 40

    private static var listDirectives: [(key: String, field: WritableKeyPath<ScriptMetadata, [String]>)] {
        [
            ("@requires", \.requires), ("@schedule", \.schedules),
            ("@watch", \.watches), ("@highlight", \.highlights), ("@notify", \.notifications),
        ]
    }

    static func shebang(in contents: String) -> String? {
        let firstLine = contents.prefix { !$0.isNewline }
        guard firstLine.hasPrefix("#!") else { return nil }
        let interpreter = firstLine.dropFirst(2).trimmingCharacters(in: .whitespaces)
        return interpreter.isEmpty ? nil : interpreter
    }

    /// Reads `#`, `//` or `--` comments up to the first line of code;
    /// the first declaration of each key wins, and every `@arg` line adds an argument.
    static func parse(_ contents: String) -> ScriptMetadata {
        var metadata = ScriptMetadata()
        var raycast = RaycastHeader()

        for rawLine in contents.components(separatedBy: .newlines).prefix(maxLinesScanned) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#!") { continue }
            guard let body = commentBody(of: line) else { break }
            if !raycast.read(body) { read(body, into: &metadata) }
        }
        raycast.fill(&metadata)
        return metadata
    }

    private static var singleValueDirectives: [(key: String, field: WritableKeyPath<ScriptMetadata, String?>)] {
        [
            ("@name:", \.name),
            ("@description:", \.description),
            ("@args:", \.argumentsHint),
            ("@confirm:", \.confirmation),
            ("@cwd:", \.workingDirectory),
        ]
    }

    /// One comment line of the header.
    private static func read(_ body: String, into metadata: inout ScriptMetadata) {
        if let argument = argumentLine(in: body) {
            if let spec = ArgumentSpec.parse(argument), !metadata.arguments.contains(where: { $0.name == spec.name }) {
                metadata.arguments.append(spec)
            }
        } else if isFlag("@mcp", in: body) {
            metadata.exposesToAssistants = true
        } else if isFlag("@terminal", in: body) {
            metadata.wantsTerminal = true
        } else if let (field, value) = listValue(in: body) {
            metadata[keyPath: field].append(value)
        } else if let (field, value) = singleValue(in: body), metadata[keyPath: field] == nil {
            metadata[keyPath: field] = value
        }
    }

    /// The key ends at a space, a colon or the end of the line: `@schedules` and `@watcher` are other words.
    private static func endsKey(_ rest: Substring) -> Bool {
        rest.isEmpty || rest.first == ":" || rest.first?.isWhitespace == true
    }

    /// A directive with no value: `# @mcp` on its own.
    private static func isFlag(_ key: String, in body: String) -> Bool {
        let lowered = body.lowercased()
        return lowered.hasPrefix(key) && endsKey(lowered.dropFirst(key.count))
    }

    private static func singleValue(in body: String) -> (WritableKeyPath<ScriptMetadata, String?>, String)? {
        for directive in singleValueDirectives {
            if let value = directiveValue(in: body, key: directive.key) { return (directive.field, value) }
        }
        return nil
    }

    private static func listValue(in body: String) -> (WritableKeyPath<ScriptMetadata, [String]>, String)? {
        let lowered = body.lowercased()
        for (key, field) in listDirectives where lowered.hasPrefix(key) {
            let rest = body.dropFirst(key.count)
            guard endsKey(rest) else { continue }
            let value = rest.drop { $0 == ":" || $0.isWhitespace }.trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? nil : (field, value)
        }
        return nil
    }

    private static func commentBody(of line: String) -> String? {
        guard let marker = ["//", "--", "#"].first(where: line.hasPrefix) else { return nil }
        return String(line.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces)
    }

    /// `@arg` followed by a space, so the older `@args:` hint line isn't mistaken for it.
    private static func argumentLine(in body: String) -> String? {
        guard body.lowercased().hasPrefix("@arg"), body.dropFirst(4).first?.isWhitespace == true else { return nil }
        let value = body.dropFirst(4).trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }

    private static func directiveValue(in body: String, key: String) -> String? {
        guard body.lowercased().hasPrefix(key.lowercased()) else { return nil }
        let value = String(body.dropFirst(key.count)).trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }
}
