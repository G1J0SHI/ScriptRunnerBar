import AppKit
import ScriptRunnerBarCore
import SwiftUI

/// Shown in place of the Arguments field when a script declares `# @arg` lines: a picker for choices,
/// a switch for flags, a chooser for files, folders and repositories.
struct ArgumentFormView: View {
    let script: Script
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            ForEach(script.argumentSpecs) { spec in
                control(for: spec)
                    .help(help(for: spec))
                    .accessibilityLabel("\(spec.name) for \(script.displayName)")
            }
        }
        .controlSize(.small)
        .task {
            if script.argumentSpecs.contains(where: { $0.kind == .repo }) { await model.loadRepoChoices() }
        }
    }

    @ViewBuilder
    private func control(for spec: ArgumentSpec) -> some View {
        switch spec.kind {
        case .choice(let options):
            Picker(spec.name, selection: binding(for: spec)) {
                if spec.defaultValue == nil { Text("\(spec.name)\u{2026}").tag("") }
                ForEach(options, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu)
            .fixedSize()
        case .flag:
            Toggle(spec.name, isOn: flagBinding(for: spec))
                .toggleStyle(.checkbox)
        case .repo:
            if choices(for: spec).isEmpty {
                noRepositories(spec)
            } else {
                Picker(spec.name, selection: binding(for: spec)) {
                    Text("\(spec.name)\u{2026}").tag("")
                    ForEach(choices(for: spec), id: \.path) { Text($0.lastPathComponent).tag($0.path) }
                }
                .pickerStyle(.menu)
                .fixedSize()
            }
        case .file, .folder:
            HStack(spacing: 2) {
                field(for: spec, width: 120)
                Button { chooseItem(for: spec) } label: {
                    IconLabel("Choose \(spec.name)", systemImage: "folder")
                }
                .buttonStyle(.borderless)
            }
        case .secret:
            SecureField(spec.name, text: secretBinding(for: spec), prompt: Text(spec.description ?? spec.name))
                .textFieldStyle(.roundedBorder)
                .font(.system(.caption, design: .monospaced))
                .frame(width: 110)
        case .text, .number:
            field(for: spec, width: spec.kind == .number ? 70 : 120)
        }
    }

    private func field(for spec: ArgumentSpec, width: CGFloat) -> some View {
        TextField(spec.name, text: binding(for: spec), prompt: Text(spec.defaultValue ?? spec.description ?? spec.name))
            .textFieldStyle(.roundedBorder)
            .font(.system(.caption, design: .monospaced))
            .frame(width: width)
            .onSubmit { model.toggleRun(script) }
    }

    private func help(for spec: ArgumentSpec) -> String {
        var parts = [spec.description ?? spec.name]
        if let value = spec.defaultValue { parts.append("default \(value)") }
        if spec.isRequired { parts.append("required") }
        if spec.kind == .secret {
            parts.append("kept in memory only; visible to other processes while the script runs, like any argument")
        }
        return parts.joined(separator: " \u{00B7} ")
    }

    /// The repositories found, plus the saved one if it has since moved out of the list.
    /// An empty menu says nothing about why; this says where to fix it.
    private func noRepositories(_ spec: ArgumentSpec) -> some View {
        HStack(spacing: 4) {
            Text("No git repositories found").font(.caption).foregroundStyle(.secondary)
            SettingsLink { Text("Set code folders\u{2026}") }
                .buttonStyle(.link)
                .font(.caption)
                .help("Tell ScriptRunnerBar where your repositories live")
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(spec.name): no git repositories found. Set code folders in Settings.")
    }

    private func choices(for spec: ArgumentSpec) -> [URL] {
        let saved = model.formValues(for: script)[spec.name] ?? ""
        let found = model.repoChoices
        guard !saved.isEmpty, !found.contains(where: { $0.path == saved }) else { return found }
        return [URL(fileURLWithPath: saved)] + found
    }

    private func binding(for spec: ArgumentSpec) -> Binding<String> {
        Binding(
            get: { model.formValues(for: script)[spec.name] ?? spec.defaultValue ?? "" },
            set: { model.setFormValue($0, for: spec, of: script) }
        )
    }

    private func flagBinding(for spec: ArgumentSpec) -> Binding<Bool> {
        Binding(
            get: { (model.formValues(for: script)[spec.name] ?? spec.defaultValue).map(isOn) ?? false },
            set: { model.setFormValue($0 ? "true" : "false", for: spec, of: script) }
        )
    }

    private func secretBinding(for spec: ArgumentSpec) -> Binding<String> {
        Binding(
            get: { model.secret(for: spec, of: script) },
            set: { model.setSecret($0, for: spec, of: script) }
        )
    }

    private func isOn(_ value: String) -> Bool {
        ["true", "on", "yes", "1", "y"].contains(value.lowercased())
    }

    private func chooseItem(for spec: ArgumentSpec) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = spec.kind == .file
        panel.canChooseDirectories = spec.kind == .folder
        panel.allowsMultipleSelection = false
        panel.directoryURL = script.workingDirectory
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.setFormValue(url.path, for: spec, of: script)
    }
}
