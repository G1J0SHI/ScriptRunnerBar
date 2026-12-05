import ScriptRunnerBarCore
import SwiftUI

/// Type any command, choose a folder, run it. It shows up as a tab like any script, and can be saved as one.
struct ShellSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var command = ""
    @State private var folder = FileManager.default.homeDirectoryForCurrentUser
    @State private var saveName = ""
    @State private var isNaming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Shell").font(.headline)
            TextField("Command, for example: git status", text: $command, axis: .vertical)
                .lineLimit(1...6)
                .font(.system(.body, design: .monospaced))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Command")
                .onSubmit(run)
            HStack {
                Label(folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"), systemImage: "folder")
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                Button("Choose\u{2026}", action: chooseFolder)
                Spacer()
                if !model.shellHistory.isEmpty {
                    Menu("History") {
                        ForEach(model.shellHistory, id: \.self) { entry in
                            Button(entry.split(whereSeparator: \.isNewline).first.map(String.init) ?? entry) { command = entry }
                        }
                    }
                    .fixedSize()
                }
            }
            if isNaming {
                HStack {
                    TextField("Name for the script", text: $saveName).textFieldStyle(.roundedBorder).accessibilityLabel("Script name")
                        .onSubmit(save)
                    Button("Save", action: save).disabled(saveName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            HStack {
                Button("Save as Script\u{2026}") { isNaming.toggle() }.disabled(trimmed.isEmpty)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Run in Terminal") { model.runShellInTerminal(command, in: folder) }
                    .help("In your terminal app, for htop, vim, ssh and other full-screen programs")
                    .disabled(trimmed.isEmpty)
                Button("Run", action: run).keyboardShortcut(.return, modifiers: .command).disabled(trimmed.isEmpty)
            }
        }
        .padding(16)
        .frame(width: 560)
        .onAppear { folder = model.shellFolder }
    }

    private var trimmed: String { command.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func run() {
        guard !trimmed.isEmpty else { return }
        model.runShell(command, in: folder)
    }

    private func save() {
        model.saveShellCommand(command, in: folder, named: saveName)
    }

    private func chooseFolder() {
        if let url = SystemActions.chooseFolder(message: "Run the command in this folder") { folder = url }
    }
}
