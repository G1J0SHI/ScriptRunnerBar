import Foundation
import ScriptRunnerBarCore

extension AppModel {
    func browseToolbox() {
        isBrowsingToolbox = true
        if !isMainWindowOpen { SystemActions.showMainWindow() }
    }

    func isShown(_ tool: ToolboxScript) -> Bool { shownBuiltIns.contains(tool.id) }

    var newBuiltIns: Set<ToolboxScript.ID> {
        hasCompletedOnboarding ? Toolbox.newScripts(since: preferences.seenBuiltInVersion) : []
    }

    func markBuiltInsSeen() {
        preferences.seenBuiltInVersion = Toolbox.latestAdditionVersion
    }

    /// A running built-in stays listed, so it can still be stopped.
    func isRunning(_ tool: ToolboxScript) -> Bool { runningIDs.contains(tool.scriptID) }
}
