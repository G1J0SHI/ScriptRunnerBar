import ScriptRunnerBarCore
import SwiftUI

struct ScriptListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 0) {
            ScriptTabPicker()
            if model.scriptTab == .requests && !model.isFiltering {
                EnvironmentBar()
            }
            scriptList
        }
    }

    private var scriptList: some View {
        @Bindable var model = model

        return List(selection: $model.selection) {
            ForEach(model.sections) { section in
                Section {
                    ForEach(section.scripts) { script in
                        ScriptRow(script: script)
                    }
                } header: {
                    SectionHeader(section: section)
                }
            }
        }
        .listStyle(.inset)
        .accessibilityLabel("Scripts")
        .onDeleteCommand {
            if let script = model.selectedScript { model.requestDelete(script) }
        }
        .contextMenu(forSelectionType: Script.ID.self) { ids in
            if let script = ids.first.flatMap(model.script(id:)) {
                ScriptContextMenu(script: script)
            }
        }
        // Return runs the selection. Not the list's primary action: that fires on double-click too.
        .onKeyPress(.return) {
            guard let script = model.selectedScript else { return .ignored }
            model.toggleRun(script)
            return .handled
        }
        // A copied curl command pasted onto the list becomes a request.
        .onPasteCommand(of: [.plainText]) { _ in model.pasteRequest() }
        .overlay { EmptyListView() }
    }
}

/// Which environment fills in requests' `{{placeholders}}`.
private struct EnvironmentBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            Picker("Environment", selection: Binding(get: { model.activeEnvironment?.id }, set: { model.activateEnvironment($0) })) {
                Text("No Environment").tag(RequestEnvironment.ID?.none)
                if !model.environments.isEmpty { Divider() }
                ForEach(model.environments) { environment in
                    Text(environment.name).tag(RequestEnvironment.ID?.some(environment.id))
                }
            }
            .fixedSize()
            .help("Fills in {{placeholders}} in your requests")
            Button(model.environments.isEmpty ? "Add Environment\u{2026}" : "Edit\u{2026}") { model.editEnvironments() }
                .help(AppAction.editEnvironments.tooltip)
            Spacer()
        }
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }
}

/// My Scripts | Built-in | Requests; paused while filtering, which searches all three.
private struct ScriptTabPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        Picker("Show", selection: $model.scriptTab) {
            ForEach(ScriptTab.allCases) { tab in
                Text("\(tab.title) (\(model.count(in: tab)))").tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .disabled(model.isFiltering)
        .help(
            model.isFiltering
                ? "Filtering searches every tab"
                : "Switch between your scripts, the built-in ones and saved requests (\u{2318}1, \u{2318}2, \u{2318}3)"
        )
        .accessibilityLabel("Script source")
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private struct ScriptContextMenu: View {
    let script: Script
    @Environment(AppModel.self) private var model

    var body: some View {
        let running = model.isRunning(script)

        Button(!script.isExecutable ? "Make Executable" : (running ? "Stop" : "Run")) {
            model.toggleRun(script)
        }
        Button("Run in Terminal") { model.runInTerminal(script) }
            .disabled(!script.isExecutable)
        Divider()
        Button(model.isFavorite(script) ? "Remove from Favorites" : "Add to Favorites") {
            model.toggleFavorite(script)
        }
        Divider()
        if script.isBuiltIn {
            Button("View Source\u{2026}") { model.edit(script) }
            Button("Copy to Scripts Folder") { model.copyToScriptsFolder(script) }
            Divider()
            Button("Remove from List") { model.hide(script) }
                .disabled(running)
        } else if script.isRequest {
            Button("Edit Request\u{2026}") { model.edit(script) }
            Button("Duplicate") { model.duplicateRequest(script) }
            Button("Copy cURL Command") { model.copyCurlCommand(of: script) }
            Divider()
            Button("Delete\u{2026}", role: .destructive) { model.requestDelete(script) }
                .disabled(!model.canDelete(script))
        } else {
            Button("Edit Script\u{2026}") { model.edit(script) }
            Button("Show in Finder") { model.reveal(script) }
            Button("Copy Path") { model.copyPath(of: script) }
            Divider()
            Button("Move to Trash\u{2026}", role: .destructive) { model.requestDelete(script) }
                .disabled(!model.canDelete(script))
        }
    }
}

/// Nothing to show: no filter matches, or the current tab is empty.
private struct EmptyListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.visibleScripts.isEmpty {
            if model.isFiltering {
                ContentUnavailableView {
                    Label("No matches for \u{201C}\(model.filter)\u{201D}", systemImage: "magnifyingglass")
                } description: {
                    Text("Filtering matches names, initials (\u{201C}gst\u{201D} finds Git Standup), descriptions and folders in every tab.")
                }
            } else if model.scriptTab == .requests {
                ContentUnavailableView {
                    Label("No requests yet", systemImage: "paperplane")
                } description: {
                    Text("Copy a request as cURL from your browser\u{2019}s developer tools, Postman or API docs, then paste it here with \u{2318}V.")
                } actions: {
                    Button("New Request from cURL\u{2026}") { AppAction.newRequest.perform(in: model) }
                        .buttonStyle(.borderedProminent)
                }
            } else if model.scriptTab == .builtIn {
                ContentUnavailableView {
                    Label("No built-in scripts added", systemImage: "wrench.and.screwdriver")
                } description: {
                    Text("Pick the ones you want. They run straight from ScriptRunnerBar.")
                } actions: {
                    Button("Choose Built-in Scripts\u{2026}") { AppAction.openToolbox.perform(in: model) }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                ContentUnavailableView {
                    Label("No scripts found", systemImage: "terminal")
                } description: {
                    Text("in \((model.scriptsDirectory.path as NSString).abbreviatingWithTildeInPath)")
                } actions: {
                    HStack {
                        Button("Choose Folder\u{2026}") { AppAction.chooseFolder.perform(in: model) }
                        Button("New Script\u{2026}") { AppAction.newScript.perform(in: model) }
                        Button("Choose Built-in Scripts\u{2026}") { AppAction.openToolbox.perform(in: model) }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
    }
}

/// Favorites get a star; built-in categories a tinted symbol and badge.
private struct SectionHeader: View {
    let section: ScriptSection

    var body: some View {
        if section.isFavorites {
            Label(ScriptSection.favoritesTitle, systemImage: "star.fill")
        } else if let category = section.toolboxCategory {
            HStack(spacing: 6) {
                Label(category.title, systemImage: category.symbol)
                    .foregroundStyle(ToolboxCategory.tint)
                Badge("Built-in", tint: ToolboxCategory.tint)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(section.displayTitle ?? category.title)
        } else if let title = section.title {
            Text(title)
        }
    }
}
