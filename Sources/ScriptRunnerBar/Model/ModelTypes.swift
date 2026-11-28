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

/// A run waiting on its script's `@confirm` question.
struct PendingRun: Identifiable {
    let id = UUID()
    let script: Script
    let arguments: String
}
