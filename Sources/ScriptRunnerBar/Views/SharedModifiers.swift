import ScriptRunnerBarCore
import SwiftUI
import UniformTypeIdentifiers

extension View {
    func floatingGlass(cornerRadius: CGFloat = 14) -> some View {
        glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
    }

    func scriptsFolderPicker(isPresented: Binding<Bool>, model: AppModel) -> some View {
        fileImporter(isPresented: isPresented, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { model.setScriptsDirectory(url) }
        }
        .fileDialogDefaultDirectory(model.scriptsDirectory)
        .fileDialogMessage("Choose the folder containing your scripts")
        .fileDialogConfirmationLabel("Choose")
    }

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
            linkTitle(for: model.pendingLink),
            isPresented: model.isPresent(\.pendingLink),
            titleVisibility: .visible,
            presenting: model.pendingLink
        ) { pending in
            if pending.script == nil {
                Button("Create") { model.confirm(pending, alwaysAllow: false) }
            } else {
                Button("Run Once") { model.confirm(pending, alwaysAllow: false) }
                // A script that asks its own question is always asked, so allowing it would promise nothing.
                if pending.script?.confirmationPrompt == nil {
                    Button("Always Allow") { model.confirm(pending, alwaysAllow: true) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { pending in
            Text(linkMessage(for: pending))
        }
        .confirmationDialog(
            deletionTitle(for: model.scriptPendingDeletion),
            isPresented: model.isPresent(\.scriptPendingDeletion),
            titleVisibility: .visible,
            presenting: model.scriptPendingDeletion
        ) { script in
            Button(script.isRequest ? "Delete" : "Move to Trash", role: .destructive) { model.confirmDelete(script) }
            Button("Cancel", role: .cancel) {}
        } message: { script in
            Text(script.isRequest
                ? "The request is removed from ScriptRunnerBar. Copy its cURL command first to keep it."
                : "\(script.filename) can be restored from the Trash.")
        }
    }

    private func linkTitle(for pending: PendingLink?) -> String {
        guard let pending else { return "" }
        guard let script = pending.script else { return "Create a script from a link?" }
        return "Run \u{201C}\(script.displayName)\u{201D} from a link?"
    }

    private func linkMessage(for pending: PendingLink) -> String {
        guard let script = pending.script else {
            return "A link wants to create a script named \u{201C}\(pending.link.newName ?? "")\u{201D}."
        }
        var lines = ["Something outside ScriptRunnerBar asked to run this."]
        if !pending.commandLine.isEmpty { lines.append("Arguments: \(pending.commandLine)") }
        if let question = script.confirmationPrompt { lines.append(question) }
        return lines.joined(separator: "\n")
    }

    private func deletionTitle(for script: Script?) -> String {
        let name = "\u{201C}\(script?.displayName ?? "")\u{201D}"
        return script?.isRequest == true ? "Delete \(name)?" : "Move \(name) to the Trash?"
    }
}

extension AppModel {
    /// True while the optional holds something; dismissing clears it.
    func isPresent(_ keyPath: ReferenceWritableKeyPath<AppModel, (some Any)?>) -> Binding<Bool> {
        Binding(
            get: { self[keyPath: keyPath] != nil },
            set: { if !$0 { self[keyPath: keyPath] = nil } }
        )
    }
}

/// Every icon-only button's label: a fixed square, so buttons match in size and
/// line up across rows whatever their symbol's natural width.
struct IconLabel: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Label(title, systemImage: systemImage)
            .labelStyle(.iconOnly)
            .frame(width: 20, height: 20)
            .contentShape(.rect)
    }
}

extension View {
    /// A notice above or below the code: a tinted glass card inset from the edges, so it reads as a message about the
    /// file rather than a see-through strip across it.
    func editorBanner(tint: Color) -> some View {
        padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassEffect(.regular.tint(tint.opacity(0.18)), in: .rect(cornerRadius: 12))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
    }
}
