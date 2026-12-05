import Foundation

/// Turns what a form collected into the command-line text the run uses, and back again.
public enum ArgumentCommandLine {
    /// Every value is quoted so it never runs as shell syntax; an empty optional in the middle is `''`.
    /// `lenient` is for a form being filled in: a missing or invalid value is left empty instead of throwing.
    public static func build(for specs: [ArgumentSpec], values: [String: String], lenient: Bool = false) throws -> String {
        var flags: [String] = []
        var positional: [String?] = []

        for spec in specs {
            let given = values[spec.name]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let value = given.isEmpty ? spec.defaultValue : given

            if spec.kind == .flag {
                if let value, ArgumentSpec.isTruthy(value) { flags.append("--\(spec.name)") }
                continue
            }
            guard let value, !value.isEmpty else {
                if spec.isRequired, !lenient { throw ArgumentError.missing(spec.name) }
                positional.append(nil)
                continue
            }
            do {
                try validate(value, for: spec)
            } catch where lenient {
                positional.append(nil)
                continue
            }
            positional.append(finalValue(value, for: spec))
        }

        while positional.last == .some(nil) { positional.removeLast() }
        let words = positional.map { ShellCommand.quote($0 ?? "") } + flags
        return words.joined(separator: " ")
    }

    /// The form values a command line stands for, as far as it can tell. Used to refill the form from a recent run.
    public static func values(from commandLine: String, specs: [ArgumentSpec]) -> [String: String] {
        guard let words = try? ShellWords.split(commandLine) else { return [:] }
        let flagNames = Set(specs.filter { $0.kind == .flag }.map { "--\($0.name)" })
        var values: [String: String] = [:]
        var positional = specs.filter { $0.kind != .flag }.makeIterator()

        for word in words {
            if flagNames.contains(word) {
                values[String(word.dropFirst(2))] = "true"
            } else if let spec = positional.next() {
                values[spec.name] = spec.isPercentEncoded ? (word.removingPercentEncoding ?? word) : word
            }
        }
        return values
    }

    private static func validate(_ value: String, for spec: ArgumentSpec) throws {
        switch spec.kind {
        case .number where Double(value) == nil:
            throw ArgumentError.notANumber(name: spec.name, value: value)
        case .choice(let options) where !options.contains(value):
            throw ArgumentError.notAChoice(name: spec.name, value: value, options: options)
        default:
            break
        }
    }

    private static func finalValue(_ value: String, for spec: ArgumentSpec) -> String {
        if spec.isPercentEncoded { return value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? value }
        // Quoting stops the shell expanding `~`, so a path typed with it is expanded here.
        if spec.kind.isPath, value == "~" || value.hasPrefix("~/") { return (value as NSString).expandingTildeInPath }
        return value
    }
}
