import CryptoKit
import Foundation

public struct ScriptVersion: Equatable, Identifiable, Sendable {
    public var id: String { url.lastPathComponent }
    public let date: Date
    public let url: URL
    public let byteCount: Int
}

/// A local snapshot of a script on every save, so a bad save can be undone even where there is no git.
/// Bounded: the newest `maxVersions`, and no more than `maxBytes` per script (the newest is always kept).
public final class VersionStore {
    public static let defaultMaxVersions = 50
    public static let defaultMaxBytes = 20 * 1024 * 1024

    private let root: URL
    private let maxVersions: Int
    private let maxBytes: Int
    private let now: () -> Date
    private let manager = FileManager.default

    public init(root: URL, maxVersions: Int = defaultMaxVersions, maxBytes: Int = defaultMaxBytes, now: @escaping () -> Date = Date.init) {
        self.root = root
        self.maxVersions = max(1, maxVersions)
        self.maxBytes = maxBytes
        self.now = now
    }

    public static var standard: VersionStore {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return VersionStore(root: support.appendingPathComponent("ScriptRunnerBar/Versions", isDirectory: true))
    }

    /// Keeps `contents` as the newest version. Nil, and nothing written, when it equals the newest already.
    @discardableResult
    public func record(_ contents: String, for scriptPath: String) throws -> ScriptVersion? {
        let folder = folder(for: scriptPath)
        let data = Data(contents.utf8)
        if let latest = versions(for: scriptPath).first, (try? Data(contentsOf: latest.url)) == data { return nil }

        try PrivateStorage.createDirectory(folder)
        var stamp = Int(now().timeIntervalSince1970 * 1000)
        // Two saves in the same millisecond must not overwrite each other, and must still sort in order.
        while manager.fileExists(atPath: folder.appendingPathComponent("\(stamp).snap").path) { stamp += 1 }
        let url = folder.appendingPathComponent("\(stamp).snap")
        try PrivateStorage.write(data, to: url)
        prune(scriptPath)
        return ScriptVersion(date: Date(timeIntervalSince1970: Double(stamp) / 1000), url: url, byteCount: data.count)
    }

    /// Newest first.
    public func versions(for scriptPath: String) -> [ScriptVersion] {
        let urls = (try? manager.contentsOfDirectory(at: folder(for: scriptPath), includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return urls.compactMap { url -> ScriptVersion? in
            guard url.pathExtension == "snap", let stamp = Double(url.deletingPathExtension().lastPathComponent) else { return nil }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return ScriptVersion(date: Date(timeIntervalSince1970: stamp / 1000), url: url, byteCount: size)
        }.sorted { $0.date > $1.date }
    }

    public func contents(of version: ScriptVersion) throws -> String {
        try String(contentsOf: version.url, encoding: .utf8)
    }

    public func forget(_ scriptPath: String) {
        try? manager.removeItem(at: folder(for: scriptPath))
    }

    /// The folder is named from the script's path, so renaming a script starts its history over.
    func folder(for scriptPath: String) -> URL {
        let digest = SHA256.hash(data: Data(scriptPath.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent(digest, isDirectory: true)
    }

    private func prune(_ scriptPath: String) {
        var all = versions(for: scriptPath)
        for old in all.dropFirst(maxVersions) { try? manager.removeItem(at: old.url) }
        all = Array(all.prefix(maxVersions))
        var total = all.reduce(0) { $0 + $1.byteCount }
        for old in all.reversed() where total > maxBytes && old != all.first {
            try? manager.removeItem(at: old.url)
            total -= old.byteCount
        }
    }
}
