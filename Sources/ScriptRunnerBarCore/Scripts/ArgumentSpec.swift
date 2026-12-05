import Foundation

/// One declared argument: `# @arg mode: today|yesterday|week|month = today -- Which period`.
public struct ArgumentSpec: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case text
        case choice([String])
        case number
        case flag
        case file
        case folder
        case repo
        case secret

        public var isPath: Bool { self == .file || self == .folder || self == .repo }
    }

    public let name: String
    public var kind: Kind
    public var defaultValue: String?
    public var isOptional: Bool
    public var description: String?
    public var isPercentEncoded = false

    public var id: String { name }

    public init(
        name: String, kind: Kind = .text, defaultValue: String? = nil, isOptional: Bool = false,
        description: String? = nil
    ) {
        self.name = name
        self.kind = kind
        self.defaultValue = defaultValue
        self.isOptional = isOptional
        self.description = description
    }

    public var isRequired: Bool { !isOptional && defaultValue == nil && kind != .flag }

    public var choices: [String] {
        if case .choice(let options) = kind { options } else { [] }
    }

    // MARK: - Parsing a header

    /// The text after `@arg`: `name[?]: type [= default] [-- description]`.
    public static func parse(_ text: String) -> ArgumentSpec? {
        var rest = text.trimmingCharacters(in: .whitespaces)

        var description: String?
        if let range = rest.range(of: " -- ") {
            description = String(rest[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            rest = String(rest[..<range.lowerBound])
        }

        var rawDefault: String?
        if let equals = rest.firstIndex(of: "=") {
            rawDefault = String(rest[rest.index(after: equals)...]).trimmingCharacters(in: .whitespaces)
            rest = String(rest[..<equals])
        }

        let namePart: String
        let typePart: String
        if let colon = rest.firstIndex(of: ":") {
            namePart = String(rest[..<colon]).trimmingCharacters(in: .whitespaces)
            typePart = String(rest[rest.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        } else {
            namePart = rest.trimmingCharacters(in: .whitespaces)
            typePart = ""
        }

        let isOptional = namePart.hasSuffix("?")
        let name = isOptional ? String(namePart.dropLast()) : namePart
        guard isValid(name: name), let kind = kind(from: typePart) else { return nil }

        var spec = ArgumentSpec(name: name, kind: kind, isOptional: isOptional, description: description.flatMap { $0.isEmpty ? nil : $0 })
        spec.defaultValue = rawDefault.flatMap { spec.normalizedDefault($0) }
        return spec
    }

    private static func isValid(name: String) -> Bool {
        guard let first = name.first, first.isLetter || first == "_" else { return false }
        return name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
    }

    private static func kind(from text: String) -> Kind? {
        if text.contains("|") {
            let options = text.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard options.count >= 2, !options.contains(""), Set(options).count == options.count else { return nil }
            return .choice(options)
        }
        return switch text.lowercased() {
        case "", "text", "string": .text
        case "number", "int", "integer": .number
        case "flag", "bool", "boolean": .flag
        case "file": .file
        case "folder", "dir", "directory": .folder
        case "repo", "repository": .repo
        case "secret", "password": .secret
        default: .text
        }
    }

    /// A default that doesn't fit its type is dropped, not guessed at.
    private func normalizedDefault(_ value: String) -> String? {
        guard !value.isEmpty else { return nil }
        switch kind {
        case .choice(let options): return options.contains(value) ? value : nil
        case .number: return Double(value) == nil ? nil : value
        case .flag: return Self.isTruthy(value) ? "true" : nil
        default: return value
        }
    }

    static func isTruthy(_ value: String) -> Bool {
        ["true", "on", "yes", "1", "y"].contains(value.lowercased())
    }
}

public enum ArgumentError: Error, Equatable, Sendable {
    case missing(String)
    case notANumber(name: String, value: String)
    case notAChoice(name: String, value: String, options: [String])
}

extension ArgumentError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .missing(let name): "\u{201C}\(name)\u{201D} needs a value."
        case .notANumber(let name, let value): "\u{201C}\(name)\u{201D} must be a number, not \u{201C}\(value)\u{201D}."
        case .notAChoice(let name, let value, let options):
            "\u{201C}\(name)\u{201D} must be one of \(options.joined(separator: ", ")), not \u{201C}\(value)\u{201D}."
        }
    }
}
