import Foundation

public extension Script {
    struct Source: Equatable, Sendable {
        public let text: String
        public let modifiedAt: Date?
    }

    enum SourceError: LocalizedError, Equatable {
        case notText
        case readOnly
        case changedOnDisk

        public var errorDescription: String? {
            switch self {
            case .notText: "This file isn\u{2019}t UTF-8 text, so it can\u{2019}t be shown here."
            case .readOnly: "Built-in scripts can\u{2019}t be changed. Copy it to your scripts folder to edit a version of your own."
            case .changedOnDisk: "The file was changed outside ScriptRunnerBar after you opened it."
            }
        }
    }

    var canEditSource: Bool { isUserFile }

    /// Any text file as an editable script, for the helper files a script sources.
    static func file(at url: URL) -> Script {
        Script(url: url, metadata: .empty, shebang: nil, group: nil, isExecutable: FileManager.default.isExecutableFile(atPath: url.path))
    }

    func loadSource() throws -> Source {
        if let contents = builtIn?.contents { return Source(text: contents, modifiedAt: nil) }
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else { throw SourceError.notText }
        return try Source(text: text, modifiedAt: modificationDate())
    }

    /// Keeps the file's permissions (an atomic write resets them, making the script
    /// non-executable). Refuses if it changed since `loadedAt`, unless told to overwrite.
    @discardableResult
    func saveSource(_ text: String, loadedAt: Date?, overwritingChanges: Bool = false) throws -> Date? {
        guard canEditSource else { throw SourceError.readOnly }
        if !overwritingChanges, try modificationDate() != loadedAt { throw SourceError.changedOnDisk }
        let permissions = try (FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int) ?? 0o755
        try text.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
        return try modificationDate()
    }

    private func modificationDate() throws -> Date? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
    }
}
