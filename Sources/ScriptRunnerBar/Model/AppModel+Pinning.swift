import ScriptRunnerBarCore

/// Keeping one run's output as a baseline, to see what a later run changed: HTTP timing before and after a fix,
/// a disk report before and after a clean-up. One at a time, so there is never a question of which is "the" baseline.
extension AppModel {
    var hasFinishedTabs: Bool { tabs.contains { $0.isFinished && $0.id != pinnedTabID } }

    var pinnedTab: OutputTab? { tabs.first { $0.id == pinnedTabID } }

    func isPinned(_ tab: OutputTab) -> Bool { tab.id == pinnedTabID }

    /// Only a finished run: until then its output is still changing, so there's nothing fixed to keep.
    func canPin(_ tab: OutputTab) -> Bool { tab.isFinished || isPinned(tab) }

    var canPinSelectedTab: Bool { selectedTab.map(canPin) ?? false }

    func togglePin(_ tab: OutputTab) {
        if isPinned(tab) {
            pinnedTabID = nil
        } else if tab.isFinished {
            endRepeating(tab)
            pinnedTabID = tab.id
        } else {
            SystemActions.beep()
        }
    }

    func togglePinSelectedTab() {
        if let tab = selectedTab { togglePin(tab) }
    }

    var comparison: (pinned: OutputTab, current: OutputTab)? {
        guard let pinned = pinnedTab, let current = selectedTab, current.id != pinned.id, current.isFinished else { return nil }
        return (pinned, current)
    }

    var canCompareWithPinned: Bool { comparison != nil }

    func compareWithPinned() {
        if comparison != nil { isComparingOutput = true } else { SystemActions.beep() }
    }
}
