import Foundation

/// The Shell tab: type a command, run it in a folder. It runs as a small script with an `@cwd` header, so output, Stop,
/// history and logs work exactly as for any script. The same command in the same folder reuses the same file.
public enum ShellSession {
    public static let historyLimit = 50
    private static let keptFiles = 50

    public enum ShellError: LocalizedError, Equatable {
        case emptyCommand
        case folderMissing(String)

        public var errorDescription: String? {
            switch self {
            case .emptyCommand: "Type a command first."
            case .folderMissing(let path): "The folder \u{201C}\(path)\u{201D} doesn\u{2019}t exist."
            }
        }
    }

    /// The transient script for `command` in `folder`, written under `cache`.
    public static func script(running command: String, in folder: URL, cache: URL) throws -> Script {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ShellError.emptyCommand }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ShellError.folderMissing(folder.path)
        }
        let filename = "shell-\(fingerprint(folder.path + "\n" + trimmed)).sh"
        let url = cache.appendingPathComponent(filename)
        let label = trimmed.split(whereSeparator: \.isNewline).first.map(String.init) ?? trimmed
        let name = "Shell: " + (label.count > 40 ? String(label.prefix(40)) + "\u{2026}" : label)
        let body = "#!/bin/zsh\n# @name: \(name)\n# @cwd: \(folder.path)\n\(trimmed)\n"
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try ScriptFile.write(body, to: url, permissions: 0o755)
        prune(cache, keeping: url)
        guard let script = ScriptDiscovery.discoverScripts(in: cache).first(where: { $0.url.lastPathComponent == filename }) else {
            throw ShellError.emptyCommand
        }
        return script
    }

    /// Newest first, no repeats, bounded.
    public static func adding(_ command: String, to history: [String]) -> [String] {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return history }
        return Array(([trimmed] + history.filter { $0 != trimmed }).prefix(historyLimit))
    }

    /// What "Save as Script" writes: the command, started from the folder it was run in.
    public static func savedBody(for command: String, in folder: URL) -> String {
        "cd \(ShellCommand.quote(folder.path)) || exit 1\n\(command.trimmingCharacters(in: .whitespacesAndNewlines))"
    }

    /// Older transient files go, so the cache doesn't grow with every command ever typed.
    @discardableResult
    static func prune(_ cache: URL, keeping current: URL) -> [URL] {
        let manager = FileManager.default
        let files = ((try? manager.contentsOfDirectory(at: cache, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("shell-") && $0.pathExtension == "sh" }
        let dated = files.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
        let doomed = dated.sorted { $0.1 > $1.1 }.map(\.0).filter { $0 != current }.dropFirst(keptFiles - 1)
        for url in doomed { try? manager.removeItem(at: url) }
        return Array(doomed)
    }

    private static func fingerprint(_ text: String) -> String {
        let hash = text.utf8.reduce(into: UInt64(14_695_981_039_346_656_037)) { $0 = ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        return String(hash, radix: 16)
    }
}
