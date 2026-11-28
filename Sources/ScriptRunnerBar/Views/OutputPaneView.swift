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
                        OutputBody(tab: tab)
                        if tab.acceptsInput {
                            Divider()
                            InputBar(tab: tab)
                        }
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
        if let nextRunAt = tab.nextRunAt {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                statusLabel("\(tab.statusDescription) \u{00B7} next in \(RunDuration.string(from: max(0, nextRunAt.timeIntervalSince(context.date))))")
            }
        } else if tab.isFinished {
            statusLabel(tab.statusDescription)
        } else {
            TimelineView(.periodic(from: tab.startedAt, by: 1)) { context in
                statusLabel("Running \(RunDuration.string(from: context.date.timeIntervalSince(tab.startedAt)))")
            }
        }
    }

    private func statusLabel(_ text: String) -> some View {
        HStack(spacing: 6) {
            if tab.isRepeating, tab.runNumber > 1, tab.isFinished {
                Badge(tab.changedLines.isEmpty ? "No changes" : "\(tab.changedLines.count) changed", tint: tab.changedLines.isEmpty ? .secondary : .orange)
                    .help("Lines that weren\u{2019}t in the previous run are highlighted")
            }
            Label(text, systemImage: tab.statusSymbol)
                .font(.caption.monospacedDigit())
                .foregroundStyle(tab.statusColor)
        }
    }

    private var actions: some View {
        HStack(spacing: 2) {
            if tab.isFinished && tab.nextRunAt == nil {
                headerButton(.runAgain, symbol: "arrow.clockwise", enabled: model.canRunAgain(tab)) {
                    model.runAgain(tab)
                }
            } else {
                headerButton(title: "Stop", symbol: "stop.fill", help: tab.isRepeating ? "Stop this run and stop repeating" : "Stop this run", enabled: true) {
                    model.stop(tab)
                }
            }
            repeatMenu
            headerButton(.findInOutput, symbol: "magnifyingglass", enabled: true) { AppAction.findInOutput.perform(in: model) }
            headerButton(.copyOutput, symbol: "doc.on.doc", enabled: true) { model.copySelectedTabOutput() }
            headerButton(.saveOutput, symbol: "square.and.arrow.down", enabled: true) { model.saveSelectedTabOutput() }
        }
        .controlSize(.small)
    }

    private var repeatMenu: some View {
        Menu {
            Picker("Repeat", selection: Binding(get: { tab.repeatInterval }, set: { model.setRepeat(tab, every: $0) })) {
                Text("Run Once").tag(TimeInterval?.none)
                ForEach(AppModel.repeatChoices, id: \.self) { seconds in
                    Text("Every \(RunDuration.string(from: seconds))").tag(TimeInterval?.some(seconds))
                }
            }
            .pickerStyle(.inline)
            .disabled(!model.canRunAgain(tab))
        } label: {
            Label("Repeat", systemImage: tab.isRepeating ? "repeat.circle.fill" : "repeat")
                .labelStyle(.iconOnly)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 26, height: 18)
        .help(tab.isRepeating ? "Repeating every \(RunDuration.string(from: tab.repeatInterval ?? 0)); lines that change are highlighted" : "Run this again every few seconds, highlighting what changes")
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

/// The output, with a button back to the newest line after scrolling up.
private struct OutputBody: View {
    let tab: OutputTab
    @AppStorage(AppSettings.fontSizeKey) private var fontSize = AppSettings.defaultFontSize
    @State private var isAtBottom = true
    @State private var scrollToEndRequest = 0

    var body: some View {
        OutputTextView(
            tab: tab, pieceCount: tab.pieces.count, generation: tab.generation, changedLines: tab.changedLines,
            fontSize: fontSize, scrollToEndRequest: scrollToEndRequest, isAtBottom: $isAtBottom
        )
        .overlay(alignment: .bottomTrailing) {
            if !isAtBottom {
                Button {
                    scrollToEndRequest += 1
                } label: {
                    Label("Jump to Latest", systemImage: "arrow.down.to.line")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(.separator))
                }
                .buttonStyle(.plain)
                .padding(10)
                .transition(.opacity)
                .help("Scroll to the newest output")
            }
        }
        .animation(.easeOut(duration: 0.15), value: isAtBottom)
        // A new tab starts at the bottom.
        .onChange(of: tab.id) { isAtBottom = true }
    }
}

/// Typing for a script that reads input, as in Terminal. Return sends the line.
private struct InputBar: View {
    let tab: OutputTab
    @State private var line = ""
    @State private var isSecret = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Group {
                if isSecret {
                    SecureField("Hidden input, then Return", text: $line)
                } else {
                    TextField("Input for the script, then Return", text: $line)
                }
            }
            .textFieldStyle(.plain)
            .font(.system(.callout, design: .monospaced))
            .focused($isFocused)
            .onSubmit(send)
            .accessibilityLabel("Input for \(tab.title)")

            Toggle(isOn: $isSecret) {
                Label(isSecret ? "Show Typing" : "Hide Typing", systemImage: isSecret ? "eye.slash" : "eye")
            }
            .toggleStyle(.button)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help(isSecret ? "Show what you type" : "Hide what you type, for passwords")

            Button("End Input") { tab.endInput() }
                .controlSize(.small)
                .help("Tell the script there\u{2019}s no more input, like Control-D in Terminal")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.4))
    }

    private func send() {
        tab.send(line, isSecret: isSecret)
        line = ""
        isFocused = true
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
