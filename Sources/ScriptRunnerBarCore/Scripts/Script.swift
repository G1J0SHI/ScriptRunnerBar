import Foundation

public struct Script: Equatable, Identifiable, Sendable {
    public let id: String
    public let url: URL
    public let isExecutable: Bool
    public let shebang: String?
    public let group: String?
    let metadata: ScriptMetadata
    public let builtIn: ToolboxScript?
    public let request: SavedRequest?
    public let requestVariables: [String: String]

    init(
        url: URL,
        metadata: ScriptMetadata = .empty,
        shebang: String? = nil,
        group: String? = nil,
        isExecutable: Bool = true
    ) {
        id = url.path
        self.url = url
        self.metadata = metadata
        self.shebang = shebang
        self.group = group
        self.isExecutable = isExecutable
        builtIn = nil
        request = nil
        requestVariables = [:]
    }

    init(builtIn tool: ToolboxScript, cachedIn cache: URL) {
        id = tool.scriptID
        url = cache.appendingPathComponent(tool.id)
        metadata = tool.metadata
        shebang = ScriptMetadataParser.shebang(in: tool.contents)
        group = tool.category.title
        isExecutable = true
        builtIn = tool
        request = nil
        requestVariables = [:]
    }

    public var filename: String { url.lastPathComponent }
    public var displayName: String { metadata.name ?? filename }
    public var subtitle: String? { metadata.description }
    public var argumentsHint: String? { metadata.argumentsHint }
    public var argumentSpecs: [ArgumentSpec] { metadata.arguments }
    public var confirmationPrompt: String? { metadata.confirmation }

    public var requiredTools: [String] {
        var seen = Set<String>()
        return metadata.requires.flatMap { $0.split(whereSeparator: { $0 == "," || $0.isWhitespace }).map(String.init) }
            .filter { seen.insert($0).inserted }
    }

    public var scheduleSpecs: [String] { metadata.schedules }
    public var exposesToAssistants: Bool { metadata.exposesToAssistants }
    public var wantsTerminal: Bool { metadata.wantsTerminal }
    public var watchPaths: [String] { metadata.watches }
    public var outputRules: OutputRules { OutputRules(highlights: metadata.highlights, notifications: metadata.notifications) }
    public var isBuiltIn: Bool { builtIn != nil }
    public var isRequest: Bool { request != nil }
    public var isUserFile: Bool { !isBuiltIn && !isRequest }

    public var workingDirectory: URL {
        if isUserFile, let custom = metadata.workingDirectory {
            let expanded = (custom as NSString).expandingTildeInPath
            return URL(fileURLWithPath: expanded, relativeTo: url.deletingLastPathComponent()).standardizedFileURL
        }
        return isUserFile ? url.deletingLastPathComponent() : FileManager.default.homeDirectoryForCurrentUser
    }

    public func prepareToRun() throws {
        let contents = builtIn?.contents ?? (isRequest ? RequestRunner.contents : nil)
        guard let contents else { return }
        try ScriptFile.write(contents, to: url, permissions: 0o700)
    }

    public func makeExecutable() throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let mode = (attributes[.posixPermissions] as? Int) ?? 0o644
        try FileManager.default.setAttributes([.posixPermissions: mode | 0o111], ofItemAtPath: url.path)
    }

    @discardableResult
    public func moveToTrash() throws -> URL? {
        var trashed: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
        return trashed as URL?
    }

    public func matches(filter: String) -> Bool {
        ScriptSearch.score(self, query: filter) != nil
    }
}
