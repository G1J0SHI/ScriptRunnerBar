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
            try editors.open(ScriptEditorDraft(script: script, source: script.loadSource()), model: self)
            if !isMainWindowOpen { SystemActions.showMainWindow() }
        } catch {
            alert = AlertContent(couldnt: "open \(script.filename)", error: error)
        }
    }

    /// Runs the script as saved and returns the tab it ran in, which the editor shows under the code. Running again
    /// reuses that tab. A script that opens a terminal window instead has no tab.
    func runForEditor(_ script: Script, arguments: String, reusing tab: OutputTab?) -> OutputTab? {
        reloadScripts()
        let current = self.script(id: script.id) ?? script
        let existing = tab.flatMap { candidate in tabs.contains { $0 === candidate } ? candidate : nil }
        let before = Set(tabs.map(\.id))
        requestRun(current, arguments: arguments, in: existing)
        return existing ?? tabs.first { !before.contains($0.id) }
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
