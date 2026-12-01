import Foundation

public enum ScriptFile {
    static func write(_ contents: String, to url: URL, permissions: Int) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        try fileManager.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
    }

    public static func duplicate(_ url: URL) throws -> URL {
        let destination = unusedURL(for: url)
        try FileManager.default.copyItem(at: url, to: destination)
        return destination
    }

    /// `url`, or the first free "name copy.ext", "name copy 2.ext"... as Finder names them:
    /// nothing is ever overwritten.
    static func unusedURL(for url: URL) -> URL {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else { return url }
        let directory = url.deletingLastPathComponent()
        let name = url.deletingPathExtension().lastPathComponent
        let suffix = url.pathExtension.isEmpty ? "" : ".\(url.pathExtension)"
        var number = 1
        while true {
            let candidate = directory.appendingPathComponent("\(name) copy\(number == 1 ? "" : " \(number)")\(suffix)")
            if !fileManager.fileExists(atPath: candidate.path) { return candidate }
            number += 1
        }
    }
}
