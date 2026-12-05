import ScriptRunnerBarCore
import SwiftUI

/// The header comments as a form: name, description, arguments and a confirmation question.
/// Saving writes them back into the first lines of the script and leaves everything else alone.
struct HeaderFormSheet: View {
    @State var header: ScriptHeader
    @State private var argumentsText: String
    let onApply: (ScriptHeader) -> Void
    @Environment(\.dismiss) private var dismiss

    init(header: ScriptHeader, onApply: @escaping (ScriptHeader) -> Void) {
        _header = State(initialValue: header)
        _argumentsText = State(initialValue: header.arguments.joined(separator: "\n"))
        self.onApply = onApply
    }

    var body: some View {
        Form {
            TextField("Name", text: $header.name)
            TextField("Description", text: $header.description)
            TextField("Ask before running", text: $header.confirm, prompt: Text("Leave empty to run without asking"))
            VStack(alignment: .leading) {
                Text("Arguments, one per line").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $argumentsText)
                    .font(.system(.body, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(height: 110)
                    .fieldSurface()
                    .accessibilityLabel("Arguments, one per line")
                Text("For example:  mode: today|week = today   \u{00B7}   verbose: flag   \u{00B7}   project: repo")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .padding(.bottom, 8)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply") {
                    header.arguments = argumentsText.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    onApply(header)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .bottom], 16)
        }
    }
}
