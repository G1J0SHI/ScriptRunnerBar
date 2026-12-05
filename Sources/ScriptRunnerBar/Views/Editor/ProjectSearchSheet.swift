import ScriptRunnerBarCore
import SwiftUI

/// Search, and optionally replace, across every script and the helper files they source (⇧⌘F).
struct ProjectSearchSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var replacement = ""
    @State private var options = SearchOptions(query: "")
    @State private var matches: [SearchMatch] = []
    @State private var excluded: Set<String> = []
    @State private var message: String?
    @State private var isConfirmingReplace = false
    @State private var isReplacing = false

    private var chosen: [SearchMatch] { matches.filter { !excluded.contains($0.id) } }
    private var lineCount: Int { Set(chosen.map { "\($0.path):\($0.line)" }).count }

    var body: some View {
        VStack(spacing: 0) {
            controls
            Divider()
            results
            Divider()
            footer
        }
        .frame(minWidth: 720, minHeight: 460)
        .onAppear {
            query = model.searchSeed
            if !query.isEmpty { options.matchesWholeWords = true; search() }
        }
        .confirmationDialog("Replace in \(lineCount) line\(lineCount == 1 ? "" : "s")?", isPresented: $isConfirmingReplace, titleVisibility: .visible) {
            Button("Replace") { replace() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Each changed file is saved to its version history first, so you can go back from the editor\u{2019}s History.")
        }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            HStack {
                TextField("Search all scripts", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(search)
                    .accessibilityLabel("Search text")
                Toggle("Aa", isOn: $options.isCaseSensitive).help("Match case")
                Toggle("Word", isOn: $options.matchesWholeWords).help("Whole words only")
                Toggle(".*", isOn: $options.isRegex).help("Regular expression")
                Button("Search", action: search).keyboardShortcut(.defaultAction)
            }
            HStack {
                TextField("Replace with", text: $replacement).textFieldStyle(.roundedBorder).accessibilityLabel("Replacement text")
                Button("Replace\u{2026}") { isConfirmingReplace = true }
                    .disabled(chosen.isEmpty || isReplacing)
            }
        }
        .toggleStyle(.button)
        .padding(12)
        .onChange(of: options) { search() }
    }

    @ViewBuilder
    private var results: some View {
        if matches.isEmpty {
            ContentUnavailableView(message ?? "Search your scripts", systemImage: "magnifyingglass",
                                   description: Text("Helper files that scripts source are searched too."))
        } else {
            List {
                ForEach(Dictionary(grouping: matches, by: \.path).keys.sorted(), id: \.self) { path in
                    Section((path as NSString).abbreviatingWithTildeInPath) {
                        ForEach(matches.filter { $0.path == path }) { match in row(match) }
                    }
                }
            }
        }
    }

    private func row(_ match: SearchMatch) -> some View {
        HStack(spacing: 8) {
            Toggle("Include", isOn: Binding(get: { !excluded.contains(match.id) }, set: { include in
                if include { excluded.remove(match.id) } else { excluded.insert(match.id) }
            }))
            .labelsHidden()
            Text("\(match.line)").monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
            highlighted(match).font(.system(.callout, design: .monospaced)).lineLimit(1)
            Spacer()
            Button("Open") { model.openMatch(match) }.buttonStyle(.borderless)
        }
        .accessibilityElement(children: .combine)
    }

    /// The line with the matched text in bold, leading indentation dropped so more of it fits.
    private func highlighted(_ match: SearchMatch) -> Text {
        let ns = match.lineText as NSString
        let location = min(match.column - 1, ns.length), length = min(match.length, ns.length - location)
        let before = String(ns.substring(to: location).drop { $0 == " " || $0 == "\t" })
        let found = Text(ns.substring(with: NSRange(location: location, length: length))).bold().foregroundStyle(Theme.sparkle)
        return Text("\(before)\(found)\(ns.substring(from: location + length))")
    }

    private var footer: some View {
        HStack {
            Text(summary).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
        }
        .padding(12)
    }

    private var summary: String {
        if let message, !matches.isEmpty { return message }
        let files = Set(matches.map(\.path)).count
        return matches.isEmpty ? "" : "\(matches.count) match\(matches.count == 1 ? "" : "es") in \(files) file\(files == 1 ? "" : "s")"
    }

    private func search() {
        options.query = query
        excluded = []
        guard !query.isEmpty else {
            matches = []
            message = nil
            return
        }
        do {
            matches = try ProjectSearch.search(options, in: ProjectSearch.files(for: model.scripts))
            message = matches.isEmpty ? "No matches" : nil
        } catch {
            matches = []
            message = error.localizedDescription
        }
    }

    private func replace() {
        isReplacing = true
        defer { isReplacing = false }
        do {
            let report = try ProjectSearch.replace(options, with: replacement, matches: matches, only: Set(chosen.map(\.id)), history: .standard)
            model.reloadScripts()
            search()
            let skipped = report.skipped.isEmpty ? "" : " \(report.skipped.count) changed since the search and were left alone."
            message = "Replaced \(report.replacements) in \(report.filesChanged) file\(report.filesChanged == 1 ? "" : "s").\(skipped)"
        } catch {
            message = error.localizedDescription
        }
    }
}
