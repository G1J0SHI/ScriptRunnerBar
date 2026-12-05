import ScriptRunnerBarCore
import SwiftUI

/// The result of checking a script's syntax: what is wrong and where, each one a button that jumps to its line.
struct IssuesPanel: View {
    let report: SyntaxReport?
    let isChecking: Bool
    let onSelect: (Int) -> Void

    var body: some View {
        if let report, !report.issues.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(report.issues.enumerated()), id: \.offset) { _, issue in
                        Button {
                            if let line = issue.line { onSelect(line) }
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle(issue.severity == .error ? Theme.failure : Theme.warning)
                                Text(issue.line.map { "Line \($0)" } ?? "\u{2014}").monospacedDigit().foregroundStyle(.secondary)
                                Text(issue.message).lineLimit(2)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                            .padding(.vertical, 3)
                        }
                        .buttonStyle(.plain)
                        .disabled(issue.line == nil)
                        .accessibilityLabel("\(issue.severity.rawValue)\(issue.line.map { " on line \($0)" } ?? ""): \(issue.message)")
                        .accessibilityHint(issue.line == nil ? "" : "Goes to the line")
                    }
                }
            }
            .frame(maxHeight: 110)
            .fixedSize(horizontal: false, vertical: true)
            .editorBanner(tint: report.issues.contains { $0.severity == .error } ? Theme.failure : Theme.warning)
        }
    }
}

/// The syntax check result for the toolbar: an icon and a few words.
struct CheckStatus: View {
    let report: SyntaxReport?
    let isChecking: Bool

    var body: some View {
        if isChecking {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Checking\u{2026}").font(.callout).foregroundStyle(.secondary)
            }
        } else if let report {
            status(for: report)
                .font(.callout)
                .labelStyle(.titleAndIcon)
                .help(report.note ?? "")
        }
    }

    @ViewBuilder private func status(for report: SyntaxReport) -> some View {
        if !report.wasChecked {
            Label("Not checked", systemImage: "questionmark.circle").foregroundStyle(.secondary)
        } else {
            let errors = report.issues.filter { $0.severity == .error }.count
            let warnings = report.issues.count - errors
            if errors > 0 {
                Label("\(errors) error\(errors == 1 ? "" : "s")", systemImage: "xmark.octagon.fill").foregroundStyle(Theme.failure)
            } else if warnings > 0 {
                Label("\(warnings) warning\(warnings == 1 ? "" : "s")", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning)
            } else {
                Label("No problems", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.success)
            }
        }
    }
}
