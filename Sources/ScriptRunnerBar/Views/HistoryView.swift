import ScriptRunnerBarCore
import SwiftUI

// MARK: - HistoryView

/// Every saved run, newest first by day. Open one to see what went in and what came out.
struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var isConfirmingClear = false

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.runLogs.isEmpty {
                emptyState
            } else if model.visibleRunLogs.isEmpty {
                ContentUnavailableView.search(text: model.filter)
            } else {
                list
            }
        }
        .clearHistoryConfirmation(isPresented: $isConfirmingClear, model: model)
    }

    private var countText: String {
        let total = model.runLogs.count
        if model.isFiltering { return "\(model.visibleRunLogs.count) of \(total) runs" }
        return total == 1 ? "1 run" : "\(total) runs"
    }

    // MARK: - Subviews

    private var header: some View {
        HStack {
            Text(countText)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Clear History\u{2026}", systemImage: "trash", role: .destructive) { isConfirmingClear = true }
                .buttonStyle(.glass)
                .disabled(model.runLogs.isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    private var list: some View {
        List {
            ForEach(DayGrouping.group(model.visibleRunLogs, date: \.date)) { day in
                Section(day.title) {
                    ForEach(day.items, id: \.uniqueID) { HistoryRow(log: $0) }
                }
            }
        }
        .listStyle(.inset)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Nothing has run yet", systemImage: "clock.arrow.circlepath")
        } description: {
            Text("Every run shows up here, newest first, with the input it got and the output it printed.")
        }
    }
}

// MARK: - HistoryRow

private struct HistoryRow: View {
    let log: RunLog
    @Environment(AppModel.self) private var model
    @State private var isExpanded = false
    @State private var output: String?
    @State private var didCopy = false

    private var script: Script? { model.script(id: log.scriptPath) }
    private var name: String { model.historyName(of: log) }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) { details } label: { summary }
            .contextMenu {
                Button("Remove from History", role: .destructive) { model.removeRun(log) }
                if let script {
                    Divider()
                    ScriptContextMenu(script: script)
                }
            }
            .task(id: isExpanded) {
                if isExpanded, output == nil { output = await Task.detached { [log] in RunLogStore.standard.output(of: log) }.value }
            }
    }

    // MARK: - Subviews

    private var summary: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Image(systemName: log.outcome.symbol).foregroundStyle(log.outcome.color).accessibilityHidden(true)
                    Text(name).font(.body.weight(.medium)).lineLimit(1)
                }
                Text(
                    "\(log.date.formatted(date: .omitted, time: .shortened)) \u{00B7} \(log.outcome.statusDescription) "
                        + "\u{00B7} \(RunDuration.string(from: log.duration))"
                )
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                if !log.arguments.isEmpty {
                    Text(log.arguments)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            Button("Run Again", systemImage: "arrow.clockwise") { model.rerun(log) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .disabled(script == nil || script.map(model.isRunning) == true)
                .help("Run it again with the same input")
        }
        .padding(.vertical, 2)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            RunInputView(log: log)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Output").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Button(didCopy ? "Copied" : "Copy") {
                        SystemActions.copyToClipboard(output ?? "")
                        didCopy = true
                    }
                    .buttonStyle(.borderless)
                    .disabled(output?.isEmpty != false)
                    .task(id: didCopy) {
                        guard didCopy else { return }
                        try? await Task.sleep(for: .seconds(1.5))
                        didCopy = false
                    }
                }
                GroupBox {
                    ScrollView {
                        Text(output.map { $0.isEmpty ? "(no output)" : $0 } ?? "Loading\u{2026}")
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 220)
                }
            }
        }
        .padding(.vertical, 6)
    }
}

// MARK: - Clearing

extension View {
    func clearHistoryConfirmation(isPresented: Binding<Bool>, model: AppModel) -> some View {
        confirmationDialog("Clear all history?", isPresented: isPresented, titleVisibility: .visible) {
            Button("Clear History", role: .destructive) { model.clearHistory() }
        } message: {
            Text("This deletes \(model.runLogs.count) saved runs, with their input and output, from this Mac. Your scripts and favorites are not touched.")
        }
    }
}

// MARK: - RunInputView

/// What a run was given: its arguments, and any text it read on standard input.
struct RunInputView: View {
    let log: RunLog

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Input").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            if log.arguments.isEmpty, log.input == nil {
                Text("None").foregroundStyle(.secondary)
            }
            if !log.arguments.isEmpty {
                Text(log.arguments)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
            }
            if let input = log.input {
                Text("Standard input from \(log.inputSource ?? "another run")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(input.prefix(2_000))
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(8)
            }
        }
    }
}
