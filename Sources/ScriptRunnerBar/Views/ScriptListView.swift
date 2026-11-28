import ScriptRunnerBarCore
import SwiftUI

struct ScriptListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 0) {
            ScriptTabPicker()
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
        // Return and double-click both arrive as the primary action.
        .contextMenu(forSelectionType: Script.ID.self) { ids in
            if let script = ids.first.flatMap(model.script(id:)) {
                ScriptContextMenu(script: script)
            }
        } primaryAction: { ids in
            if let script = ids.first.flatMap(model.script(id:)) { model.toggleRun(script) }
        }
        .overlay { EmptyListView() }
    }
}

/// My Scripts | Built-in; paused while filtering, which searches both.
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
                ? "Filtering searches both tabs"
                : "Switch between your scripts and the built-in ones (\u{2318}1, \u{2318}2)"
        )
        .accessibilityLabel("Script source")
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

/// Stateless: run state is read from the model, never stored here.
private struct ScriptRow: View {
    let script: Script
    @Environment(AppModel.self) private var model

    var body: some View {
        let running = model.isRunning(script)

        HStack(spacing: 10) {
            Group {
                if let tool = script.builtIn {
                    BuiltInIcon(category: tool.category)
                } else {
                    Image(nsImage: SystemActions.icon(for: script.url))
                        .resizable()
                        .frame(width: 28, height: 28)
                        .accessibilityHidden(true)
                }
            }
            .opacity(script.isExecutable ? 1 : 0.5)

            VStack(alignment: .leading, spacing: 1) {
                Text(script.displayName)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                if let subtitle = script.subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(subtitle)
                }
            }
            .opacity(script.isExecutable ? 1 : 0.5)

            Spacer(minLength: 8)

            LastRunBadge(record: model.lastRun(of: script))

            TextField("Arguments", text: argumentsBinding, prompt: Text(script.argumentsHint ?? "Arguments"))
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .font(.system(.caption, design: .monospaced))
                .frame(width: 150)
                .onSubmit { model.toggleRun(script) }
                .help(script.argumentsHint.map { "Arguments: \($0)" } ?? "Arguments, as you\u{2019}d type them in a shell")
                .accessibilityLabel("Arguments for \(script.displayName)")

            favoriteButton
            sourceButton
            removeButton
            runButton(running: running)

            // A fixed slot, so the row doesn't shift when a run starts or stops.
            Group {
                if running { ProgressView().controlSize(.small) } else { Color.clear }
            }
            .frame(width: 16, height: 16)
        }
        .padding(.vertical, 4)
    }

    private var sourceButton: some View {
        Button { model.edit(script) } label: {
            Label(
                script.isBuiltIn ? "View source of \(script.displayName)" : "Edit \(script.displayName)",
                systemImage: script.isBuiltIn ? "doc.text.magnifyingglass" : "square.and.pencil"
            )
            .labelStyle(.iconOnly)
        }
        .buttonStyle(.borderless)
        .help(script.isBuiltIn
            ? "View the source. To change it, use Copy to Scripts Folder in the right-click menu."
            : "Open \(script.filename) in your editor")
    }

    private var removeButton: some View {
        let running = model.isRunning(script)
        return Button {
            if script.isBuiltIn { model.hide(script) } else { model.requestDelete(script) }
        } label: {
            Label(
                script.isBuiltIn ? "Hide \(script.displayName)" : "Move \(script.displayName) to Trash",
                systemImage: script.isBuiltIn ? "eye.slash" : "trash"
            )
            .labelStyle(.iconOnly)
        }
        .buttonStyle(.borderless)
        .disabled(running)
        .help(running
            ? "Stop \(script.displayName) first"
            : script.isBuiltIn
            ? "Hide from the list (bring it back from Built-in Scripts)"
            : "Move \(script.filename) to the Trash")
    }

    private var argumentsBinding: Binding<String> {
        Binding(
            get: { model.arguments(for: script) },
            set: { model.setArguments($0, for: script) }
        )
    }

    private var favoriteButton: some View {
        let isFavorite = model.isFavorite(script)
        return Button { model.toggleFavorite(script) } label: {
            Label(
                isFavorite ? "Remove \(script.displayName) from Favorites" : "Add \(script.displayName) to Favorites",
                systemImage: isFavorite ? "star.fill" : "star"
            )
            .labelStyle(.iconOnly)
            .foregroundStyle(isFavorite ? Color.yellow : Color.secondary)
        }
        .buttonStyle(.borderless)
        .help(isFavorite ? "Remove from Favorites (\u{2318}D)" : "Add to Favorites (\u{2318}D)")
    }

    private func runButton(running: Bool) -> some View {
        let symbol: String
        let label: String
        let help: String

        if !script.isExecutable {
            symbol = "lock.fill"
            label = "Make \(script.displayName) executable"
            help = "\(script.filename) isn\u{2019}t executable. Click to make it executable."
        } else {
            symbol = running ? "stop.fill" : "play.fill"
            label = "\(running ? "Stop" : "Run") \(script.displayName)"
            help = label
        }

        return Button { model.toggleRun(script) } label: {
            Label(label, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(width: 24, height: 22)
        }
        .buttonStyle(.borderless)
        .help(help)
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
            Button("View Source") { model.edit(script) }
            Button("Copy to Scripts Folder") { model.copyToScriptsFolder(script) }
            Divider()
            Button("Hide from List") { model.hide(script) }
                .disabled(running)
        } else {
            Button("Open in Editor") { model.edit(script) }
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
                ContentUnavailableView.search(text: model.filter)
            } else if model.scriptTab == .builtIn {
                ContentUnavailableView {
                    Label("All built-in scripts are hidden", systemImage: "eye.slash")
                } actions: {
                    Button("Show Built-in Scripts\u{2026}") { AppAction.openToolbox.perform(in: model) }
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
                        Button("Browse Built-in Scripts") { AppAction.showBuiltIns.perform(in: model) }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
    }
}

/// How the last run went, in a fixed slot so rows stay aligned.
private struct LastRunBadge: View {
    let record: RunRecord?

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()

    var body: some View {
        Group {
            if let record {
                let when = Self.relativeFormatter.localizedString(for: record.finishedAt, relativeTo: Date())
                let summary = "Last run \(when): \(record.outcome.statusDescription) after \(RunDuration.string(from: record.duration))"
                Image(systemName: record.outcome.symbol)
                    .foregroundStyle(record.outcome.color)
                    .help(summary)
                    .accessibilityLabel(summary)
            } else {
                Color.clear.accessibilityHidden(true)
            }
        }
        .font(.system(size: 11))
        .frame(width: 14)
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
