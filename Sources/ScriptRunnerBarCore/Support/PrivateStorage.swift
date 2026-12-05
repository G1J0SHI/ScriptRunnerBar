import Foundation

/// Folders and files for things only you should read (saved output, script history): no access for anyone else.
enum PrivateStorage {
    private static let folderMode = 0o700
    private static let fileMode = 0o600

    /// Also tightens a folder made by an earlier version, and each folder between it and `Application Support/ScriptRunnerBar`.
    static func createDirectory(_ url: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: folderMode])
        var folder = url.standardizedFileURL
        let root = appFolder
        try manager.setAttributes([.posixPermissions: folderMode], ofItemAtPath: folder.path)
        while folder.path.hasPrefix(root.path + "/") {
            folder = folder.deletingLastPathComponent()
            try manager.setAttributes([.posixPermissions: folderMode], ofItemAtPath: folder.path)
        }
    }

    static func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: fileMode], ofItemAtPath: url.path)
    }

    private static var appFolder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("ScriptRunnerBar", isDirectory: true).standardizedFileURL
    }
}
