import Foundation
import ScriptRunnerBarCore

/// The Shell sheet: run a typed command in a folder, and keep it as a script if it turns out to be useful.
extension AppModel {
    private var shellCache: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("ScriptRunnerBar/Shell", isDirectory: true)
    }

    var shellHistory: [String] { preferences.shellHistory }
    var shellFolder: URL { preferences.shellFolder }

    func runShell(_ command: String, in folder: URL) {
        do {
            let script = try ShellSession.script(running: command, in: folder, cache: shellCache)
            preferences.shellHistory = ShellSession.adding(command, to: preferences.shellHistory)
            preferences.shellFolder = folder
            isShellOpen = false
            requestRun(script, arguments: "")
        } catch {
            alert = AlertContent(couldnt: "run that", error: error)
        }
    }

    /// For commands that need a real terminal: `htop`, `vim`, `ssh host`.
    func runShellInTerminal(_ command: String, in folder: URL) {
        do {
            let script = try ShellSession.script(running: command, in: folder, cache: shellCache)
            preferences.shellHistory = ShellSession.adding(command, to: preferences.shellHistory)
            preferences.shellFolder = folder
            isShellOpen = false
            runInTerminal(script, typed: "")
        } catch {
            alert = AlertContent(couldnt: "run that", error: error)
        }
    }

    func saveShellCommand(_ command: String, in folder: URL, named name: String) {
        do {
            guard let zsh = ScriptLanguage(name: "zsh") else { return }
            let body = ShellSession.savedBody(for: command, in: folder)
            let url = try ScriptCreator.createScript(named: name, language: zsh, in: scriptsDirectory, body: body)
            reloadScripts()
            isShellOpen = false
            alert = AlertContent(title: "Saved as a script", message: url.lastPathComponent)
        } catch {
            alert = AlertContent(couldnt: "save the script", error: error)
        }
    }
}
