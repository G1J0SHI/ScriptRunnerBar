import Foundation
import ScriptRunnerBarCore

/// `scriptrunnerbar://` links: parsed and checked in Core, then run, shown, edited or created here.
extension AppModel {
    func handle(_ url: URL) {
        do {
            let link = try ScriptLink.parse(url)
            let script = link.action == .new ? nil : try ScriptResolver.resolve(link, in: scripts)
            let commandLine = try script.map { try LinkArguments.commandLine(for: link, script: $0) } ?? ""
            switch linkPolicy.decide(link, script: script) {
            case .run: perform(link, script: script, commandLine: commandLine)
            case .ask: pendingLink = PendingLink(link: link, script: script, commandLine: commandLine)
            case .refuse(let error): alert = AlertContent(title: "Link not opened", message: error.localizedDescription)
            }
        } catch {
            alert = AlertContent(title: "Link not opened", message: error.localizedDescription)
        }
    }

    /// The answer to the prompt. Always Allow remembers the script, so its links run without asking from then on.
    func confirm(_ pending: PendingLink, alwaysAllow: Bool) {
        pendingLink = nil
        if alwaysAllow, let script = pending.script { linkPolicy.allow(script.id) }
        perform(pending.link, script: pending.script, commandLine: pending.commandLine)
    }

    func copyLink(for script: Script) {
        let link = ScriptResolver.link(for: script, among: scripts, arguments: arguments(for: script))
        SystemActions.copyToClipboard(link.url.absoluteString)
    }

    func forgetAllowedLinks() {
        linkPolicy = LinkPolicy(mode: linkPolicy.mode)
    }

    private func perform(_ link: ScriptLink, script: Script?, commandLine: String) {
        guard let script else {
            SystemActions.showMainWindow()
            promptForNewScript()
            return
        }
        switch link.action {
        case .run:
            guard script.isExecutable else {
                alert = AlertContent(title: "Link not opened", message: "\(script.filename) isn\u{2019}t executable. Make it executable in ScriptRunnerBar first.")
                return
            }
            if !link.background { SystemActions.showMainWindow() }
            requestRun(script, arguments: commandLine)
        case .show:
            SystemActions.showMainWindow()
            scriptTab = ScriptTab.sources.first { $0.contains(script) } ?? .mine
            selection = script.id
        case .edit:
            SystemActions.showMainWindow()
            edit(script)
        case .new:
            SystemActions.showMainWindow()
            promptForNewScript()
        }
    }
}
