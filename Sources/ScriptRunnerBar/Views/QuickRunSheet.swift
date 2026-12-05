import ScriptRunnerBarCore
import SwiftUI

/// ⌘P: type a few letters, press Return. Finds your scripts and every built-in, added to the list or not.
/// Opened with something to send (a run's output, dropped files, text from Services) it picks the script to hand it to.
struct QuickRunSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var quick = QuickRun(listed: [])
    @State private var selectedID: Script.ID?
    @FocusState private var isSearching: Bool

    private var sending: ScriptInput? { model.inputToSend }

    private var results: [Script] { quick.results(for: query, history: model.history, favorites: model.favorites) }

    // MARK: - Body

    var body: some View {
        VStack(spacing: 0) {
            searchField
            Divider()
            if results.isEmpty { emptyState } else { resultList }
            Divider()
            footer
        }
        .frame(width: 580, height: 440)
        .onAppear {
            quick = QuickRun(listed: model.scripts)
            selectedID = results.first?.id
            isSearching = true
        }
        .onDisappear { model.inputToSend = nil }
        .onChange(of: query) { selectedID = results.first?.id }
    }

    // MARK: - Subviews

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(sending.map { "Send \($0.noun) to\u{2026}" } ?? "Run a script\u{2026}", text: $query)
                .textFieldStyle(.plain)
                .font(.title3)
                .focused($isSearching)
                .accessibilityLabel(sending.map { "Search scripts to send \($0.noun) to" } ?? "Search scripts to run")
                .onSubmit(runSelected)
                .onKeyPress(.downArrow) { move(by: 1) }
                .onKeyPress(.upArrow) { move(by: -1) }
        }
        .padding(14)
    }

    private var resultList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(results) { script in
                        row(script).id(script.id)
                    }
                }
                .padding(8)
            }
            .onChange(of: selectedID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }

    private func row(_ script: Script) -> some View {
        let isSelected = script.id == selectedID
        return Button { choose(script) } label: { rowLabel(script, isSelected: isSelected) }
            .buttonStyle(.plain)
            .accessibilityHint(hint(for: script))
    }

    private func rowLabel(_ script: Script, isSelected: Bool) -> some View {
        HStack(spacing: 10) {
            icon(for: script).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(script.displayName).font(.body.weight(.medium))
                    if model.favorites.contains(script.id) { Image(systemName: "star.fill").font(.caption2).foregroundStyle(Theme.sparkle) }
                    if !quick.isListed(script) { Badge("Adds to your list", tint: Theme.secondary) }
                }
                if let subtitle = script.subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if isSelected { Image(systemName: "return").foregroundStyle(.secondary).accessibilityHidden(true) }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isSelected ? Theme.sparkle.highlight : .clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
    }

    @ViewBuilder private func icon(for script: Script) -> some View {
        if let category = script.builtIn?.category {
            BuiltInIcon(category: category, size: 26)
        } else {
            Image(systemName: script.isRequest ? "paperplane" : "terminal")
                .frame(width: 26, height: 26)
                .foregroundStyle(.secondary)
        }
    }

    private var emptyState: some View {
        Group {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                ContentUnavailableView(
                    "Run anything", systemImage: "bolt",
                    description: Text("Type to search your scripts and all \(Toolbox.scripts.count) built-ins. What you run shows up here.")
                )
            } else {
                ContentUnavailableView.search(text: query)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var footer: some View {
        HStack {
            Text("\u{21A9} \(sending == nil ? "runs" : "sends") \u{00B7} \u{2191}\u{2193} chooses \u{00B7} esc closes").font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(footnote).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var footnote: String {
        switch sending {
        case .text(let piped): return "Sends the text from \(piped.source) to a new tab. Text tools read it instead of the clipboard."
        case .files: return "A form gets the file in its file field; other scripts get the paths as arguments."
        case nil: break
        }
        return "A script that needs something typed is selected in the list instead."
    }

    // MARK: - Actions

    private func hint(for script: Script) -> String {
        switch (quick.isListed(script), sending == nil) {
        case (true, true): "Runs it"
        case (true, false): "Sends \(sending?.noun ?? "it") to it"
        case (false, true): "Adds it to your list, then runs it"
        case (false, false): "Adds it to your list, then sends \(sending?.noun ?? "it") to it"
        }
    }

    private func choose(_ script: Script) {
        if let sending { model.send(sending, to: script) } else { model.quickRun(script) }
    }

    private func runSelected() {
        if let script = results.first(where: { $0.id == selectedID }) ?? results.first { choose(script) }
    }

    private func move(by step: Int) -> KeyPress.Result {
        let ids = results.map(\.id)
        guard !ids.isEmpty else { return .handled }
        let current = selectedID.flatMap(ids.firstIndex(of:)) ?? 0
        selectedID = ids[(current + step + ids.count) % ids.count]
        return .handled
    }
}
