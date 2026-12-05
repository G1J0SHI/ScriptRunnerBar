import SwiftUI

struct ActionButton: View {
    let action: AppAction
    let model: AppModel

    var body: some View {
        Button(action.title) { action.perform(in: model) }
            .keyboardShortcut(action.shortcut)
            .disabled(!action.isEnabled(in: model))
    }
}

/// The menu bar menus; they also make the shortcuts work.
struct AppCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            ActionButton(action: .newScript, model: model)
            ActionButton(action: .newRequest, model: model)
            ActionButton(action: .editEnvironments, model: model)
            ActionButton(action: .openToolbox, model: model)
            Divider()
            ActionButton(action: .chooseFolder, model: model)
            ActionButton(action: .revealFolder, model: model)
            Divider()
            ActionButton(action: .refresh, model: model)
        }

        CommandGroup(replacing: .saveItem) {
            ActionButton(action: .saveOutput, model: model)
        }

        CommandGroup(after: .textEditing) {
            ActionButton(action: .find, model: model)
            ActionButton(action: .findInOutput, model: model)
            ActionButton(action: .quickRun, model: model)
            ActionButton(action: .searchScripts, model: model)
            ActionButton(action: .toggleFavorite, model: model)
        }

        CommandGroup(before: .toolbar) {
            ActionButton(action: .showMyScripts, model: model)
            ActionButton(action: .showBuiltIns, model: model)
            ActionButton(action: .showRequests, model: model)
            ActionButton(action: .showHistory, model: model)
            Divider()
            ActionButton(action: .biggerText, model: model)
            ActionButton(action: .smallerText, model: model)
            ActionButton(action: .actualSizeText, model: model)
            Divider()
        }

        CommandGroup(replacing: .help) {
            Button("Set Up ScriptRunnerBar\u{2026}") { model.showOnboarding() }
        }

        CommandMenu("Run") {
            ActionButton(action: .openShell, model: model)
            Divider()
            ActionButton(action: .runAgain, model: model)
            ActionButton(action: .interrupt, model: model)
            ActionButton(action: .stopAll, model: model)
            Divider()
            ActionButton(action: .copyOutput, model: model)
            ActionButton(action: .copyOutputAsMarkdown, model: model)
            ActionButton(action: .sendOutput, model: model)
            ActionButton(action: .clearOutput, model: model)
            Divider()
            ActionButton(action: .nextTab, model: model)
            ActionButton(action: .previousTab, model: model)
            ActionButton(action: .closeTab, model: model)
            ActionButton(action: .closeFinishedTabs, model: model)
            Divider()
            ActionButton(action: .pinTab, model: model)
            ActionButton(action: .compareWithPinned, model: model)
        }
    }
}
