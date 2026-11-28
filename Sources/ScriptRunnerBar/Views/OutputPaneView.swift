import ScriptRunnerBarCore
import SwiftUI

struct OutputPaneView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            if !model.tabs.isEmpty {
                TabBarView()
                Divider()
            }

            Group {
                if let tab = model.selectedTab {
                    VStack(spacing: 0) {
                        RunHeaderView(tab: tab)
                        Divider()
                        OutputTextView(tab: tab)
                    }
                } else {
                    ContentUnavailableView {
                        Label("No output yet", systemImage: "terminal")
                    } description: {
                        Text("Pick a script and press Return to run it. Its output appears here, one tab per run.")
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))
        }
    }
}

/// What ran and how it's going; kept out of the text so copying stays plain.
private struct RunHeaderView: View {
    let tab: OutputTab
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tab.command)
                    .font(.system(size: 11, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Text(tab.detailLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            status
            actions
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4))
    }

    /// Ticks while running, so a long run visibly isn't stuck.
    @ViewBuilder
    private var status: some View {
        if tab.isFinished {
            statusLabel(tab.statusDescription)
        } else {
            TimelineView(.periodic(from: tab.startedAt, by: 1)) { context in
                statusLabel("Running \(RunDuration.string(from: context.date.timeIntervalSince(tab.startedAt)))")
            }
        }
    }

    private func statusLabel(_ text: String) -> some View {
        Label(text, systemImage: tab.statusSymbol)
            .font(.caption.monospacedDigit())
            .foregroundStyle(tab.statusColor)
    }

    private var actions: some View {
        HStack(spacing: 2) {
            if tab.isFinished {
                headerButton(.runAgain, symbol: "arrow.clockwise", enabled: model.canRunAgain(tab)) {
                    model.runAgain(tab)
                }
            } else {
                headerButton(title: "Stop", symbol: "stop.fill", help: "Stop this run", enabled: true) {
                    model.stop(tab)
                }
            }
            headerButton(.copyOutput, symbol: "doc.on.doc", enabled: true) { model.copySelectedTabOutput() }
            headerButton(.saveOutput, symbol: "square.and.arrow.down", enabled: true) { model.saveSelectedTabOutput() }
        }
        .controlSize(.small)
    }

    private func headerButton(
        _ action: AppAction, symbol: String, enabled: Bool, perform: @escaping () -> Void
    ) -> some View {
        headerButton(title: action.title, symbol: symbol, help: action.tooltip, enabled: enabled, perform: perform)
    }

    private func headerButton(
        title: String, symbol: String, help: String, enabled: Bool, perform: @escaping () -> Void
    ) -> some View {
        Button(action: perform) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(width: 22, height: 18)
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
        .help(help)
    }
}

/// Follows the bottom as output arrives, unless you've scrolled up.
private struct OutputTextView: View {
    let tab: OutputTab

    var body: some View {
        ScrollView {
            Text(tab.displayText)
                .font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
        }
        // Bottom-anchored for scrolling only: short output still sits at the top.
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        .defaultScrollAnchor(.top, for: .alignment)
        // Fresh scroll state per tab.
        .id(tab.id)
    }
}

private struct TabBarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(model.tabs) { tab in
                    TabItemView(tab: tab, isSelected: tab.id == model.selectedTab?.id)
                }
            }
            .padding(.horizontal, 8)
        }
        .frame(height: 30)
    }
}

private struct TabItemView: View {
    let tab: OutputTab
    let isSelected: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 4) {
            // Hidden from VoiceOver: the button's label already says the status.
            Image(systemName: tab.statusSymbol)
                .foregroundStyle(tab.statusColor)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 12, height: 12)
                .accessibilityHidden(true)

            Button(tab.title) { model.select(tab) }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .help("\(tab.title) \u{2014} \(tab.statusDescription)")
                .accessibilityLabel(tab.accessibilityTitle)

            Button { model.close(tab) } label: {
                Label("Close \(tab.title)", systemImage: "xmark")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 9, weight: .medium))
            }
            .buttonStyle(.plain)
            .frame(width: 14)
            .help("Close tab")
        }
        .padding(.leading, 8)
        .padding(.trailing, 6)
        .padding(.vertical, 3)
        .background(
            isSelected ? Color.accentColor.opacity(0.25) : .clear,
            in: RoundedRectangle(cornerRadius: 6)
        )
    }
}
