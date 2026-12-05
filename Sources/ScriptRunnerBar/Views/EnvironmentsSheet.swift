import ScriptRunnerBarCore
import SwiftUI

/// Environments for requests: named sets of values for `{{placeholders}}`.
/// Edited as a copy; Save writes them all at once.
struct EnvironmentsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var drafts: [RequestEnvironment]
    @State private var selection: RequestEnvironment.ID?

    init(environments: [RequestEnvironment], selection: RequestEnvironment.ID?) {
        _drafts = State(initialValue: environments)
        _selection = State(initialValue: selection ?? environments.first?.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Request Environments").font(.headline)
                Text("Write {{name}} in a request, and it\u{2019}s filled in from the environment chosen above the list.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(alignment: .top, spacing: 12) {
                environmentList
                Group {
                    if let index = drafts.firstIndex(where: { $0.id == selection }) {
                        VariablesEditor(environment: $drafts[index])
                    } else {
                        ContentUnavailableView("No environment selected", systemImage: "square.stack.3d.up",
                                               description: Text("Add one, such as Local, Staging or Production."))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { model.saveEnvironments(cleaned) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 680, height: 420)
    }

    private var environmentList: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                ForEach($drafts) { $environment in
                    TextField("Name", text: $environment.name)
                        .tag(environment.id)
                        .accessibilityLabel("Environment name")
                }
            }
            .listStyle(.bordered)
            HStack(spacing: 0) {
                Button {
                    let environment = RequestEnvironment(name: "Environment \(drafts.count + 1)", variables: [.init()])
                    drafts.append(environment)
                    selection = environment.id
                } label: {
                    IconLabel("Add Environment", systemImage: "plus")
                }
                Button {
                    drafts.removeAll { $0.id == selection }
                    selection = drafts.first?.id
                } label: {
                    IconLabel("Remove Environment", systemImage: "minus")
                }
                .disabled(selection == nil)
                Spacer()
            }
            .buttonStyle(.borderless)
            .padding(.top, 4)
        }
        .frame(width: 180)
    }

    private var cleaned: [RequestEnvironment] {
        drafts.enumerated().map { index, environment in
            var environment = environment
            if environment.name.trimmingCharacters(in: .whitespaces).isEmpty { environment.name = "Environment \(index + 1)" }
            environment.variables.removeAll { $0.name.trimmingCharacters(in: .whitespaces).isEmpty && $0.value.isEmpty }
            return environment
        }
    }
}

private struct VariablesEditor: View {
    @Binding var environment: RequestEnvironment

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView {
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                    GridRow {
                        Text("Name")
                        Text("Value")
                        Text("Secret").gridColumnAlignment(.center)
                        Color.clear.frame(width: 16, height: 1)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                    ForEach($environment.variables) { $variable in
                        GridRow {
                            TextField("name", text: $variable.name)
                                .frame(width: 130)
                                .accessibilityLabel("Variable name")
                            Group {
                                if variable.isSecret {
                                    SecureField("value", text: $variable.value)
                                } else {
                                    TextField("value", text: $variable.value)
                                }
                            }
                            .accessibilityLabel("Value of \(variable.name.isEmpty ? "variable" : variable.name)")
                            Toggle("Secret", isOn: $variable.isSecret)
                                .labelsHidden()
                                .help("Hide the value while editing")
                            Button {
                                environment.variables.removeAll { $0.id == variable.id }
                            } label: {
                                IconLabel("Remove \(variable.name)", systemImage: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                .textFieldStyle(.roundedBorder)
                .font(.system(.callout, design: .monospaced))
                .padding(.vertical, 2)
            }
            Button("Add Variable") { environment.variables.append(.init()) }
                .controlSize(.small)
            Text("Saved as plain text in ScriptRunnerBar\u{2019}s settings on this Mac, so keep production passwords and tokens out of here.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
