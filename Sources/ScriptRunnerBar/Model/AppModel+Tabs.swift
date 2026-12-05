import ScriptRunnerBarCore

/// Choosing, cycling and acting on output tabs. `close(_:)` stays with
/// `AppModel` itself, the only place allowed to change `tabs`.
extension AppModel {
    func select(_ tab: OutputTab) {
        selectedTabID = tab.id
    }

    /// Also stops a repeating tab from repeating.
    func stop(_ tab: OutputTab) {
        endRepeating(tab)
        if let run = tab.run { pressStop(run) }
    }

    func endRepeating(_ tab: OutputTab) {
        tab.repeatInterval = nil
        tab.nextRunAt = nil
    }

    /// The first press asks the script to stop; another while it cleans up kills it.
    func pressStop(_ run: ScriptRun) {
        if run.isStopping { run.kill() } else { run.stop() }
    }

    func closeSelectedTab() {
        if let tab = selectedTab { close(tab) }
    }

    func closeFinishedTabs() {
        tabs.filter { $0.isFinished && !isPinned($0) }.forEach(close)
    }

    func selectNextTab() { cycleTab(by: 1) }
    func selectPreviousTab() { cycleTab(by: -1) }

    private func cycleTab(by step: Int) {
        guard tabs.count > 1, let current = selectedTab,
              let index = tabs.firstIndex(where: { $0.id == current.id }) else { return }
        selectedTabID = tabs[(index + step + tabs.count) % tabs.count].id
    }

    func copySelectedTabOutput() {
        if let tab = selectedTab { SystemActions.copyToClipboard(tab.text) }
    }

    func copySelectedTabOutputAsMarkdown() {
        if let tab = selectedTab { SystemActions.copyToClipboard(tab.markdown) }
    }

    var canInterruptSelectedTab: Bool { selectedTab.map { !$0.isFinished && $0.run != nil } ?? false }

    func interruptSelectedTab() {
        selectedTab?.interrupt()
    }

    func clearSelectedTabOutput() {
        selectedTab?.clear()
    }

    func canRunAgain(_ tab: OutputTab) -> Bool {
        guard let script = script(id: tab.scriptID) else { return false }
        return script.isExecutable && !isRunning(script)
    }

    func runAgain(_ tab: OutputTab) {
        guard canRunAgain(tab), let script = script(id: tab.scriptID) else {
            SystemActions.beep()
            return
        }
        requestRun(script, arguments: tab.arguments, in: tab)
    }

    var canRunSelectedTabAgain: Bool { selectedTab.map(canRunAgain) ?? false }

    func runSelectedTabAgain() {
        if let tab = selectedTab { runAgain(tab) }
    }

    func saveSelectedTabOutput() {
        guard let tab = selectedTab else { return }
        do {
            try SystemActions.save(tab.text, suggestedFilename: tab.suggestedFilename)
        } catch {
            alert = AlertContent(couldnt: "save the output", error: error)
        }
    }
}
