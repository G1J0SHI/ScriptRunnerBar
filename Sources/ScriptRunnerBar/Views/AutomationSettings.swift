import ScriptRunnerBarCore
import SwiftUI

// MARK: - AutomationSettings

/// Schedules and folder watchers in `# @schedule` and `# @watch` lines. Off until switched on here, and then only for scripts allowed one by one.
struct AutomationSettings: View {
    @Environment(AppModel.self) private var model
    @State private var isEnabled = false

    var body: some View {
        Section("Automation") {
            Toggle(isOn: $isEnabled) {
                Text("Run scripts by themselves")
                Text("On a schedule or when a folder changes, for the scripts you allow below. Nothing runs by itself while this is off.")
            }
            .onChange(of: isEnabled) { _, on in model.setAutomationEnabled(on) }
            .onAppear { isEnabled = model.preferences.isAutomationEnabled }

            if isEnabled {
                if model.automatableScripts.isEmpty {
                    Text("No script has a \u{201C}# @schedule\u{201D} or \u{201C}# @watch\u{201D} line yet. Try  # @schedule weekdays 09:00")
                        .font(.callout).foregroundStyle(.secondary)
                }
                ForEach(model.automatableScripts) { script in
                    Toggle(isOn: Binding(get: { model.isAutomationAllowed(script) }, set: { model.setAutomation($0, for: script) })) {
                        Text(script.displayName)
                        Text(describe(script)).font(.caption)
                    }
                }
                ForEach(model.automationProblems, id: \.self) { problem in
                    Label(problem, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(Theme.warning)
                }
            }
        }
    }

    private func describe(_ script: Script) -> String {
        var parts = script.scheduleSpecs.map { "\u{23F0} \($0)" } + script.watchPaths.map { "\u{1F4C2} \($0)" }
        if model.isAutomationAllowed(script), let next = model.nextAutomaticRun(of: script) {
            parts.append("next \(next.formatted(date: .abbreviated, time: .shortened))")
        }
        return parts.joined(separator: "  \u{00B7}  ")
    }
}

// MARK: - EnvironmentSettings

/// Extra PATH folders and variables for every script.
struct EnvironmentSettings: View {
    @Environment(AppModel.self) private var model
    @State private var pathText = ""
    @State private var variablesText = ""
    @State private var codeText = ""
    @State private var problems: [String] = []

    var body: some View {
        Section("Environment") {
            VStack(alignment: .leading) {
                Text("Extra PATH folders, one per line").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $pathText).font(.system(.callout, design: .monospaced)).scrollContentBackground(.hidden).padding(6).frame(height: 54).fieldSurface()
                    .accessibilityLabel("Extra PATH folders")
            }
            VStack(alignment: .leading) {
                Text("Code folders, one per line: where your repositories live").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $codeText).font(.system(.callout, design: .monospaced)).scrollContentBackground(.hidden).padding(6).frame(height: 54).fieldSurface()
                    .accessibilityLabel("Code folders")
                Text("Left empty, it looks in ~/Code, ~/Developer, ~/Projects, ~/GitHub and a few more. "
                    + "Scripts that scan a folder use the first one that exists.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading) {
                Text("Variables, as NAME=value lines").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $variablesText).font(.system(.callout, design: .monospaced)).scrollContentBackground(.hidden).padding(6).frame(height: 70).fieldSurface()
                Text("Saved as plain text in these settings on this Mac, so keep production passwords and tokens out.")
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityLabel("Environment variables")
            }
            ForEach(problems, id: \.self) { Label("Ignored: \($0)", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(Theme.warning) }
        }
        .onAppear(perform: load)
        .onChange(of: pathText) { save() }
        .onChange(of: codeText) { save() }
        .onChange(of: variablesText) { save() }
    }

    private func load() {
        let environment = model.preferences.userEnvironment
        pathText = environment.extraPath.joined(separator: "\n")
        codeText = environment.codeFolders.joined(separator: "\n")
        variablesText = environment.variables.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "\n")
    }

    private func save() {
        let parsed = UserEnvironment.parseVariables(variablesText)
        problems = parsed.invalid
        model.preferences.userEnvironment = UserEnvironment(
            extraPath: pathText.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty },
            variables: parsed.variables,
            codeFolders: codeText.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        )
    }
}

/// Which terminal "Run in Terminal" opens.
// MARK: - TerminalSettings

struct TerminalSettings: View {
    @Environment(AppModel.self) private var model
    @State private var terminal: TerminalApp = .terminal
    private let installed = SystemActions.installedTerminalApps()

    var body: some View {
        Section("Run in Terminal") {
            Picker("Open scripts in", selection: $terminal) {
                ForEach(installed) { Text($0.displayName).tag($0) }
            }
            .onChange(of: terminal) { _, choice in model.preferences.terminalApp = choice }
            .onAppear { terminal = installed.contains(model.preferences.terminalApp) ? model.preferences.terminalApp : .terminal }
        }
    }
}

// MARK: - ChainsSettings

/// Named sequences of scripts, run from here or the menu bar, or with `srb chain run`.
struct ChainsSettings: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var scriptNames = ""
    @State private var keepGoing = false
    @State private var message: String?

    var body: some View {
        Section("Chains") {
            if model.chains.isEmpty {
                Text("A chain runs scripts one after another and stops at the first failure.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(model.chains) { chain in
                LabeledContent {
                    HStack {
                        Button("Run") { model.runChain(chain) }.disabled(model.runningChain != nil)
                        Button("Remove", role: .destructive) { model.removeChain(chain) }
                    }
                } label: {
                    Text(chain.name)
                    Text(chain.steps.map(\.script).joined(separator: " \u{2192} ")).font(.caption)
                }
            }
            HStack {
                TextField("Name", text: $name).textFieldStyle(.roundedBorder).frame(maxWidth: 140).accessibilityLabel("Chain name")
                TextField("Scripts, separated by commas", text: $scriptNames).textFieldStyle(.roundedBorder).accessibilityLabel("Chain scripts")
                Toggle("Keep going", isOn: $keepGoing).help("Carry on with the next script even when one fails")
                Button("Add") { add() }.disabled(name.isEmpty || scriptNames.isEmpty)
            }
            if let message { Text(message).font(.caption).foregroundStyle(Theme.failure) }
        }
    }

    private func add() {
        let names = scriptNames.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        do {
            try model.addChain(name: name, scriptNames: names, continueOnFailure: keepGoing)
            name = ""
            scriptNames = ""
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }
}

/// Export and import of a script bundle.
// MARK: - SharingSettings

struct SharingSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section("Share scripts") {
            HStack {
                Button("Export Scripts\u{2026}") { model.exportScripts() }
                Button("Import Scripts\u{2026}") { model.importScripts() }
            }
            Text("One file with your scripts and the helpers they source. Import never replaces a file of yours.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - AssistantsSettings

struct AssistantsSettings: View {
    @Environment(AppModel.self) private var model
    @State private var copied = false

    var body: some View {
        Section("AI assistants (MCP)") {
            LabeledContent("Command") {
                Text("\(model.assistantCommandPath) mcp")
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Button(copied ? "Copied" : "Copy MCP Config") {
                model.copyMCPConfig()
                copied = true
            }
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .seconds(2))
                copied = false
            }
            Text("Paste it into the MCP settings of Claude, Cursor or VS Code. Only scripts with a # @mcp line are offered.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
