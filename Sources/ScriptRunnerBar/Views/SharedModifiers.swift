import SwiftUI

extension View {
    /// The folder chooser, shared by the window and Settings.
    func scriptsFolderPicker(isPresented: Binding<Bool>, model: AppModel) -> some View {
        fileImporter(isPresented: isPresented, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { model.setScriptsDirectory(url) }
        }
        .fileDialogDefaultDirectory(model.scriptsDirectory)
        .fileDialogMessage("Choose the folder containing your scripts")
        .fileDialogConfirmationLabel("Choose")
    }

    /// Presents `model.alert`.
    func appAlert(_ model: AppModel) -> some View {
        alert(
            model.alert?.title ?? "",
            isPresented: model.isPresent(\.alert),
            presenting: model.alert
        ) { content in
            if content.offersLoginItems {
                Button("Open Login Items") { SystemActions.open(LaunchAtLogin.settingsURL) }
            }
            Button(content.offersLoginItems ? "Cancel" : "OK", role: .cancel) {}
        } message: { content in
            Text(content.message)
        }
    }

    /// The questions asked before running an `@confirm` script or trashing one.
    func scriptConfirmations(_ model: AppModel) -> some View {
        confirmationDialog(
            "Run \u{201C}\(model.pendingRun?.script.displayName ?? "")\u{201D}?",
            isPresented: model.isPresent(\.pendingRun),
            titleVisibility: .visible,
            presenting: model.pendingRun
        ) { pending in
            Button("Run") { model.confirm(pending) }
            Button("Cancel", role: .cancel) {}
        } message: { pending in
            Text(pending.script.confirmationPrompt ?? "")
        }
        .confirmationDialog(
            "Move \u{201C}\(model.scriptPendingDeletion?.displayName ?? "")\u{201D} to the Trash?",
            isPresented: model.isPresent(\.scriptPendingDeletion),
            titleVisibility: .visible,
            presenting: model.scriptPendingDeletion
        ) { script in
            Button("Move to Trash", role: .destructive) { model.confirmDelete(script) }
            Button("Cancel", role: .cancel) {}
        } message: { script in
            Text("\(script.filename) can be restored from the Trash.")
        }
    }
}

extension AppModel {
    /// True while the optional holds something; dismissing clears it.
    func isPresent<Value>(_ keyPath: ReferenceWritableKeyPath<AppModel, Value?>) -> Binding<Bool> {
        Binding(
            get: { self[keyPath: keyPath] != nil },
            set: { if !$0 { self[keyPath: keyPath] = nil } }
        )
    }
}
