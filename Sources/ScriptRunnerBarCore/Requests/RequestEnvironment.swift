import Foundation
import Security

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

public protocol SecretStore {
    func data(for key: String) -> Data?
    func setData(_ data: Data, for key: String) throws
}

public struct KeychainStore: SecretStore {
    public struct Failure: LocalizedError {
        let status: OSStatus
        public var errorDescription: String? {
            "Keychain error \(status): \(SecCopyErrorMessageString(status, nil) as String? ?? "unknown")"
        }
    }

    private let service: String

    public init(service: String = "ScriptRunnerBar") {
        self.service = service
    }

    private func query(for key: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: key]
    }

    public func data(for key: String) -> Data? {
        var query = query(for: key)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    public func setData(_ data: Data, for key: String) throws {
        let update = SecItemUpdate(query(for: key) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw Failure(status: update) }
        var item = query(for: key)
        item[kSecValueData] = data
        item[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlocked
        let add = SecItemAdd(item as CFDictionary, nil)
        guard add == errSecSuccess else { throw Failure(status: add) }
    }
}

/// Environments, values included, live in the `SecretStore`, never in preferences (only the active id).
/// Read lazily: ad-hoc signed builds re-prompt for Keychain access, so non-users never see that prompt.
@MainActor
public final class EnvironmentLibrary {
    private static let key = "requestEnvironments"

    public var onChange: (@MainActor () -> Void)?
    private let store: SecretStore
    private let preferences: PreferenceStore
    private var loaded: [RequestEnvironment]?

    public init(store: SecretStore, preferences: PreferenceStore) {
        self.store = store
        self.preferences = preferences
    }

    public var environments: [RequestEnvironment] {
        if let loaded { return loaded }
        let stored = store.data(for: Self.key).flatMap { try? JSONDecoder().decode([RequestEnvironment].self, from: $0) } ?? []
        loaded = stored
        return stored
    }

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
    public func replace(with environments: [RequestEnvironment]) throws {
        try store.setData(JSONEncoder().encode(environments), for: Self.key)
        loaded = environments
        if active == nil { preferences.activeEnvironmentID = nil }
        onChange?()
    }
}
