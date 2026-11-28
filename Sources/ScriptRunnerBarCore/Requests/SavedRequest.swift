import Foundation

/// A curl command kept under a name, listed and run like a script.
public struct SavedRequest: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    /// As pasted, so editing and "Copy cURL Command" give back what the user wrote.
    public var command: String

    public init(id: UUID = UUID(), name: String, command: String) {
        self.id = id
        self.name = name
        self.command = command
    }

    /// nil when the command doesn't parse; the editor says why.
    public var curl: CurlCommand? { try? CurlCommand(parsing: command) }

    /// Can't collide with a file path or a built-in's `builtin:` id.
    public var scriptID: String { "request:\(id.uuidString)" }
}

/// The saved requests, in the order they were added, persisted on every change.
@MainActor
public final class RequestLibrary {
    public private(set) var requests: [SavedRequest] {
        didSet {
            preferences.savedRequests = requests
            onChange?()
        }
    }

    public var onChange: (@MainActor () -> Void)?
    private let preferences: PreferenceStore

    public init(preferences: PreferenceStore) {
        self.preferences = preferences
        requests = preferences.savedRequests
    }

    public func request(id: UUID) -> SavedRequest? { requests.first { $0.id == id } }

    /// Replaces the request with the same id, or adds it at the end.
    public func save(_ request: SavedRequest) {
        if let index = requests.firstIndex(where: { $0.id == request.id }) {
            requests[index] = request
        } else {
            requests.append(request)
        }
    }

    public func remove(id: UUID) {
        requests.removeAll { $0.id == id }
    }

    /// Added straight after the original.
    @discardableResult
    public func duplicate(id: UUID) -> SavedRequest? {
        guard let index = requests.firstIndex(where: { $0.id == id }) else { return nil }
        let original = requests[index]
        let copy = SavedRequest(name: "\(original.name) copy", command: original.command)
        requests.insert(copy, at: index + 1)
        return copy
    }

    public func scripts(cachedIn cache: URL = Toolbox.cacheDirectory, variables: [String: String] = [:]) -> [Script] {
        requests.map { Script(request: $0, cachedIn: cache, variables: variables) }
    }
}
