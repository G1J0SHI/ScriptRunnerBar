import Foundation

public struct Script: Equatable, Identifiable, Sendable {
    /// The file path, or `builtin:<category>/<file>` for a built-in, so its
    /// arguments, star and history don't depend on where the cache lives.
    public let id: String
    public let url: URL
    /// False for a script-looking file without the executable bit. It's still
    /// listed, with a one-click `chmod +x`.
    public let isExecutable: Bool
    /// The `#!` interpreter ("/usr/bin/env python3"); nil for an executable
    /// file without one, which zsh runs itself.
    public let shebang: String?
    /// Folder relative to the scripts root ("deploy/prod"), or a built-in's category.
    let group: String?
    let metadata: ScriptMetadata
    /// Set when the script ships inside the app.
    public let builtIn: ToolboxScript?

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
    }

    /// `url` is where `prepareToRun()` will write it, inside `cache`.
    init(builtIn tool: ToolboxScript, cachedIn cache: URL) {
        id = tool.scriptID
        url = cache.appendingPathComponent(tool.id)
        metadata = tool.metadata
        shebang = ScriptMetadataParser.shebang(in: tool.contents)
        group = tool.category.title
        isExecutable = true
        builtIn = tool
    }

    public var filename: String { url.lastPathComponent }
    public var displayName: String { metadata.name ?? filename }
    public var subtitle: String? { metadata.description }
    /// What the script expects in its Arguments field, from `@args`.
    public var argumentsHint: String? { metadata.argumentsHint }
    /// Asked before each run, from `@confirm`.
    public var confirmationPrompt: String? { metadata.confirmation }
    public var isBuiltIn: Bool { builtIn != nil }

    /// Its own folder, or home for a built-in so `Code/app` style arguments work.
    public var workingDirectory: URL {
        isBuiltIn ? FileManager.default.homeDirectoryForCurrentUser : url.deletingLastPathComponent()
    }

    /// Writes a built-in's file just before a run, fresh each time. No-op for files.
    public func prepareToRun() throws {
        guard let builtIn else { return }
        try ScriptFile.write(builtIn.contents, to: url, permissions: 0o700)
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

    /// Finder-style matching (case- and accent-insensitive) on every visible field.
    public func matches(filter: String) -> Bool {
        let needle = filter.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return true }
        return [filename, displayName, subtitle, group]
            .compactMap { $0 }
            .contains { $0.localizedStandardContains(needle) }
    }
}
