import Foundation
import ScriptRunnerBarCore

struct AlertContent: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let message: String
    var offersLoginItems = false
}

extension AlertContent {
    /// "Couldn\u{2019}t <action>", with the error's description underneath.
    init(couldnt action: String, error: Error) {
        self.init(title: "Couldn\u{2019}t \(action)", message: error.localizedDescription)
    }
}

struct NewScriptDraft {
    var language = ScriptLanguage.shell
    var name = ""
    var description = ""

    /// nil until the name has a letter or a digit.
    var filename: String? { ScriptCreator.filename(for: name, language: language) }
}

/// The request editor's contents; `requestID` is nil for a new request.
struct RequestDraft: Identifiable {
    let id = UUID()
    var requestID: UUID?
    var name = ""
    var command = ""

    init(command: String = "") {
        self.command = command
    }

    init(editing request: SavedRequest) {
        requestID = request.id
        name = request.name
        command = request.command
    }

    var parsed: Result<CurlCommand, CurlCommand.ParseError> {
        Result { () throws(CurlCommand.ParseError) in try CurlCommand(parsing: command) }
    }

    /// Used when the name is left empty: "GET api.github.com/users".
    var suggestedName: String {
        (try? parsed.get())?.summary ?? "Untitled Request"
    }

    /// nil until the command parses.
    var savedRequest: SavedRequest? {
        guard case .success = parsed else { return nil }
        let typedName = name.trimmingCharacters(in: .whitespaces)
        return SavedRequest(
            id: requestID ?? UUID(),
            name: typedName.isEmpty ? suggestedName : typedName,
            command: command.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    /// A file saved from a terminal, API docs or Postman: its text becomes the command.
    mutating func importCommand(from url: URL) throws {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        command = try String(contentsOf: url, encoding: .utf8)
        if name.isEmpty { name = url.deletingPathExtension().lastPathComponent }
    }
}

/// A script open in the in-app editor (or viewer, for a built-in).
struct ScriptEditorDraft: Identifiable {
    let script: Script
    let source: Script.Source
    var id: Script.ID { script.id }
}

/// A run waiting on its script's `@confirm` question.
struct PendingRun: Identifiable {
    let id = UUID()
    let script: Script
    let arguments: String
}
