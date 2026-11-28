import Foundation

/// A script's text, for viewing or editing inside the app.
extension Script {
    public struct Source: Equatable, Sendable {
        public let text: String
        /// When the file was last changed, to notice edits made elsewhere. nil for a built-in.
        public let modifiedAt: Date?
    }

    public enum SourceError: LocalizedError, Equatable {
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

    /// Your own scripts can be edited; a built-in is shown read-only.
    public var canEditSource: Bool { isUserFile }

    /// Nil for a saved request, which has its own editor.
    public func loadSource() throws -> Source {
        if let contents = builtIn?.contents { return Source(text: contents, modifiedAt: nil) }
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else { throw SourceError.notText }
        return Source(text: text, modifiedAt: try modificationDate())
    }

    /// Writes `text`, keeping the file's permissions (an atomic write would
    /// reset them, and the script would stop being executable). Refuses if the
    /// file changed since `loadedAt`, unless told to overwrite.
    /// Returns the new modification date.
    @discardableResult
    public func saveSource(_ text: String, loadedAt: Date?, overwritingChanges: Bool = false) throws -> Date? {
        guard canEditSource else { throw SourceError.readOnly }
        if !overwritingChanges, try modificationDate() != loadedAt { throw SourceError.changedOnDisk }
        let permissions = (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int) ?? 0o755
        try text.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
        return try modificationDate()
    }

    private func modificationDate() throws -> Date? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
    }
}
