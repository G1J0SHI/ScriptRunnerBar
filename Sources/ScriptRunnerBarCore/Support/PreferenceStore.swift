import Foundation

public final class PreferenceStore {
    private static let scriptsDirectoryKey = "scriptsDirectory"
    private static let argumentsPrefix = "scriptArguments."
    private static let favoritesKey = "favoriteScripts"
    private static let runHistoryKey = "runHistory"
    private static let globalHotKeyKey = "globalHotKeyEnabled"
    private static let shownBuiltInsKey = "shownBuiltInScripts"
    private static let hiddenBuiltInsKey = "hiddenBuiltInScripts"  // before built-ins were opt-in
    private static let savedRequestsKey = "savedRequests"
    private static let argumentMemoryKey = "argumentMemory"
    private static let activeEnvironmentKey = "activeRequestEnvironment"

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

    /// Clearing a field removes its key rather than storing "".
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

    /// Script paths pinned to the top of the list.
    public var favorites: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.favoritesKey) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Self.favoritesKey) }
    }

    /// Unreadable data (say, from a future version) starts a fresh history
    /// rather than failing the launch.
    public var runHistory: RunHistory {
        get { decoded(RunHistory.self, forKey: Self.runHistoryKey) ?? RunHistory() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.runHistoryKey) }
    }

    /// Built-ins the user chose to list. None until they pick some, so nothing
    /// appears on its own, not even scripts added in a later version.
    public var shownBuiltIns: Set<String> {
        get {
            if let shown = defaults.stringArray(forKey: Self.shownBuiltInsKey) { return Set(shown) }
            // Built-ins used to be listed unless hidden: keep that list for whoever hid some.
            guard let hidden = defaults.stringArray(forKey: Self.hiddenBuiltInsKey) else { return [] }
            return Set(Toolbox.scripts.map(\.id)).subtracting(hidden)
        }
        set { defaults.set(newValue.sorted(), forKey: Self.shownBuiltInsKey) }
    }

    /// Saved curl requests. Unreadable data starts an empty list, as with history.
    public var savedRequests: [SavedRequest] {
        get { decoded([SavedRequest].self, forKey: Self.savedRequestsKey) ?? [] }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.savedRequestsKey) }
    }

    /// Recent and saved arguments for each script.
    public var argumentMemory: ArgumentMemory {
        get { decoded(ArgumentMemory.self, forKey: Self.argumentMemoryKey) ?? ArgumentMemory() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.argumentMemoryKey) }
    }

    /// The request environment whose values fill in `{{placeholders}}`; nil for none.
    public var activeEnvironmentID: UUID? {
        get { defaults.string(forKey: Self.activeEnvironmentKey).flatMap(UUID.init(uuidString:)) }
        set { defaults.set(newValue?.uuidString, forKey: Self.activeEnvironmentKey) }
    }

    /// nil for missing or unreadable data (say, from a future version).
    private func decoded<Value: Decodable>(_ type: Value.Type, forKey key: String) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    /// On unless turned off: it's the quickest way to the window.
    public var isGlobalHotKeyEnabled: Bool {
        get { defaults.object(forKey: Self.globalHotKeyKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.globalHotKeyKey) }
    }
}
