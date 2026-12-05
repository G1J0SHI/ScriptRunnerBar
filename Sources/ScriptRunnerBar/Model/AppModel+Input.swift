import Foundation
import ScriptRunnerBarCore

/// Files and text handed to a script from outside: another run's output, a drop on its row, or another app's Services menu.
extension AppModel {
    /// Runs `script` in a new tab: text arrives on standard input, files as its arguments. A built-in is added to the list first.
    func run(_ script: Script, with input: ScriptInput) {
        if let tool = script.builtIn, !isShown(tool) { showBuiltIns(shownBuiltIns.union([tool.id])) }
        guard let target = self.script(id: script.id) else { return }
        guard !isRunning(target) else {
            alert = AlertContent(title: "\(target.displayName) is already running", message: "Wait for it to finish, or stop it, then try again.")
            return
        }
        switch input {
        case .text(let piped):
            requestRun(target, arguments: arguments(for: target), piped: piped)
        case .files(let urls):
            guard let line = DroppedFiles.commandLine(for: target, typed: arguments(for: target), paths: urls.map(\.path)) else {
                alert = AlertContent(
                    title: "\(target.displayName) doesn\u{2019}t take files",
                    message: "Its form has no file, folder or text field to put \(input.noun) in."
                )
                return
            }
            requestRun(target, arguments: line)
        }
    }
}
