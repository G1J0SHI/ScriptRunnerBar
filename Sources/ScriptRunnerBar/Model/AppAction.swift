import SwiftUI

/// Every action with a shortcut, defined once, so the menus, toolbar and
/// tooltips can't disagree on titles, keys or enabled states.
@MainActor
enum AppAction: CaseIterable {
    case showMyScripts, showBuiltIns, showRequests, showHistory, newScript, newRequest, openToolbox, chooseFolder, revealFolder, refresh, find, toggleFavorite, stopAll
    case searchScripts, openShell, quickRun, pinTab, compareWithPinned
    case runAgain, copyOutput, saveOutput, clearOutput, nextTab, previousTab, closeTab, closeFinishedTabs
    case findInOutput, biggerText, smallerText, actualSizeText, editEnvironments, interrupt, copyOutputAsMarkdown, sendOutput

    var title: String {
        switch self {
        case .showMyScripts: "Show My Scripts"
        case .showBuiltIns: "Show Built-in Scripts"
        case .showRequests: "Show Requests"
        case .showHistory: "Show History"
        case .newScript: "New Script\u{2026}"
        case .newRequest: "New Request from cURL\u{2026}"
        case .openToolbox: "Built-in Scripts\u{2026}"
        case .chooseFolder: "Choose Scripts Folder\u{2026}"
        case .revealFolder: "Show Scripts Folder in Finder"
        case .refresh: "Refresh"
        case .find: "Filter Scripts"
        case .toggleFavorite: "Add to or Remove from Favorites"
        case .stopAll: "Stop All Running Scripts"
        case .searchScripts: "Search All Scripts\u{2026}"
        case .openShell: "Shell\u{2026}"
        case .quickRun: "Quick Run\u{2026}"
        case .pinTab: "Pin or Unpin Output"
        case .compareWithPinned: "Compare with Pinned Output\u{2026}"
        case .runAgain: "Run Again"
        case .copyOutput: "Copy Tab Output"
        case .saveOutput: "Save Tab Output\u{2026}"
        case .clearOutput: "Clear Tab Output"
        case .nextTab: "Show Next Tab"
        case .previousTab: "Show Previous Tab"
        case .closeTab: "Close Tab"
        case .closeFinishedTabs: "Close Finished Tabs"
        case .findInOutput: "Find in Output"
        case .biggerText: "Bigger Output Text"
        case .smallerText: "Smaller Output Text"
        case .actualSizeText: "Default Output Text Size"
        case .editEnvironments: "Edit Request Environments\u{2026}"
        case .interrupt: "Interrupt Run"
        case .copyOutputAsMarkdown: "Copy Tab Output as Markdown"
        case .sendOutput: "Send Tab Output To\u{2026}"
        }
    }

    private var key: KeyEquivalent {
        switch self {
        case .showMyScripts: "1"
        case .showBuiltIns: "2"
        case .showRequests: "3"
        case .showHistory: "4"
        case .newScript, .newRequest, .openToolbox: "n"
        case .find, .findInOutput, .searchScripts: "f"
        case .biggerText: "+"
        case .smallerText: "-"
        case .actualSizeText: "0"
        case .editEnvironments: "e"
        case .openShell: "t"
        case .quickRun, .pinTab, .sendOutput: "p"
        case .compareWithPinned: "d"
        case .chooseFolder: "o"
        case .revealFolder, .refresh, .runAgain: "r"
        case .toggleFavorite: "d"
        case .stopAll: "."
        case .copyOutput, .copyOutputAsMarkdown, .interrupt: "c"
        case .saveOutput: "s"
        case .clearOutput: "k"
        case .nextTab: "]"
        case .previousTab: "["
        case .closeTab, .closeFinishedTabs: "w"
        }
    }

    private var modifiers: EventModifiers {
        switch self {
        case .showMyScripts, .showBuiltIns, .showRequests, .showHistory, .newScript, .refresh, .find, .toggleFavorite, .stopAll, .saveOutput, .clearOutput,
             .biggerText, .smallerText, .actualSizeText, .quickRun: .command
        case .openToolbox, .chooseFolder, .revealFolder, .copyOutput, .nextTab, .previousTab, .closeTab, .searchScripts, .pinTab,
             .compareWithPinned:
            [.command, .shift]
        case .runAgain, .newRequest, .findInOutput, .editEnvironments, .copyOutputAsMarkdown, .openShell, .sendOutput: [.command, .option]
        case .interrupt: .control
        case .closeFinishedTabs: [.command, .option, .shift]
        }
    }

    var shortcut: KeyboardShortcut {
        KeyboardShortcut(key, modifiers: modifiers)
    }

    var tooltip: String {
        let symbols: [(EventModifiers, String)] = [
            (.control, "\u{2303}"), (.option, "\u{2325}"), (.shift, "\u{21E7}"), (.command, "\u{2318}"),
        ]
        let shortcutText = symbols.filter { modifiers.contains($0.0) }.map(\.1).joined()
            + String(key.character).uppercased()
        let name = title.hasSuffix("\u{2026}") ? String(title.dropLast()) : title
        return "\(name) (\(shortcutText))"
    }

    func isEnabled(in model: AppModel) -> Bool {
        switch self {
        case .stopAll: model.hasRunningScripts
        case .runAgain: model.canRunSelectedTabAgain
        case .copyOutput, .copyOutputAsMarkdown, .clearOutput, .closeTab: model.selectedTab != nil
        case .interrupt: model.canInterruptSelectedTab
        case .sendOutput: model.isMainWindowOpen && (model.selectedTab.map(model.canSendOutput) ?? false)
        case .saveOutput: model.selectedTab != nil
        case .findInOutput: model.isMainWindowOpen && model.selectedTab != nil
        case .biggerText, .smallerText, .actualSizeText, .editEnvironments: true
        case .nextTab, .previousTab: model.tabs.count > 1
        case .closeFinishedTabs: model.hasFinishedTabs
        case .toggleFavorite: model.isMainWindowOpen && model.selectedScript != nil
        case .pinTab: model.canPinSelectedTab
        case .compareWithPinned: model.canCompareWithPinned
        case .find: model.isMainWindowOpen
        case .showMyScripts, .showBuiltIns, .showRequests, .showHistory, .newScript, .newRequest, .openToolbox, .chooseFolder, .searchScripts, .openShell,
             .quickRun:
            model.isMainWindowOpen
        case .revealFolder, .refresh: true
        }
    }

    func perform(in model: AppModel) {
        switch self {
        case .showMyScripts: model.scriptTab = .mine
        case .showBuiltIns: model.scriptTab = .builtIn
        case .showRequests: model.scriptTab = .requests
        case .showHistory: model.scriptTab = .history
        case .newScript: model.promptForNewScript()
        case .newRequest: model.promptForNewRequest()
        case .openToolbox: model.browseToolbox()
        case .chooseFolder: model.isChoosingFolder = true
        case .revealFolder: model.revealScriptsFolder()
        case .refresh: model.refresh()
        case .find: model.focusSearch()
        case .toggleFavorite: model.toggleFavoriteForSelection()
        case .stopAll: model.stopAll()
        case .searchScripts: model.beginSearchingScripts()
        case .openShell: model.isShellOpen = true
        case .quickRun: model.openQuickRun()
        case .pinTab: model.togglePinSelectedTab()
        case .compareWithPinned: model.compareWithPinned()
        case .runAgain: model.runSelectedTabAgain()
        case .copyOutput: model.copySelectedTabOutput()
        case .copyOutputAsMarkdown: model.copySelectedTabOutputAsMarkdown()
        case .sendOutput: if let tab = model.selectedTab { model.beginSendingOutput(of: tab) }
        case .interrupt: model.interruptSelectedTab()
        case .saveOutput: model.saveSelectedTabOutput()
        case .clearOutput: model.clearSelectedTabOutput()
        case .nextTab: model.selectNextTab()
        case .previousTab: model.selectPreviousTab()
        case .closeTab: model.closeSelectedTab()
        case .closeFinishedTabs: model.closeFinishedTabs()
        case .findInOutput: NotificationCenter.default.post(name: .findInOutput, object: nil)
        case .biggerText: AppSettings.adjustFontSize(by: 1)
        case .smallerText: AppSettings.adjustFontSize(by: -1)
        case .actualSizeText: AppSettings.adjustFontSize(by: nil)
        case .editEnvironments: model.editEnvironments()
        }
    }
}
