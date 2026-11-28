import Foundation
import ScriptRunnerBarCore

/// Saved curl requests: the editor, pasting, and the list's request actions.
/// Storage lives in `RequestLibrary`, whose changes reload the script list.
extension AppModel {
    /// The clipboard's text, if it's a curl command that parses.
    private var copiedCurlCommand: String? { Self.curlCommand(in: SystemActions.clipboardText()) }

    /// The text, trimmed, if it's a curl command that parses.
    static func curlCommand(in text: String?) -> String? {
        guard let text, (try? CurlCommand(parsing: text)) != nil else { return nil }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Opens an empty editor, or one filled in from a copied curl command.
    func promptForNewRequest() {
        openRequestEditor(RequestDraft(command: copiedCurlCommand ?? ""))
    }

    /// ⌘V on the list: a copied curl command opens straight in the editor.
    func pasteRequest() {
        guard let command = copiedCurlCommand else {
            SystemActions.beep()
            return
        }
        openRequestEditor(RequestDraft(command: command))
    }

    func editRequest(_ script: Script) {
        guard let request = script.request else { return }
        openRequestEditor(RequestDraft(editing: request))
    }

    /// Saves and selects the request; `run` sends it straight away.
    func saveRequest(_ draft: RequestDraft, andRun run: Bool) {
        guard let request = draft.savedRequest else {
            SystemActions.beep()
            return
        }
        requestDraft = nil
        requestLibrary.save(request)
        selection = request.scriptID
        if run, let script = script(id: request.scriptID), !isRunning(script) { toggleRun(script) }
    }

    func duplicateRequest(_ script: Script) {
        guard let request = script.request, let copy = requestLibrary.duplicate(id: request.id) else { return }
        selection = copy.scriptID
    }

    func copyCurlCommand(of script: Script) {
        guard let request = script.request else { return }
        SystemActions.copyToClipboard(request.command)
    }

    /// On the Requests tab, so the saved request is in view afterwards.
    func openRequestEditor(_ draft: RequestDraft) {
        scriptTab = .requests
        requestDraft = draft
        if !isMainWindowOpen { SystemActions.showMainWindow() }
    }
}
