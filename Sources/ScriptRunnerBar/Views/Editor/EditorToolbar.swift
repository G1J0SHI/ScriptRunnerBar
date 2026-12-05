import ScriptRunnerBarCore
import SwiftUI

/// What the editor's toolbar can ask its view to do. Closures, so the toolbar knows nothing about how the editor
/// keeps its text, its checks or its windows.
struct EditorToolbarActions {
    var goToLine: () -> Void
    var save: () -> Void
    var run: () -> Void
    var check: () -> Void
    var revert: () -> Void
    var editHeader: () -> Void
    var showHistory: () -> Void
    var openExternally: () -> Void
    var copySource: () -> Void
    var focusEditor: () -> Void
}

/// The editor window's native toolbar: the title and path sit in it (set by the view with `navigationTitle`), the edited
/// dot is the window's own, and everything else the old header and footer held is here or in the More menu.
struct EditorToolbar: ToolbarContent {
    let isReadOnly: Bool
    let isDirty: Bool
    let isRunning: Bool
    let hasArgumentForm: Bool
    let report: SyntaxReport?
    let isChecking: Bool
    let externalEditorName: String
    @Binding var runArguments: String
    @Binding var showMinimap: Bool
    let actions: EditorToolbarActions

    var body: some ToolbarContent {
        ToolbarItem(id: "goToLine", placement: .navigation) {
            Button(action: actions.goToLine) { Label("Go to Line", systemImage: "arrow.down.to.line") }
                .keyboardShortcut("l", modifiers: .command)
                .help("Go to a line (\u{2318}L)")
        }

        if isReadOnly {
            ToolbarItem(id: "copySource", placement: .primaryAction) {
                Button(action: actions.copySource) { Label("Copy Source", systemImage: "doc.on.doc") }
                    .help("Copy the script's source")
            }
        } else {
            ToolbarItem(id: "status", placement: .status) {
                CheckStatus(report: report, isChecking: isChecking)
            }
            .sharedBackgroundVisibility(.hidden)
            if !hasArgumentForm {
                ToolbarItem(id: "arguments", placement: .primaryAction) {
                    TextField("Arguments", text: $runArguments)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 200)
                        .onSubmit {
                            actions.run()
                            actions.focusEditor()
                        }
                        .accessibilityLabel("Arguments for the run")
                        .help("Arguments for the run")
                }
            }
            ToolbarItem(id: "save", placement: .primaryAction) {
                Button(action: actions.save) { Label("Save", systemImage: "square.and.arrow.down") }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!isDirty)
                    .help("Save (\u{2318}S)")
            }
            ToolbarItem(id: "run", placement: .primaryAction) {
                Button(action: actions.run) { Label("Run", systemImage: "play.fill") }
                    .keyboardShortcut("r", modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(isRunning)
                    .help("Save, then run with the output below (\u{2318}R)")
            }
        }

        ToolbarItem(id: "more", placement: .primaryAction) {
            Menu {
                moreMenu
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .menuIndicator(.hidden)
            .help("More actions")
        }
    }

    @ViewBuilder private var moreMenu: some View {
        if !isReadOnly {
            Button("Revert Changes", systemImage: "arrow.uturn.backward", action: actions.revert)
                .disabled(!isDirty)
            Button("Edit Header\u{2026}", systemImage: "list.bullet.rectangle", action: actions.editHeader)
            Button("Version History\u{2026}", systemImage: "clock.arrow.circlepath", action: actions.showHistory)
            Button("Check Syntax", systemImage: "checkmark.seal", action: actions.check)
                .disabled(isChecking)
            Button("Open in \(externalEditorName)\u{2026}", systemImage: "arrow.up.forward.app", action: actions.openExternally)
            Divider()
        }
        Button("Bigger Text", systemImage: "textformat.size.larger") { AppSettings.adjustFontSize(by: 1) }
        Button("Smaller Text", systemImage: "textformat.size.smaller") { AppSettings.adjustFontSize(by: -1) }
        Toggle(isOn: $showMinimap) { Label("Show Minimap", systemImage: "sidebar.right") }
    }
}
