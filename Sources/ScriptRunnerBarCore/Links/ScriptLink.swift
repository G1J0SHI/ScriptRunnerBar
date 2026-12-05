import Foundation

public enum LinkError: Error, Equatable, Sendable {
    case malformed
    case unknownAction(String)
    case missingTarget
    case invalidTarget
    case invalidCharacters
    case tooLarge
    case duplicate(String)
    case notFound(String)
    case ambiguous([String])
    case unknownArgument(String)
    case invalidArguments(String)
    case disabled
    case notAllowed
}

extension LinkError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .malformed: "The link isn\u{2019}t a valid ScriptRunnerBar link."
        case .unknownAction(let action): "\u{201C}\(action)\u{201D} isn\u{2019}t something a link can do. Links can run, show, edit or create."
        case .missingTarget: "The link doesn\u{2019}t say which script."
        case .invalidTarget: "The script in a link must be a name or file name, never a path."
        case .invalidCharacters: "The link contains characters that can\u{2019}t be typed, such as a line break."
        case .tooLarge: "The link is too long."
        case .duplicate(let key): "The link gives \u{201C}\(key)\u{201D} more than once."
        case .notFound(let name): "No script is named \u{201C}\(name)\u{201D}."
        case .ambiguous(let names): "More than one script matches (\(names.joined(separator: ", "))). Use a more specific name."
        case .unknownArgument(let name): "The script has no argument called \u{201C}\(name)\u{201D}."
        case .invalidArguments(let reason): reason
        case .disabled: "Links are turned off in Settings."
        case .notAllowed: "Settings only lets links run scripts you have allowed, and this isn\u{2019}t one of them."
        }
    }
}

/// `scriptrunnerbar://run/<script>?args=<text>&<argument>=<value>&background=1`
/// Everything in a link is untrusted: scripts are named, never given as paths, and arguments are quoted words.
public struct ScriptLink: Equatable, Sendable {
    public enum Action: String, Sendable {
        case run, show, edit, new
    }

    public static let scheme = "scriptrunnerbar"
    static let maxTargetLength = 200
    static let maxValueLength = 2000
    static let maxQueryItems = 20
    private static let reserved: Set<String> = ["args", "background", "id", "name", "lang"]
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    public var action: Action
    public var target: String?
    public var id: String?
    public var arguments: String?
    public var named: [String: String] = [:]
    public var background = false
    public var newName: String?
    public var language: String?

    public init(action: Action, target: String? = nil) {
        self.action = action
        self.target = target
    }

    // MARK: - Parsing

    public static func parse(_ url: URL) throws -> ScriptLink {
        guard url.scheme?.lowercased() == scheme, let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = components.host?.lowercased(), !host.isEmpty
        else { throw LinkError.malformed }
        guard let action = Action(rawValue: host) else { throw LinkError.unknownAction(host) }

        var link = ScriptLink(action: action)
        link.target = try target(from: components.percentEncodedPath)

        let items = components.percentEncodedQueryItems ?? []
        guard items.count <= maxQueryItems else { throw LinkError.tooLarge }
        var seen: Set<String> = []
        for item in items {
            guard let key = item.name.removingPercentEncoding, let value = (item.value ?? "").removingPercentEncoding else { throw LinkError.malformed }
            guard seen.insert(key).inserted else { throw LinkError.duplicate(key) }
            try link.apply(key: key, value: value)
        }

        switch action {
        case .new: if link.newName == nil { throw LinkError.missingTarget }
        case .run, .show, .edit: if link.target == nil, link.id == nil { throw LinkError.missingTarget }
        }
        return link
    }

    private static func target(from percentEncodedPath: String) throws -> String? {
        let trimmed = percentEncodedPath.hasPrefix("/") ? String(percentEncodedPath.dropFirst()) : percentEncodedPath
        guard !trimmed.isEmpty else { return nil }
        // A second path segment (or a decoded slash) would be a path, and paths are never accepted.
        guard !trimmed.contains("/"), let decoded = trimmed.removingPercentEncoding else { throw LinkError.invalidTarget }
        return try validTarget(decoded)
    }

    private static func validTarget(_ value: String) throws -> String {
        guard !value.isEmpty, !value.contains("/"), !value.contains("\\"), value != ".", value != ".." else { throw LinkError.invalidTarget }
        try checkText(value, limit: maxTargetLength)
        return value
    }

    private static func checkText(_ value: String, limit: Int) throws {
        guard value.count <= limit else { throw LinkError.tooLarge }
        guard !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || $0 == "\u{2028}" || $0 == "\u{2029}" }) else {
            throw LinkError.invalidCharacters
        }
    }

    private mutating func apply(key: String, value: String) throws {
        try Self.checkText(key, limit: Self.maxTargetLength)
        try Self.checkText(value, limit: Self.maxValueLength)
        switch key {
        case "args": arguments = value
        case "id": id = value
        case "name": newName = value.isEmpty ? nil : value
        case "lang": language = value.isEmpty ? nil : value
        case "background": background = ["1", "true", "yes"].contains(value.lowercased())
        default:
            guard Self.isValidArgumentName(key) else { throw LinkError.invalidCharacters }
            named[key] = value
        }
    }

    static func isValidArgumentName(_ name: String) -> Bool {
        guard let first = name.first, first.isLetter || first == "_", !reserved.contains(name) else { return false }
        return name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
    }

    // MARK: - Building

    public var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = action.rawValue
        if let target { components.percentEncodedPath = "/" + Self.encode(target) }

        var items: [(String, String)] = []
        if let id { items.append(("id", id)) }
        if let newName { items.append(("name", newName)) }
        if let language { items.append(("lang", language)) }
        if let arguments, !arguments.isEmpty { items.append(("args", arguments)) }
        items += named.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        if background { items.append(("background", "1")) }
        if !items.isEmpty {
            components.percentEncodedQuery = items.map { "\(Self.encode($0.0))=\(Self.encode($0.1))" }.joined(separator: "&")
        }
        return components.url ?? URL(string: "\(Self.scheme)://\(action.rawValue)")!
    }

    private static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? text
    }
}
