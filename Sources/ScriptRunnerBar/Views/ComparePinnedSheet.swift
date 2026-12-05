import ScriptRunnerBarCore
import SwiftUI

/// What changed between the pinned output and the run on screen.
struct ComparePinnedSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            if let comparison = model.comparison {
                let lines = LineDiff.diff(old: comparison.pinned.outputText, new: comparison.current.outputText)
                let changed = lines.filter { $0.kind != .same }.count
                header(comparison.pinned, comparison.current, changed: changed)
                Divider()
                if changed == 0 {
                    ContentUnavailableView("Same output", systemImage: "equal.circle", description: Text("Both runs printed exactly the same."))
                } else {
                    DiffLinesView(lines: lines)
                }
                Divider()
                footer(lines: lines, changed: changed)
            } else {
                ContentUnavailableView("Nothing to compare", systemImage: "pin.slash", description: Text("Pin a finished run, then open another one."))
            }
        }
        .frame(minWidth: 720, minHeight: 440)
    }

    private func header(_ pinned: OutputTab, _ current: OutputTab, changed: Int) -> some View {
        HStack(spacing: 12) {
            Label("Pinned: \(pinned.title)", systemImage: "pin.fill").foregroundStyle(Theme.failure)
            Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
            Label("This run: \(current.title)", systemImage: "play.fill").foregroundStyle(Theme.success)
            Spacer()
            Badge(changed == 0 ? "No changes" : "\(changed) changed", tint: changed == 0 ? .secondary : Theme.sparkle)
        }
        .font(.callout)
        .padding(12)
    }

    private func footer(lines: [DiffLine], changed: Int) -> some View {
        HStack {
            Text("Red lines are only in the pinned output; green lines are only in this run.").font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button("Copy as Diff") { SystemActions.copyToClipboard(LineDiff.unified(lines)) }
                .disabled(changed == 0)
            Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
        }
        .padding(12)
    }
}
