import Foundation

/// How built-in scripts are grouped. Raw values appear in script ids, which
/// favorites and history are stored under, so don't rename them.
public enum ToolboxCategory: String, CaseIterable, Sendable {
    case git = "Git"
    case dev = "Dev"
    case xcode = "Xcode"
    case network = "Network"
    case text = "Text"
    case files = "Files"
    case system = "System"
    case productivity = "Productivity"

    public var title: String { rawValue }
}

/// A dev script that ships inside the app and runs from it.
public struct ToolboxScript: Identifiable, Equatable, Sendable {
    public let category: ToolboxCategory
    public let filename: String
    public let contents: String
    /// Parsed from the script's own header: the single source of truth.
    let metadata: ScriptMetadata

    init(_ category: ToolboxCategory, _ filename: String, _ contents: String) {
        self.category = category
        self.filename = filename
        self.contents = contents
        metadata = ScriptMetadataParser.parse(contents)
    }

    /// "Git/kill-port.sh": unique, and stable across releases.
    public var id: String { "\(category.rawValue)/\(filename)" }
    public var name: String { metadata.name ?? filename }
    public var summary: String? { metadata.description }
    /// The id of its runnable `Script`; the prefix can't collide with a path.
    public var scriptID: String { "builtin:\(id)" }

    /// Whether every word of `query` appears in the name, description, file
    /// name or category, so "git branch" finds Recent Branches. Empty matches all.
    public func matches(_ query: String) -> Bool {
        let haystack = [name, summary ?? "", filename, category.title].joined(separator: " ")
        return query.split(whereSeparator: \.isWhitespace)
            .allSatisfy { haystack.localizedCaseInsensitiveContains($0) }
    }
}

public enum Toolbox {
    public static let scripts: [ToolboxScript] = ToolboxCatalog.all

    public static func scripts(in category: ToolboxCategory) -> [ToolboxScript] {
        scripts.filter { $0.category == category }
    }

    public static func scripts(matching query: String) -> [ToolboxScript] {
        scripts.filter { $0.matches(query) }
    }

    /// Where built-ins are written before a run: the app's cache, never the scripts folder.
    public static var cacheDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ScriptRunnerBar/BuiltIn", isDirectory: true)
    }

    public static func runnableScripts(hiding hidden: Set<ToolboxScript.ID>, cachedIn cache: URL = cacheDirectory) -> [Script] {
        scripts.filter { !hidden.contains($0.id) }.map { Script(builtIn: $0, cachedIn: cache) }
    }

    /// Copies a built-in into the scripts folder to customise it; never overwrites.
    @discardableResult
    public static func copy(_ tool: ToolboxScript, to directory: URL) throws -> URL {
        let destination = directory.appendingPathComponent(tool.filename)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw ScriptCreator.CreationError.alreadyExists(destination)
        }
        try ScriptFile.write(tool.contents, to: destination, permissions: 0o755)
        return destination
    }
}

/// The scripts themselves, one file per theme. Each script names its own
/// category, so this order only decides the order within a category.
enum ToolboxCatalog {
    static let all: [ToolboxScript] = git + dev + xcode + connection + network + data + text + generate + files
        + system + diskUsage + clipboard + productivity
}
