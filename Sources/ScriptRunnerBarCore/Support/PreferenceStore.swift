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
    private static let requestEnvironmentsKey = "requestEnvironments"
    private static let onboardingKey = "hasCompletedOnboarding"
    private static let seenBuiltInVersionKey = "seenBuiltInVersion"
    private static let linkPolicyKey = "linkPolicy"
    private static let terminalAppKey = "terminalApp"
    private static let shellHistoryKey = "shellHistory"
    private static let shellFolderKey = "shellFolder"
    private static let userEnvironmentKey = "userEnvironment"
    private static let automationEnabledKey = "automationEnabled"
    private static let automationAllowedKey = "automationAllowedScripts"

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

    public var shellHistory: [String] {
        get { defaults.stringArray(forKey: Self.shellHistoryKey) ?? [] }
        set { defaults.set(Array(newValue.prefix(ShellSession.historyLimit)), forKey: Self.shellHistoryKey) }
    }

    public var shellFolder: URL {
        get {
            let home = FileManager.default.homeDirectoryForCurrentUser
            guard let path = defaults.string(forKey: Self.shellFolderKey), FileManager.default.fileExists(atPath: path) else { return home }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        set { defaults.set(newValue.path, forKey: Self.shellFolderKey) }
    }

    public var terminalApp: TerminalApp {
        get { defaults.string(forKey: Self.terminalAppKey).flatMap(TerminalApp.init(rawValue:)) ?? .terminal }
        set { defaults.set(newValue.rawValue, forKey: Self.terminalAppKey) }
    }

    public var linkPolicy: LinkPolicy {
        get { decoded(LinkPolicy.self, forKey: Self.linkPolicyKey) ?? LinkPolicy() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.linkPolicyKey) }
    }

    public var userEnvironment: UserEnvironment {
        get { decoded(UserEnvironment.self, forKey: Self.userEnvironmentKey) ?? UserEnvironment() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.userEnvironmentKey) }
    }

    public var isAutomationEnabled: Bool {
        get { defaults.bool(forKey: Self.automationEnabledKey) }
        set { defaults.set(newValue, forKey: Self.automationEnabledKey) }
    }

    public var automationAllowed: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.automationAllowedKey) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Self.automationAllowedKey) }
    }

    public var requestEnvironments: [RequestEnvironment] {
        get { decoded([RequestEnvironment].self, forKey: Self.requestEnvironmentsKey) ?? [] }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.requestEnvironmentsKey) }
    }

    public var activeEnvironmentID: UUID? {
        get { defaults.string(forKey: Self.activeEnvironmentKey).flatMap(UUID.init(uuidString:)) }
        set { defaults.set(newValue?.uuidString, forKey: Self.activeEnvironmentKey) }
    }

    /// nil for missing or unreadable data (say, from a future version): start fresh, don't fail launch.
    private func decoded<Value: Decodable>(_ type: Value.Type, forKey key: String) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    public var seenBuiltInVersion: String? {
        get { defaults.string(forKey: Self.seenBuiltInVersionKey) }
        set { defaults.set(newValue, forKey: Self.seenBuiltInVersionKey) }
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
