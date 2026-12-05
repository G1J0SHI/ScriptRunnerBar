import Foundation

public enum BundleError: LocalizedError, Equatable {
    case notABundle
    case newerVersion(Int)
    case unsafePath(String)
    case tooLarge(String)

    public var errorDescription: String? {
        switch self {
        case .notABundle: "That isn\u{2019}t a ScriptRunnerBar bundle."
        case .newerVersion(let version): "This bundle is version \(version); update ScriptRunnerBar to read it."
        case .unsafePath(let path): "The bundle contains a path that isn\u{2019}t allowed (\(path)), so nothing was imported."
        case .tooLarge(let why): "The bundle is too large: \(why)."
        }
    }
}

/// Scripts and the helper files they source, in one readable JSON file you can send to someone.
/// A bundle from someone else is untrusted: every path is checked before anything is written.
public struct ScriptBundle: Codable, Equatable, Sendable {
    public struct File: Codable, Equatable, Sendable {
        public var path: String
        public var executable: Bool
        public var text: String?
        public var base64: String?

        var data: Data { text.map { Data($0.utf8) } ?? base64.flatMap { Data(base64Encoded: $0) } ?? Data() }
    }

    public struct SecretWarning: Equatable, Sendable {
        public let path: String
        public let line: Int
    }

    static let formatName = "scriptrunnerbar-bundle"
    static let currentVersion = 1
    static let maxFiles = 5000
    static let maxFileBytes = 1_000_000
    static let maxTotalBytes = 50_000_000

    public var format = formatName
    public var version = currentVersion
    public var files: [File]

    // MARK: - Making one

    public struct Export: Sendable {
        public var bundle: ScriptBundle
        public var warnings: [SecretWarning]
        public var skipped: [String]
    }

    private static let skippedFolders: Set<String> = [".git", ".build", "node_modules", ".Trash", ".venv", "__pycache__"]

    private enum Entry {
        case ignore
        case skip(String)
        case file(File, size: Int)
    }

    public static func export(from directory: URL, onlyUnder folders: [String] = []) throws -> Export {
        let root = directory.resolvingSymlinksInPath()
        var files: [File] = [], warnings: [SecretWarning] = [], skipped: [String] = [], total = 0
        // Relative paths straight from the enumerator: a scripts folder that is itself a link (into Dropbox, say)
        // would otherwise come back with a different prefix than the one we know it by.
        guard let walker = FileManager.default.enumerator(atPath: root.path) else {
            return Export(bundle: ScriptBundle(files: []), warnings: [], skipped: [])
        }

        while let relative = walker.nextObject() as? String {
            let attributes = walker.fileAttributes ?? [:]
            if attributes[.type] as? FileAttributeType == .typeDirectory {
                if skippedFolders.contains((relative as NSString).lastPathComponent) { walker.skipDescendants() }
                continue
            }
            guard folders.isEmpty || folders.contains(where: { relative.hasPrefix($0 + "/") || relative == $0 }) else { continue }
            switch entry(relative, root: root, attributes: attributes) {
            case .ignore:
                continue
            case .skip(let reason):
                skipped.append(reason)
            case .file(let file, let size):
                total += size
                guard files.count < maxFiles, total <= maxTotalBytes else {
                    throw BundleError.tooLarge("more than \(maxFiles) files or \(maxTotalBytes / 1_000_000) MB")
                }
                files.append(file)
                warnings += secretLines(in: file.text ?? "").map { SecretWarning(path: relative, line: $0) }
            }
        }
        files.sort { $0.path < $1.path }
        return Export(bundle: ScriptBundle(files: files), warnings: warnings, skipped: skipped)
    }

    /// What to do with one file in the folder: leave it out (and say why), or pack it.
    private static func entry(_ relative: String, root: URL, attributes: [FileAttributeKey: Any]) -> Entry {
        let type = attributes[.type] as? FileAttributeType
        guard type != .typeSymbolicLink else { return .skip("\(relative) (a link)") }
        guard type == .typeRegular, (relative as NSString).lastPathComponent != ".DS_Store" else { return .ignore }
        let size = attributes[.size] as? Int ?? 0
        guard size <= maxFileBytes else { return .skip("\(relative) (over 1 MB)") }
        guard let data = FileManager.default.contents(atPath: root.appendingPathComponent(relative).path) else {
            return .skip("\(relative) (unreadable)")
        }
        let executable = ((attributes[.posixPermissions] as? Int) ?? 0) & 0o111 != 0
        if let text = String(data: data, encoding: .utf8) {
            return .file(File(path: relative, executable: executable, text: text, base64: nil), size: size)
        }
        return .file(File(path: relative, executable: executable, text: nil, base64: data.base64EncodedString()), size: size)
    }

    /// Line numbers that look like a credential: a known token shape, a private key, or a name like `API_KEY="…"`.
    static func secretLines(in text: String) -> [Int] {
        let patterns = [
            #"(?i)(api[_-]?key|secret|token|passwd|password|private[_-]?key)[A-Za-z0-9_]*\s*[=:]\s*["'][A-Za-z0-9_\-+/=.]{12,}["']"#,
            #"ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16}|xox[baprs]-[A-Za-z0-9-]{10,}|sk-[A-Za-z0-9]{20,}"#,
            #"-----BEGIN [A-Z ]*PRIVATE KEY-----"#,
        ].compactMap { try? NSRegularExpression(pattern: $0) }
        return text.components(separatedBy: "\n").enumerated().compactMap { index, line in
            let range = NSRange(line.startIndex..., in: line)
            return patterns.contains { $0.firstMatch(in: line, range: range) != nil } ? index + 1 : nil
        }
    }

    // MARK: - Reading and writing the file

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> ScriptBundle {
        guard let bundle = try? JSONDecoder().decode(ScriptBundle.self, from: data), bundle.format == formatName else { throw BundleError.notABundle }
        guard bundle.version <= currentVersion else { throw BundleError.newerVersion(bundle.version) }
        guard bundle.files.count <= maxFiles, bundle.files.reduce(0, { $0 + $1.data.count }) <= maxTotalBytes else {
            throw BundleError.tooLarge("more than \(maxFiles) files or \(maxTotalBytes / 1_000_000) MB")
        }
        for file in bundle.files where !isSafe(file.path) { throw BundleError.unsafePath(file.path) }
        return bundle
    }

    /// Relative, no `..`, no empty parts, nothing that starts a path elsewhere.
    static func isSafe(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.hasPrefix("~"), !path.contains("\\"), !path.contains("\0") else { return false }
        return path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    // MARK: - Installing

    public enum Conflicts: Sendable {
        case skip
        case overwrite
    }

    public struct Report: Equatable, Sendable {
        public var added: [String] = []
        public var replaced: [String] = []
        public var unchanged: [String] = []
        public var skipped: [String] = []
    }

    /// `dryRun` reports what would happen and writes nothing. Every path is checked before the first file is written,
    /// so a bundle with one bad path adds nothing at all.
    @discardableResult
    public func install(into directory: URL, conflicts: Conflicts = .skip, dryRun: Bool = false) throws -> Report {
        let manager = FileManager.default
        let root = directory.resolvingSymlinksInPath()
        var report = Report()
        var writes: [(file: File, destination: URL, parent: URL)] = []
        for file in files {
            guard Self.isSafe(file.path) else { throw BundleError.unsafePath(file.path) }
            let destination = root.appendingPathComponent(file.path)
            let parent = destination.deletingLastPathComponent().resolvingSymlinksInPath()
            guard parent.path == root.path || parent.path.hasPrefix(root.path + "/") else { throw BundleError.unsafePath(file.path) }
            let values = try? destination.resourceValues(forKeys: [.isSymbolicLinkKey])
            guard values?.isSymbolicLink != true else { report.skipped.append(file.path); continue }

            if manager.fileExists(atPath: destination.path) {
                if (try? Data(contentsOf: destination)) == file.data { report.unchanged.append(file.path); continue }
                guard conflicts == .overwrite else { report.skipped.append(file.path); continue }
                report.replaced.append(file.path)
            } else {
                report.added.append(file.path)
            }
            writes.append((file, destination, parent))
        }
        guard !dryRun else { return report }
        for (file, destination, parent) in writes {
            try manager.createDirectory(at: parent, withIntermediateDirectories: true)
            try file.data.write(to: destination, options: .atomic)
            // Only ever 755 or 644: a bundle can't ask for anything stronger.
            try manager.setAttributes([.posixPermissions: file.executable ? 0o755 : 0o644], ofItemAtPath: destination.path)
        }
        return report
    }
}
