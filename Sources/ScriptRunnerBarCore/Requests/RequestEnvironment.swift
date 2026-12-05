import Foundation

// MARK: - RequestEnvironment

public struct RequestEnvironment: Codable, Equatable, Identifiable, Sendable {
    public struct Variable: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public var name: String
        public var value: String
        public var isSecret: Bool

        public init(id: UUID = UUID(), name: String = "", value: String = "", isSecret: Bool = false) {
            self.id = id
            self.name = name
            self.value = value
            self.isSecret = isSecret
        }
    }

    public let id: UUID
    public var name: String
    public var variables: [Variable]

    public init(id: UUID = UUID(), name: String, variables: [Variable] = []) {
        self.id = id
        self.name = name
        self.variables = variables
    }

    public var values: [String: String] {
        variables.reduce(into: [:]) { values, variable in
            let name = variable.name.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { values[name] = variable.value }
        }
    }
}

// MARK: - Placeholders

/// `{{name}}` or `{{name|default}}`, filled in after the command is split into arguments,
/// so a value can never change how the command is read.
public enum Placeholders {
    public struct Reference: Equatable, Sendable {
        public let name: String
        public let fallback: String?
        let range: Range<String.Index>
    }

    public static func references(in text: String) -> [Reference] {
        // Built per call, not shared as a static, because `Regex` isn't Sendable.
        text.matches(of: /\{\{\s*([A-Za-z0-9_.\-]+)\s*(?:\|([^{}]*))?\}\}/).map { match in
            Reference(name: String(match.1), fallback: match.2.map(String.init), range: match.range)
        }
    }

    /// Each name once, in order of first use.
    public static func names(in text: String) -> [String] {
        var seen: Set<String> = []
        return references(in: text).map(\.name).filter { seen.insert($0).inserted }
    }

    public static func requiredNames(in text: String) -> [String] {
        let optional = Set(references(in: text).filter { $0.fallback != nil }.map(\.name))
        return names(in: text).filter { !optional.contains($0) }
    }

    /// A value wins over a default; a name with neither is left as written.
    /// One pass over the original text, so a value is never read as a placeholder.
    public static func fill(_ text: String, with values: [String: String]) -> String {
        var result = ""
        var copied = text.startIndex
        for reference in references(in: text) {
            result += text[copied..<reference.range.lowerBound]
            result += values[reference.name] ?? reference.fallback ?? String(text[reference.range])
            copied = reference.range.upperBound
        }
        return result + text[copied...]
    }
}

// MARK: - EnvironmentLibrary

/// The saved request environments and which one is active, both kept in preferences.
@MainActor
public final class EnvironmentLibrary {
    public var onChange: (@MainActor () -> Void)?
    private let preferences: PreferenceStore

    public init(preferences: PreferenceStore) {
        self.preferences = preferences
    }

    public var environments: [RequestEnvironment] { preferences.requestEnvironments }

    public var active: RequestEnvironment? {
        guard let id = preferences.activeEnvironmentID else { return nil }
        return environments.first { $0.id == id }
    }

    public var activeValues: [String: String] { active?.values ?? [:] }

    public func activate(_ id: UUID?) {
        preferences.activeEnvironmentID = id
        onChange?()
    }

    /// Deleting the active environment leaves none active.
    public func replace(with environments: [RequestEnvironment]) {
        preferences.requestEnvironments = environments
        if active == nil { preferences.activeEnvironmentID = nil }
        onChange?()
    }
}
