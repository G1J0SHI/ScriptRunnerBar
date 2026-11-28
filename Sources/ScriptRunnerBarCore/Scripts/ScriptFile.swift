import Foundation

/// Writing a script to disk, ready to run: its folder made, the bits set.
enum ScriptFile {
    static func write(_ contents: String, to url: URL, permissions: Int) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        try fileManager.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
    }
}
