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

    var suggestedName: String {
        (try? parsed.get())?.summary ?? "Untitled Request"
    }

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

struct ScriptEditorDraft: Identifiable {
    let script: Script
    let source: Script.Source
    var line: Int?
    var id: Script.ID { script.id }
}

/// A link waiting for a yes: what it would run, and with exactly which command line.
struct PendingLink: Identifiable {
    let id = UUID()
    let link: ScriptLink
    let script: Script?
    let commandLine: String
}

/// Text a script reads on standard input: another run's output ("Send Output To…"), or text dropped or sent to it.
struct PipedOutput {
    let text: String
    let source: String
}

/// What a script is about to be handed from outside its own arguments, while the ⌘P sheet picks the script.
enum ScriptInput {
    case text(PipedOutput)
    case files([URL])

    var noun: String {
        switch self {
        case .text: "the text"
        case .files(let urls): urls.count == 1 ? "\u{201C}\(urls[0].lastPathComponent)\u{201D}" : "\(urls.count) files"
        }
    }
}

/// A run waiting on its script's `@confirm` question.
struct PendingRun: Identifiable {
    let id = UUID()
    let script: Script
    let arguments: String
    var trace = false
    var tab: OutputTab?
    var piped: PipedOutput?
}
