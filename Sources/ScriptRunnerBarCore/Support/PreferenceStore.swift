import Foundation

public final class PreferenceStore {
    private static let scriptsDirectoryKey = "scriptsDirectory"
    private static let argumentsPrefix = "scriptArguments."
    private static let favoritesKey = "favoriteScripts"
    private static let runHistoryKey = "runHistory"
    private static let globalHotKeyKey = "globalHotKeyEnabled"
    private static let hiddenBuiltInsKey = "hiddenBuiltInScripts"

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
        get {
            guard let data = defaults.data(forKey: Self.runHistoryKey),
                  let history = try? JSONDecoder().decode(RunHistory.self, from: data)
            else { return RunHistory() }
            return history
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.runHistoryKey) }
    }

    /// Built-ins the user took out of the list. Hidden rather than shown, so
    /// ones added in a later version appear without asking.
    public var hiddenBuiltIns: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.hiddenBuiltInsKey) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Self.hiddenBuiltInsKey) }
    }

    /// On unless turned off: it's the quickest way to the window.
    public var isGlobalHotKeyEnabled: Bool {
        get { defaults.object(forKey: Self.globalHotKeyKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.globalHotKeyKey) }
    }
}
