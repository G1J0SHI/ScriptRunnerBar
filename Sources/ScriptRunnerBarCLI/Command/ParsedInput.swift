import Foundation

/// What was typed after a command's name, matched to its spec.
struct ParsedInput {
    private var flags: Set<String> = []
    private var values: [String: String] = [:]
    private var arguments: [String: [String]] = [:]

    func flag(_ name: String) -> Bool { flags.contains(name) }

    func string(_ name: String) -> String? { values[name] }

    func argument(_ name: String) -> String? { arguments[name]?.first }

    /// An argument the spec marks required, which parsing has already made sure is there.
    func required(_ name: String) -> String { arguments[name]?.first ?? "" }

    func list(_ name: String) -> [String] { arguments[name] ?? [] }

    func number<T: LosslessStringConvertible>(_ name: String) throws -> T? {
        guard let text = values[name] else { return nil }
        guard let number = T(text) else { throw UsageError("The value \u{2018}\(text)\u{2019} is invalid for \u{2018}--\(name)\u{2019}.") }
        return number
    }

    /// Reads `words` against `spec`. Options come first; a command that passes things on hands over
    /// everything after its first argument untouched, so a script's own `--flags` stay the script's.
    static func parse(_ words: [String], for spec: CommandSpec) throws -> ParsedInput {
        var input = ParsedInput()
        var positional: [String] = []
        var optionsEnded = false
        var index = 0
        while index < words.count {
            let word = words[index]
            index += 1
            if optionsEnded || !word.hasPrefix("-") || word == "-" {
                positional.append(word)
                if spec.passesEverythingAfterTheFirstArgument, positional.count == 1 {
                    positional += words[index...]
                    break
                }
            } else if word == "--" {
                optionsEnded = true
            } else if word == "-h" || word == "--help" {
                throw HelpRequested(text: "")
            } else {
                try input.readOption(word, following: words, at: &index, spec: spec)
            }
        }
        try input.assign(positional, to: spec)
        return input
    }

    private mutating func readOption(_ word: String, following words: [String], at index: inout Int, spec: CommandSpec) throws {
        let isLong = word.hasPrefix("--")
        let body = String(word.dropFirst(isLong ? 2 : 1))
        let (name, attached) = Self.split(body, isLong: isLong)
        guard let option = spec.options.first(where: { isLong ? $0.long == name : $0.short.map(String.init) == name }) else {
            throw UsageError("Unknown option \u{2018}\(isLong ? "--" : "-")\(name)\u{2019}.")
        }
        guard option.takesValue else {
            if attached != nil { throw UsageError("The option \u{2018}--\(option.long)\u{2019} doesn\u{2019}t take a value.") }
            flags.insert(option.long)
            return
        }
        if let attached {
            values[option.long] = attached
        } else if index < words.count {
            values[option.long] = words[index]
            index += 1
        } else {
            throw UsageError("Missing value for \u{2018}--\(option.long)\u{2019}.")
        }
    }

    /// `limit=5` and `l5` both mean a name and a value stuck to it.
    private static func split(_ body: String, isLong: Bool) -> (name: String, attached: String?) {
        if isLong {
            guard let equals = body.firstIndex(of: "=") else { return (body, nil) }
            return (String(body[..<equals]), String(body[body.index(after: equals)...]))
        }
        guard body.count > 1 else { return (body, nil) }
        let value = String(body.dropFirst())
        return (String(body.prefix(1)), value.hasPrefix("=") ? String(value.dropFirst()) : value)
    }

    private mutating func assign(_ words: [String], to spec: CommandSpec) throws {
        var remaining = words[...]
        for slot in spec.positionals {
            if slot.isVariadic {
                arguments[slot.name] = Array(remaining)
                remaining = []
            } else if let word = remaining.popFirst() {
                arguments[slot.name] = [word]
            }
            if slot.isRequired, arguments[slot.name]?.isEmpty ?? true {
                throw UsageError("Missing expected argument \u{2018}\(slot.usage)\u{2019}.")
            }
        }
        if let extra = remaining.first { throw UsageError("Unexpected argument \u{2018}\(extra)\u{2019}.") }
    }
}
