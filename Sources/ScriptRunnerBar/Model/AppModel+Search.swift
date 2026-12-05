import Foundation
import ScriptRunnerBarCore

/// Search across scripts, the external editor and traced runs.
extension AppModel {
    func beginSearchingScripts(seed: String = "") {
        searchSeed = seed
        isSearchingScripts = true
        if !isMainWindowOpen { SystemActions.showMainWindow() }
    }

    /// Opens a search result in the script editor, scrolled to its line.
    func openMatch(_ match: SearchMatch) {
        let url = URL(fileURLWithPath: match.path)
        let script = scripts.first { $0.url.resolvingSymlinksInPath() == url.resolvingSymlinksInPath() } ?? Script.file(at: url)
        do {
            isSearchingScripts = false
            try editors.open(ScriptEditorDraft(script: script, source: script.loadSource(), line: match.line), model: self)
        } catch {
            alert = AlertContent(couldnt: "open \(url.lastPathComponent)", error: error)
        }
    }

    func openInExternalEditor(path: String, line: Int?) {
        let command = AppSettings.externalEditor.command(path: path, line: line)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command[0])
        process.arguments = Array(command.dropFirst())
        do {
            try process.run()
        } catch {
            alert = AlertContent(couldnt: "open the file in \(AppSettings.externalEditor.displayName)", error: error)
        }
    }

    func runWithTrace(_ script: Script) {
        requestRun(script, arguments: arguments(for: script), trace: true)
    }
}
