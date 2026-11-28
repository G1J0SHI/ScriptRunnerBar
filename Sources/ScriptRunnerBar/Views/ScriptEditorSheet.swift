import ScriptRunnerBarCore
import SwiftUI

/// A script's source: editable for your own scripts, read-only for built-ins.
struct ScriptEditorSheet: View {
    private enum AfterSaving { case stay, close, run }

    let script: Script
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppSettings.fontSizeKey) private var fontSize = AppSettings.defaultFontSize

    @State private var text: String
    /// What's on disk as far as this sheet knows; "unsaved" means different from this.
    @State private var savedText: String
    @State private var loadedAt: Date?
    @State private var saveError: String?
    @State private var isAskingToOverwrite = false
    @State private var isAskingToDiscard = false
    /// What to do once an overwrite is confirmed.
    @State private var pendingAfterSaving = AfterSaving.stay

    init(draft: ScriptEditorDraft) {
        script = draft.script
        _text = State(initialValue: draft.source.text)
        _savedText = State(initialValue: draft.source.text)
        _loadedAt = State(initialValue: draft.source.modifiedAt)
    }

    private var isReadOnly: Bool { !script.canEditSource }
    private var isDirty: Bool { text != savedText }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if isReadOnly { readOnlyBanner }
            CodeEditorView(text: $text, isEditable: !isReadOnly, fontSize: fontSize,
                           accessibilityLabel: "\(isReadOnly ? "Source" : "Editor") of \(script.displayName)")
            Divider()
            footer
        }
        .frame(minWidth: 640, idealWidth: 820, minHeight: 420, idealHeight: 580)
        .interactiveDismissDisabled(isDirty)
        .confirmationDialog("Save changes to \u{201C}\(script.filename)\u{201D}?", isPresented: $isAskingToDiscard, titleVisibility: .visible) {
            Button("Save") { save(.close) }
            Button("Discard Changes", role: .destructive) { dismiss() }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("Your changes will be lost if you discard them.")
        }
        .confirmationDialog("\u{201C}\(script.filename)\u{201D} changed on disk", isPresented: $isAskingToOverwrite, titleVisibility: .visible) {
            Button("Overwrite", role: .destructive) { save(pendingAfterSaving, overwritingChanges: true) }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("It was edited somewhere else after you opened it. Saving replaces those edits with yours.")
        }
        .alert("Couldn\u{2019}t save the script", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(script.displayName).font(.headline)
                    if isReadOnly { Badge("Read-only", tint: .secondary) }
                    if isDirty { Badge("Edited", tint: .orange) }
                }
                Text(isReadOnly ? "Built-in \u{00B7} \(script.filename)" : (script.url.path as NSString).abbreviatingWithTildeInPath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Button { AppSettings.adjustFontSize(by: -1) } label: { Label("Smaller Text", systemImage: "textformat.size.smaller").labelStyle(.iconOnly) }
                .help("Smaller text")
            Button { AppSettings.adjustFontSize(by: 1) } label: { Label("Bigger Text", systemImage: "textformat.size.larger").labelStyle(.iconOnly) }
                .help("Bigger text")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var readOnlyBanner: some View {
        HStack(spacing: 10) {
            Label("This is a built-in script, so it can\u{2019}t be changed here.", systemImage: "lock.fill")
                .font(.callout)
            Spacer()
            Button("Copy to Scripts Folder to Edit") {
                dismiss()
                model.copyToScriptsFolder(script)
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.5))
    }

    private var footer: some View {
        HStack {
            if isReadOnly {
                Button("Copy Source") { SystemActions.copyToClipboard(text) }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            } else {
                Button("Revert") { text = savedText }
                    .disabled(!isDirty)
                    .help("Throw away your changes since the last save")
                Spacer()
                Button("Cancel", role: .cancel) { isDirty ? (isAskingToDiscard = true) : dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!isDirty)
                    .help("Save (\u{2318}S)")
                Button("Save and Run") { save(.run) }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .help("Save, close and run (\u{2318}\u{21A9})")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func save(_ after: AfterSaving = .stay, overwritingChanges: Bool = false) {
        do {
            if isDirty {
                loadedAt = try script.saveSource(text, loadedAt: loadedAt, overwritingChanges: overwritingChanges)
                savedText = text
            }
            switch after {
            case .stay: break
            case .close: dismiss()
            case .run:
                dismiss()
                model.runAfterEditing(script)
            }
        } catch Script.SourceError.changedOnDisk {
            pendingAfterSaving = after
            isAskingToOverwrite = true
        } catch {
            saveError = error.localizedDescription
        }
    }
}
