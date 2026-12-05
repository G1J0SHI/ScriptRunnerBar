import ScriptRunnerBarCore
import SwiftUI

/// The output of a script's earlier runs: read one, search them all, or see what changed since the run before.
struct PastRunsSheet: View {
    let script: Script
    @Environment(\.dismiss) private var dismiss
    @State private var logs: [RunLog] = []
    @State private var selection: RunLog.ID?
    @State private var query = ""
    @State private var showsChanges = false

    private let store = RunLogStore.standard
    private var selected: RunLog? { logs.first { $0.id == selection } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Search all runs of \(script.displayName)", text: $query).textFieldStyle(.roundedBorder).accessibilityLabel("Search past runs")
                Toggle("Show changes", isOn: $showsChanges).toggleStyle(.button).help("What differs from the run before this one")
                    .disabled(selected.flatMap(store.diffAgainstPrevious) == nil)
            }
            .padding(12)
            Divider()
            HStack(spacing: 0) {
                list.frame(width: 230)
                Divider()
                content
            }
            Divider()
            HStack {
                Text("Output is kept on this Mac, the last \(RunLogStore.defaultKeep) runs, with secrets hidden.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(minWidth: 760, minHeight: 440)
        .onAppear {
            logs = store.logs(for: script.id)
            selection = logs.first?.id
        }
    }

    private var list: some View {
        List(selection: $selection) {
            if logs.isEmpty { Text("No saved runs yet.").foregroundStyle(.secondary) }
            ForEach(logs) { log in
                VStack(alignment: .leading, spacing: 2) {
                    Text(log.date.formatted(date: .abbreviated, time: .standard)).font(.callout)
                    Text("\(log.outcome.statusDescription) \u{00B7} \(RunDuration.string(from: log.duration))").font(.caption).foregroundStyle(.secondary)
                }
                .tag(log.id)
            }
        }
    }

    @ViewBuilder private var content: some View {
        if !query.isEmpty {
            let found = store.search(query, scriptPath: script.id)
            if found.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                List(Array(found.enumerated()), id: \.offset) { _, hit in
                    Button {
                        selection = hit.log.id
                        query = ""
                    } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(hit.log.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary).frame(width: 130, alignment: .leading)
                            Text("\(hit.line)").monospacedDigit().foregroundStyle(.tertiary).frame(width: 36, alignment: .trailing)
                            Text(hit.text).font(.system(.callout, design: .monospaced)).lineLimit(1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        } else if let selected {
            VStack(spacing: 0) {
                RunInputView(log: selected).frame(maxWidth: .infinity, alignment: .leading).padding(8)
                Divider()
                if showsChanges, let diff = store.diffAgainstPrevious(selected) {
                    DiffLinesView(lines: diff)
                } else {
                    ScrollView([.horizontal, .vertical]) {
                        Text(store.output(of: selected)).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                            .fixedSize().frame(maxWidth: .infinity, alignment: .leading).padding(8)
                    }
                }
            }
        } else {
            ContentUnavailableView("No run selected", systemImage: "clock.arrow.circlepath")
        }
    }
}
