import SwiftUI

/// Every action with a shortcut, defined once, so the menus, toolbar and
/// tooltips can't disagree on titles, keys or enabled states.
enum AppAction: CaseIterable {
    case showMyScripts, showBuiltIns, newScript, openToolbox, chooseFolder, revealFolder, refresh, find, toggleFavorite, stopAll
    case runAgain, copyOutput, saveOutput, clearOutput, nextTab, previousTab, closeTab, closeFinishedTabs

    var title: String {
        switch self {
        case .showMyScripts: "Show My Scripts"
        case .showBuiltIns: "Show Built-in Scripts"
        case .newScript: "New Script\u{2026}"
        case .openToolbox: "Built-in Scripts\u{2026}"
        case .chooseFolder: "Choose Scripts Folder\u{2026}"
        case .revealFolder: "Show Scripts Folder in Finder"
        case .refresh: "Refresh"
        case .find: "Filter Scripts"
        case .toggleFavorite: "Add to or Remove from Favorites"
        case .stopAll: "Stop All Running Scripts"
        case .runAgain: "Run Again"
        case .copyOutput: "Copy Tab Output"
        case .saveOutput: "Save Tab Output\u{2026}"
        case .clearOutput: "Clear Tab Output"
        case .nextTab: "Show Next Tab"
        case .previousTab: "Show Previous Tab"
        case .closeTab: "Close Tab"
        case .closeFinishedTabs: "Close Finished Tabs"
        }
    }

    private var key: KeyEquivalent {
        switch self {
        case .showMyScripts: "1"
        case .showBuiltIns: "2"
        case .newScript, .openToolbox: "n"
        case .find: "f"
        case .chooseFolder: "o"
        case .revealFolder, .refresh, .runAgain: "r"
        case .toggleFavorite: "d"
        case .stopAll: "."
        case .copyOutput: "c"
        case .saveOutput: "s"
        case .clearOutput: "k"
        case .nextTab: "]"
        case .previousTab: "["
        case .closeTab, .closeFinishedTabs: "w"
        }
    }

    private var modifiers: EventModifiers {
        switch self {
        case .showMyScripts, .showBuiltIns, .newScript, .refresh, .find, .toggleFavorite, .stopAll, .saveOutput, .clearOutput: .command
        case .openToolbox, .chooseFolder, .revealFolder, .copyOutput, .nextTab, .previousTab, .closeTab:
            [.command, .shift]
        case .runAgain: [.command, .option]
        case .closeFinishedTabs: [.command, .option, .shift]
        }
    }

    var shortcut: KeyboardShortcut {
        KeyboardShortcut(key, modifiers: modifiers)
    }

    /// e.g. "Refresh (\u{2318}R)", modifiers in Apple's canonical order.
    var tooltip: String {
        let symbols: [(EventModifiers, String)] = [
            (.control, "\u{2303}"), (.option, "\u{2325}"), (.shift, "\u{21E7}"), (.command, "\u{2318}"),
        ]
        let shortcutText = symbols.filter { modifiers.contains($0.0) }.map(\.1).joined()
            + String(key.character).uppercased()
        let name = title.hasSuffix("\u{2026}") ? String(title.dropLast()) : title
        return "\(name) (\(shortcutText))"
    }

    @MainActor
    func isEnabled(in model: AppModel) -> Bool {
        switch self {
        case .stopAll: model.hasRunningScripts
        case .runAgain: model.canRunSelectedTabAgain
        case .copyOutput, .saveOutput, .clearOutput, .closeTab: model.selectedTab != nil
        case .nextTab, .previousTab: model.tabs.count > 1
        case .closeFinishedTabs: model.hasFinishedTabs
        case .toggleFavorite: model.isMainWindowOpen && model.selectedScript != nil
        case .showMyScripts, .showBuiltIns, .newScript, .openToolbox, .chooseFolder, .find: model.isMainWindowOpen
        case .revealFolder, .refresh: true
        }
    }

    @MainActor
    func perform(in model: AppModel) {
        switch self {
        case .showMyScripts: model.scriptTab = .mine
        case .showBuiltIns: model.scriptTab = .builtIn
        case .newScript: model.promptForNewScript()
        case .openToolbox: model.browseToolbox()
        case .chooseFolder: model.isChoosingFolder = true
        case .revealFolder: model.revealScriptsFolder()
        case .refresh: model.refresh()
        case .find: model.focusSearch()
        case .toggleFavorite: model.toggleFavoriteForSelection()
        case .stopAll: model.stopAll()
        case .runAgain: model.runSelectedTabAgain()
        case .copyOutput: model.copySelectedTabOutput()
        case .saveOutput: model.saveSelectedTabOutput()
        case .clearOutput: model.clearSelectedTabOutput()
        case .nextTab: model.selectNextTab()
        case .previousTab: model.selectPreviousTab()
        case .closeTab: model.closeSelectedTab()
        case .closeFinishedTabs: model.closeFinishedTabs()
        }
    }
}
