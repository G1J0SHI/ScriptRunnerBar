import ScriptRunnerBarCore
import SwiftUI

/// Every saved version of a script, a diff of the chosen one against the text in the editor, and Restore.
struct VersionHistorySheet: View {
    let script: Script
    let currentText: String
    let onRestore: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var versions: [ScriptVersion] = []
    @State private var selection: ScriptVersion.ID?
    @State private var chosenText: String?

    private let store = VersionStore.standard

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                versionList.frame(width: 210)
                Divider()
                diffPane
            }
            Divider()
            HStack {
                Text("Versions are kept on this Mac each time you save.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Restore This Version") {
                    if let chosenText { onRestore(chosenText) }
                    dismiss()
                }
                .disabled(chosenText == nil || chosenText == currentText)
                .help("Puts this version in the editor. Save to keep it.")
            }
            .padding(12)
        }
        .frame(minWidth: 720, minHeight: 420)
        .onAppear(perform: load)
        .onChange(of: selection) { _, id in chosenText = versions.first { $0.id == id }.flatMap { try? store.contents(of: $0) } }
    }

    private var versionList: some View {
        List(selection: $selection) {
            if versions.isEmpty {
                Text("No saved versions yet.\nThey appear after you save.").foregroundStyle(.secondary).font(.callout)
            }
            ForEach(versions) { version in
                VStack(alignment: .leading, spacing: 2) {
                    Text(version.date.formatted(date: .abbreviated, time: .standard)).font(.callout)
                    Text(ByteCountFormatter.string(fromByteCount: Int64(version.byteCount), countStyle: .file))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .tag(version.id)
            }
        }
    }

    private var diffPane: some View {
        Group {
            if let chosenText {
                let lines = LineDiff.diff(old: chosenText, new: currentText)
                if LineDiff.hasChanges(lines) {
                    ScrollView([.horizontal, .vertical]) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in DiffRow(line: line) }
                        }
                        .padding(8)
                    }
                    .accessibilityLabel("Changes from this version to the current text")
                } else {
                    ContentUnavailableView("Same as the editor", systemImage: "equal.circle")
                }
            } else {
                ContentUnavailableView("Choose a version", systemImage: "clock.arrow.circlepath",
                                       description: Text("Red lines are in that version only; green lines are only in the editor."))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func load() {
        versions = store.versions(for: script.id)
        selection = versions.first?.id
    }
}

private struct DiffRow: View {
    let line: DiffLine

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(line.oldNumber.map(String.init) ?? "").frame(width: 34, alignment: .trailing).foregroundStyle(.tertiary)
            Text(line.newNumber.map(String.init) ?? "").frame(width: 34, alignment: .trailing).foregroundStyle(.tertiary)
            Text(marker).frame(width: 12)
            Text(line.text.isEmpty ? " " : line.text).fixedSize()
            Spacer(minLength: 0)
        }
        .font(.system(.callout, design: .monospaced))
        .padding(.vertical, 1)
        .background(background)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(accessibilityKind) \(line.text)")
    }

    private var marker: String {
        switch line.kind {
        case .same: " "
        case .added: "+"
        case .removed: "\u{2212}"
        }
    }

    private var accessibilityKind: String {
        switch line.kind {
        case .same: "Unchanged"
        case .added: "Only in the editor"
        case .removed: "Only in that version"
        }
    }

    private var background: Color {
        switch line.kind {
        case .same: .clear
        case .added: Theme.success.highlight
        case .removed: Theme.failure.highlight
        }
    }
}
