import Foundation

public final class PreferenceStore {
    private static let scriptsDirectoryKey = "scriptsDirectory"
    private static let argumentsPrefix = "scriptArguments."
    private static let favoritesKey = "favoriteScripts"
    private static let runHistoryKey = "runHistory"
    private static let globalHotKeyKey = "globalHotKeyEnabled"
    private static let shownBuiltInsKey = "shownBuiltInScripts"
    private static let savedRequestsKey = "savedRequests"
    private static let argumentMemoryKey = "argumentMemory"
    private static let activeEnvironmentKey = "activeRequestEnvironment"
    private static let onboardingKey = "hasCompletedOnboarding"

    static var defaultScriptsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Scripts")
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var scriptsDirectory: URL {
        get {
            guard let path = defaults.string(forKey: Self.scriptsDirectoryKey), !path.isEmpty else {
                return Self.defaultScriptsDirectory
            }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        set { defaults.set(newValue.path, forKey: Self.scriptsDirectoryKey) }
    }

    public func arguments(for scriptPath: String) -> String {
        defaults.string(forKey: Self.argumentsKey(for: scriptPath)) ?? ""
    }

    public func setArguments(_ arguments: String, for scriptPath: String) {
        let key = Self.argumentsKey(for: scriptPath)
        if arguments.trimmingCharacters(in: .whitespaces).isEmpty {
            defaults.removeObject(forKey: key)
        } else {
            defaults.set(arguments, forKey: key)
        }
    }

    static func argumentsKey(for scriptPath: String) -> String {
        argumentsPrefix + scriptPath
    }

    public var favorites: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.favoritesKey) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Self.favoritesKey) }
    }

    public var runHistory: RunHistory {
        get { decoded(RunHistory.self, forKey: Self.runHistoryKey) ?? RunHistory() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.runHistoryKey) }
    }

    public var shownBuiltIns: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.shownBuiltInsKey) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Self.shownBuiltInsKey) }
    }

    public var savedRequests: [SavedRequest] {
        get { decoded([SavedRequest].self, forKey: Self.savedRequestsKey) ?? [] }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.savedRequestsKey) }
    }

    public var argumentMemory: ArgumentMemory {
        get { decoded(ArgumentMemory.self, forKey: Self.argumentMemoryKey) ?? ArgumentMemory() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.argumentMemoryKey) }
    }

    public var activeEnvironmentID: UUID? {
        get { defaults.string(forKey: Self.activeEnvironmentKey).flatMap(UUID.init(uuidString:)) }
        set { defaults.set(newValue?.uuidString, forKey: Self.activeEnvironmentKey) }
    }

    /// nil for missing or unreadable data (say, from a future version): start fresh, don't fail launch.
    private func decoded<Value: Decodable>(_ type: Value.Type, forKey key: String) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    public var hasCompletedOnboarding: Bool {
        get { defaults.bool(forKey: Self.onboardingKey) }
        set { defaults.set(newValue, forKey: Self.onboardingKey) }
    }

    public var isGlobalHotKeyEnabled: Bool {
        get { defaults.object(forKey: Self.globalHotKeyKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.globalHotKeyKey) }
    }
}
