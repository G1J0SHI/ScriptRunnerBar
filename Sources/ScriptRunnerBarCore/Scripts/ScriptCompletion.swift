import Foundation

/// What the shell's Tab key offers for `srb`: script names, then each script's own choices and flags.
public enum ScriptCompletion {
    /// Names that find exactly one script: the file name without its extension, or the full file name when
    /// that alone would be ambiguous.
    public static func names(in scripts: [Script]) -> [String] {
        let bare = scripts.map { ($0.filename as NSString).deletingPathExtension }
        let counts = Dictionary(bare.map { ($0, 1) }, uniquingKeysWith: +)
        var seen = Set<String>()
        return zip(scripts, bare).compactMap { script, name in
            let chosen = counts[name] == 1 ? name : script.filename
            return seen.insert(chosen).inserted ? chosen : nil
        }.sorted()
    }

    /// `words` are what follows `srb run`, with the one being completed last (empty when starting a new word).
    public static func suggestions(scripts: [Script], words: [String]) -> [String] {
        guard let current = words.last else { return [] }
        let finished = Array(words.dropLast())
        guard let query = finished.first else { return names(in: scripts).filter { matches($0, current) } }
        guard let script = try? ScriptResolver.resolve(query: query, in: scripts) else { return [] }

        let specs = script.argumentSpecs
        let given = Array(finished.dropFirst())
        let flags = specs.filter { $0.kind == .flag }
        let positional = specs.filter { $0.kind != .flag }
        if current.hasPrefix("-") {
            return flags.map { "--\($0.name)" }.filter { matches($0, current) && !given.contains($0) }
        }
        let filled = given.filter { !$0.hasPrefix("-") }.count
        guard positional.indices.contains(filled) else { return [] }
        if case .choice(let options) = positional[filled].kind { return options.filter { matches($0, current) } }
        return []
    }

    private static func matches(_ candidate: String, _ typed: String) -> Bool {
        typed.isEmpty || candidate.lowercased().hasPrefix(typed.lowercased())
    }
}
