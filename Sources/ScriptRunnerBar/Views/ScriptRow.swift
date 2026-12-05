import ScriptRunnerBarCore
import SwiftUI

// MARK: - ScriptRow

/// Run state is read from the model, never stored here. Every control is
/// always visible: nothing hides behind the pointer.
struct ScriptRow: View {
    let script: Script
    @Environment(AppModel.self) private var model
    @State private var isDropTarget = false

    // MARK: - Body

    var body: some View {
        let running = model.isRunning(script)

        HStack(spacing: 10) {
            icon.opacity(script.isExecutable ? 1 : 0.5)
            titles.opacity(script.isExecutable ? 1 : 0.5)
            Spacer(minLength: 8)
            LastRunBadge(record: model.lastRun(of: script))

            if script.argumentSpecs.isEmpty { argumentsField } else { ArgumentFormView(script: script) }
            ArgumentsMenu(script: script)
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
        .background(isDropTarget ? Theme.sparkle.highlight : .clear, in: RoundedRectangle(cornerRadius: 6))
        .dropDestination(for: ScriptDrop.self) { items, _ in
            guard let input = ScriptDrop.input(from: items) else { return false }
            model.run(script, with: input)
            return true
        } isTargeted: { isDropTarget = $0 }
    }

    // MARK: - Subviews

    @ViewBuilder
    private var icon: some View {
        if let tool = script.builtIn {
            BuiltInIcon(category: tool.category)
        } else if let request = script.request {
            RequestIcon(method: request.curl?.method)
        } else {
            Image(nsImage: SystemActions.icon(for: script.url))
                .resizable()
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
        }
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(script.displayName)
                .font(.body.weight(.medium))
                .lineLimit(1)
            // A request named after its own summary would say it twice.
            if let subtitle = script.subtitle, subtitle != script.displayName {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(subtitle)
            }
        }
    }

    private var argumentsField: some View {
        TextField("Arguments", text: argumentsBinding, prompt: Text(script.argumentsHint ?? "Arguments"))
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
            .font(.system(.caption, design: .monospaced))
            .frame(width: 220)
            .onSubmit { model.toggleRun(script) }
            .help(script.argumentsHint.map { "Arguments: \($0)" } ?? "Arguments, as you\u{2019}d type them in a shell")
            .accessibilityLabel("Arguments for \(script.displayName)")
    }

    private var argumentsBinding: Binding<String> {
        Binding(
            get: { model.arguments(for: script) },
            set: { model.setArguments($0, for: script) }
        )
    }

    private var sourceButton: some View {
        let help = if script.isBuiltIn {
            "View the source (read-only). To change it, copy it to your scripts folder first."
        } else if script.isRequest {
            "Edit the request"
        } else {
            "Edit \(script.filename)"
        }
        return Button { model.edit(script) } label: {
            IconLabel(
                script.isBuiltIn ? "View source of \(script.displayName)" : "Edit \(script.displayName)",
                systemImage: script.isBuiltIn ? "doc.text.magnifyingglass" : "square.and.pencil"
            )
        }
        .buttonStyle(.borderless)
        .help(help)
    }

    private var removeButton: some View {
        let running = model.isRunning(script)
        return Button {
            if script.isBuiltIn { model.hide(script) } else { model.requestDelete(script) }
        } label: {
            IconLabel(removeTitle, systemImage: script.isBuiltIn ? "eye.slash" : "trash")
        }
        .buttonStyle(.borderless)
        .disabled(running)
        .help(running ? "Stop \(script.displayName) first" : removeHelp)
    }

    private var removeTitle: String {
        if script.isBuiltIn { return "Remove \(script.displayName) from the list" }
        return script.isRequest ? "Delete \(script.displayName)" : "Move \(script.displayName) to Trash"
    }

    private var removeHelp: String {
        if script.isBuiltIn { return "Remove from the list (add it back from Built-in Scripts)" }
        return script.isRequest ? "Delete the request" : "Move \(script.filename) to the Trash"
    }

    private var favoriteButton: some View {
        let isFavorite = model.isFavorite(script)
        return Button { model.toggleFavorite(script) } label: {
            IconLabel(
                isFavorite ? "Remove \(script.displayName) from Favorites" : "Add \(script.displayName) to Favorites",
                systemImage: isFavorite ? "star.fill" : "star"
            )
            .foregroundStyle(isFavorite ? Theme.sparkle : Color.secondary)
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
            IconLabel(label, systemImage: symbol)
        }
        .buttonStyle(.borderless)
        .help(help)
    }
}

// MARK: - ArgumentsMenu

private struct ArgumentsMenu: View {
    let script: Script
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = model.argumentStore
        let presets = store.presets(for: script)
        let recent = store.recent(for: script)
        let current = model.arguments(for: script).trimmingCharacters(in: .whitespaces)

        Menu {
            if !presets.isEmpty {
                Section("Saved") { choices(presets) }
            }
            if !recent.isEmpty {
                Section("Recent") { choices(recent) }
            }
            if presets.isEmpty, recent.isEmpty {
                Text("Arguments you run with appear here")
            }
            Divider()
            Button("Copy Link to Script") { model.copyLink(for: script) }
            Divider()
            if presets.contains(current) {
                Button("Remove \u{201C}\(current)\u{201D} from Saved") { store.removePreset(current, for: script) }
            } else {
                Button("Save Current Arguments") { store.savePreset(current, for: script) }
                    .disabled(current.isEmpty)
            }
            if !recent.isEmpty {
                Button("Clear Recent") { store.clearRecent(for: script) }
            }
        } label: {
            IconLabel("Recent and saved arguments", systemImage: "clock.arrow.circlepath")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 20, height: 20)
        .help("Recent and saved arguments")
    }

    private func choices(_ list: [String]) -> some View {
        ForEach(list, id: \.self) { arguments in
            Button(arguments) { model.setArguments(arguments, for: script) }
        }
    }
}

// MARK: - LastRunBadge

/// How the last run went, in a fixed slot so rows stay aligned.
private struct LastRunBadge: View {
    let record: RunRecord?

    var body: some View {
        Group {
            if let record {
                let summary = record.summary()
                Image(systemName: record.outcome.symbol)
                    .foregroundStyle(record.outcome.color)
                    .help(summary)
                    .accessibilityLabel(summary)
            } else {
                Color.clear.accessibilityHidden(true)
            }
        }
        .font(.subheadline)
        .frame(width: 14)
    }
}

// MARK: - ScriptDrop

/// A file or some text dragged onto a row: files become the script's arguments, text its standard input.
private enum ScriptDrop: Transferable {
    case file(URL)
    case text(String)

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(importing: { (url: URL) in url.isFileURL ? Self.file(url) : Self.text(url.absoluteString) })
        ProxyRepresentation(importing: { (text: String) in Self.text(text) })
    }

    static func input(from items: [ScriptDrop]) -> ScriptInput? {
        let files = items.compactMap { if case .file(let url) = $0 { url } else { nil } }
        if !files.isEmpty { return .files(files) }
        let text = items.compactMap { if case .text(let text) = $0 { text } else { nil } }.joined(separator: "\n")
        return text.isEmpty ? nil : .text(PipedOutput(text: text, source: "Dropped text"))
    }
}
