import Foundation
import Security

/// A named set of values for `{{placeholders}}` in requests: Local, Staging, Prod.
public struct RequestEnvironment: Codable, Equatable, Identifiable, Sendable {
    public struct Variable: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public var name: String
        public var value: String
        /// Masked in the editor. Every value is kept in the Keychain either way.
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

    /// Later definitions of a name win; blank names are ignored.
    public var values: [String: String] {
        variables.reduce(into: [:]) { values, variable in
            let name = variable.name.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { values[name] = variable.value }
        }
    }
}

/// `{{name}}` placeholders, with an optional default as `{{name|default}}`,
/// filled in after the command is split into arguments, so a value can never
/// change how the command is read.
public enum Placeholders {
    public struct Reference: Equatable, Sendable {
        public let name: String
        /// What `{{name|default}}` uses when nothing else supplies a value.
        public let fallback: String?
        let range: NSRange
    }

    private static let pattern = try! NSRegularExpression(pattern: #"\{\{\s*([A-Za-z0-9_.-]+)\s*(?:\|([^{}]*))?\}\}"#)

    public static func references(in text: String) -> [Reference] {
        pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let name = Range(match.range(at: 1), in: text).map({ String(text[$0]) }) else { return nil }
            let fallback = Range(match.range(at: 2), in: text).map { String(text[$0]) }
            return Reference(name: name, fallback: fallback, range: match.range)
        }
    }

    /// Each name once, in order of first use.
    public static func names(in text: String) -> [String] {
        var seen: Set<String> = []
        return references(in: text).map(\.name).filter { seen.insert($0).inserted }
    }

    /// Names with no default: a run needs a value for each.
    public static func requiredNames(in text: String) -> [String] {
        let optional = Set(references(in: text).filter { $0.fallback != nil }.map(\.name))
        return names(in: text).filter { !optional.contains($0) }
    }

    /// A value wins over a default; a name with neither is left as written.
    public static func fill(_ text: String, with values: [String: String]) -> String {
        var result = text
        for reference in references(in: text).reversed() {
            guard let value = values[reference.name] ?? reference.fallback,
                  let range = Range(reference.range, in: result) else { continue }
            result.replaceSubrange(range, with: value)
        }
        return result
    }
}

/// Somewhere private for small secrets.
public protocol SecretStore {
    func data(for key: String) -> Data?
    func setData(_ data: Data, for key: String) throws
}

/// The login Keychain, as generic passwords under one service.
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

/// The request environments and which one is active. The environments, values
/// included, live in a `SecretStore` (the Keychain in the app), never in the
/// preferences file; only the active environment's id is kept there.
///
/// Read lazily: an ad-hoc signed app is asked for Keychain access after each
/// rebuild, so someone who never uses environments never sees that prompt.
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

    /// The active environment's values, or none.
    public var activeValues: [String: String] { active?.values ?? [:] }

    public func activate(_ id: UUID?) {
        preferences.activeEnvironmentID = id
        onChange?()
    }

    /// Replaces them all, as the editor saves. An active environment that was
    /// deleted leaves none active.
    public func replace(with environments: [RequestEnvironment]) throws {
        try store.setData(JSONEncoder().encode(environments), for: Self.key)
        loaded = environments
        if active == nil { preferences.activeEnvironmentID = nil }
        onChange?()
    }
}
