import ScriptRunnerBarCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - ScriptListView

struct ScriptListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        TabView(selection: $model.scriptTab) {
            ForEach(ScriptTab.allCases) { tab in
                Tab("\(tab.title) (\(model.count(in: tab)))", systemImage: tab.symbol, value: tab) {
                    if model.scriptTab == tab { tabContent }
                }
            }
        }
    }

    private var tabContent: some View {
        VStack(spacing: 0) {
            if model.scriptTab == .requests, !model.isFiltering {
                EnvironmentBar()
            }
            if model.scriptTab == .history { HistoryView() } else { scriptList }
        }
    }

    private var scriptList: some View {
        @Bindable var model = model

        return ScrollViewReader { proxy in
            list(selection: $model.selection)
                .onChange(of: model.selection) { _, id in
                    if let id { proxy.scrollTo(id, anchor: .center) }
                }
        }
    }

    private func list(selection: Binding<Script.ID?>) -> some View {
        List(selection: selection) {
            ForEach(model.sections) { section in
                Section {
                    ForEach(section.scripts) { script in
                        ScriptRow(script: script)
                            .listRowSeparator(script.id == section.scripts.first?.id ? .hidden : .automatic, edges: .top)
                            .listRowBackground(section.shortcutTint?.wash)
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
        .onKeyPress(.return) {
            guard let script = model.selectedScript else { return .ignored }
            model.toggleRun(script)
            return .handled
        }
        .onPasteCommand(of: [.plainText]) { _ in model.pasteRequest() }
        .overlay { EmptyListView() }
    }
}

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

// MARK: - ScriptContextMenu

struct ScriptContextMenu: View {
    let script: Script
    @Environment(AppModel.self) private var model

    var body: some View {
        let running = model.isRunning(script)

        Button(!script.isExecutable ? "Make Executable" : (running ? "Stop" : "Run")) {
            model.toggleRun(script)
        }
        Button("Run with Trace") { model.runWithTrace(script) }
            .disabled(!script.isExecutable || running || !ScriptLauncher.canTrace(script))
            .help("Shows each command as it runs (zsh -x). Shell scripts only.")
        Button("Past Runs\u{2026}") { model.scriptForPastRuns = script }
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
            Button("Duplicate") { model.duplicate(script) }
            Button("Open in External Editor") { model.openInExternalEditor(path: script.url.path, line: nil) }
            Button("Show in Finder") { model.reveal(script) }
            Button("Copy Path") { model.copyPath(of: script) }
            Divider()
            Button("Move to Trash\u{2026}", role: .destructive) { model.requestDelete(script) }
                .disabled(!model.canDelete(script))
        }
    }
}

// MARK: - EmptyListView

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
                        .buttonStyle(.glassProminent)
                }
            } else if model.scriptTab == .builtIn {
                ContentUnavailableView {
                    Label("No built-in scripts added", systemImage: "wrench.and.screwdriver")
                } description: {
                    Text("Pick the ones you want. They run straight from ScriptRunnerBar.")
                } actions: {
                    Button("Choose Built-in Scripts\u{2026}") { AppAction.openToolbox.perform(in: model) }
                        .buttonStyle(.glassProminent)
                }
            } else {
                ContentUnavailableView {
                    Label("No scripts found", systemImage: "terminal")
                } description: {
                    Text("in \(model.scriptsDirectory.abbreviatedPath)")
                } actions: {
                    GlassEffectContainer(spacing: 8) {
                        HStack {
                            Button("Choose Built-in Scripts\u{2026}") { AppAction.openToolbox.perform(in: model) }
                                .buttonStyle(.glassProminent)
                            Button("New Script\u{2026}") { AppAction.newScript.perform(in: model) }
                                .buttonStyle(.glass)
                            Button("Choose Folder\u{2026}") { AppAction.chooseFolder.perform(in: model) }
                                .buttonStyle(.glass)
                        }
                    }
                }
            }
        }
    }
}

private extension ScriptSection {
    var shortcutTint: Color? {
        if isFavorites { return Theme.sparkle }
        return isRecent ? Theme.secondary : nil
    }
}

private struct ShortcutHeader: View {
    let title: String
    let symbol: String
    let tint: Color
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            Text("\(count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SectionHeader: View {
    let section: ScriptSection

    var body: some View {
        if section.isFavorites {
            ShortcutHeader(title: ScriptSection.favoritesTitle, symbol: "star.fill", tint: Theme.sparkle, count: section.scripts.count)
        } else if section.isRecent {
            ShortcutHeader(title: ScriptSection.recentTitle, symbol: "clock.arrow.circlepath", tint: Theme.secondary, count: section.scripts.count)
        } else if let category = section.toolboxCategory {
            HStack(spacing: 6) {
                Label(category.title, systemImage: category.symbol)
                    .foregroundStyle(Theme.secondary)
                Badge("Built-in", tint: Theme.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(section.displayTitle ?? category.title)
        } else if let title = section.title {
            Text(title)
        }
    }
}
