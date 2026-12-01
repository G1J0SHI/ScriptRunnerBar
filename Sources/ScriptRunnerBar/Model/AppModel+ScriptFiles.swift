import Foundation
import ScriptRunnerBarCore

/// Creating, editing, duplicating and trashing the scripts in the folder.
extension AppModel {
    /// Keeps the language from last time: people tend to create several in a row.
    func promptForNewScript() {
        newScript.name = ""
        newScript.description = ""
        isNamingScript = true
    }

    var newScriptFileExists: Bool {
        guard let filename = newScript.filename else { return false }
        return FileManager.default.fileExists(atPath: scriptsDirectory.appendingPathComponent(filename).path)
    }

    var canCreateScript: Bool { newScript.filename != nil && !newScriptFileExists }

    func createScript() {
        guard canCreateScript else { return }
        isNamingScript = false
        do {
            let url = try ScriptCreator.createScript(
                named: newScript.name,
                description: newScript.description,
                language: newScript.language,
                in: scriptsDirectory
            )
            showNewScript(at: url)
        } catch {
            alert = AlertContent(couldnt: "create the script", error: error)
        }
    }

    func canDelete(_ script: Script) -> Bool { !script.isBuiltIn && !isRunning(script) }

    func requestDelete(_ script: Script) {
        if canDelete(script) { scriptPendingDeletion = script }
    }

    func confirmDelete(_ script: Script) {
        scriptPendingDeletion = nil
        do {
            if let request = script.request {
                forget(script)
                requestLibrary.remove(id: request.id)
                return
            }
            try script.moveToTrash()
            forget(script)
            reloadScripts()
        } catch {
            alert = AlertContent(couldnt: "move \(script.filename) to the Trash", error: error)
        }
    }

    func revealScriptsFolder() { SystemActions.open(scriptsDirectory) }

    func edit(_ script: Script) {
        if script.isRequest { return editRequest(script) }
        do {
            scriptEditor = try ScriptEditorDraft(script: script, source: script.loadSource())
            if !isMainWindowOpen { SystemActions.showMainWindow() }
        } catch {
            alert = AlertContent(couldnt: "open \(script.filename)", error: error)
        }
    }

    /// Reloads first so it runs the script as saved, not the stale list entry.
    func runAfterEditing(_ script: Script) {
        reloadScripts()
        if let current = self.script(id: script.id) { toggleRun(current) }
    }

    func showNewScript(at url: URL) {
        reloadScripts()
        scriptTab = .mine
        selection = url.path
        if let script = script(id: url.path) { edit(script) }
    }

    func reveal(_ script: Script) { SystemActions.reveal(script.url) }
    func copyPath(of script: Script) { SystemActions.copyToClipboard(script.url.path) }
}
