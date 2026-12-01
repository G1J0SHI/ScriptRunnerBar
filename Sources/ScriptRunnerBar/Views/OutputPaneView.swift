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
    @State private var isChoosingRepeat = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tab.command)
                    .font(.subheadline.monospaced())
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
    }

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
            if tab.runNumber > 1, tab.isFinished {
                Badge(tab.changedLines.isEmpty ? "No changes" : "\(tab.changedLines.count) changed", tint: tab.changedLines.isEmpty ? .secondary : .orange)
                    .help("Lines that weren\u{2019}t in the previous run are highlighted")
            }
            Label(text, systemImage: tab.statusSymbol)
                .font(.caption.monospacedDigit())
                .foregroundStyle(tab.statusColor)
        }
    }

    private var actions: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 6) {
                if tab.isFinished, tab.nextRunAt == nil {
                    headerButton(.runAgain, symbol: "arrow.clockwise", enabled: model.canRunAgain(tab)) {
                        model.runAgain(tab)
                    }
                } else {
                    headerButton(
                        title: "Stop", symbol: "stop.fill",
                        help: tab.isRepeating ? "Stop this run and stop repeating" : "Stop this run", enabled: true
                    ) {
                        model.stop(tab)
                    }
                }
                repeatButton
                headerButton(.findInOutput, symbol: "magnifyingglass", enabled: true) { AppAction.findInOutput.perform(in: model) }
                headerButton(.copyOutput, symbol: "doc.on.doc", enabled: true) { model.copySelectedTabOutput() }
                headerButton(.saveOutput, symbol: "square.and.arrow.down", enabled: true) { model.saveSelectedTabOutput() }
            }
        }
        .buttonStyle(.glass)
        .controlSize(.small)
    }

    private var repeatButton: some View {
        headerButton(
            title: "Repeat",
            symbol: tab.isRepeating ? "repeat.circle.fill" : "repeat",
            help: tab.isRepeating
                ? "Repeating every \(RunDuration.string(from: tab.repeatInterval ?? 0)); lines that change are highlighted"
                : "Run this again every few seconds, highlighting what changes",
            enabled: true
        ) { isChoosingRepeat = true }
            // A Button + popover, not a Menu: AppKit draws a Menu's label at its own size.
            .popover(isPresented: $isChoosingRepeat, arrowEdge: .bottom) {
                Picker("Repeat", selection: Binding(get: { tab.repeatInterval }, set: { interval in
                    model.setRepeat(tab, every: interval)
                    isChoosingRepeat = false
                })) {
                    Text("Run Once").tag(TimeInterval?.none)
                    ForEach(AppModel.repeatChoices, id: \.self) { seconds in
                        Text("Every \(RunDuration.string(from: seconds))").tag(TimeInterval?.some(seconds))
                    }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                .disabled(!model.canRunAgain(tab))
                .padding(14)
            }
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
            IconLabel(title, systemImage: symbol)
        }
        .disabled(!enabled)
        .help(help)
    }
}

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
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .padding(10)
                .transition(.opacity)
                .help("Scroll to the newest output")
            }
        }
        .animation(.easeOut(duration: 0.15), value: isAtBottom)
        .onChange(of: tab.id) { isAtBottom = true }
    }
}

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
                IconLabel(isSecret ? "Show Typing" : "Hide Typing", systemImage: isSecret ? "eye.slash" : "eye")
            }
            .toggleStyle(.button)
            .buttonStyle(.glass)
            .help(isSecret ? "Show what you type" : "Hide what you type, for passwords")

            Button("End Input") { tab.endInput() }
                .buttonStyle(.glass)
                .help("Tell the script there\u{2019}s no more input, like Control-D in Terminal")
        }
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .floatingGlass()
        .padding(8)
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
            GlassEffectContainer(spacing: 4) {
                HStack(spacing: 4) {
                    ForEach(model.tabs) { tab in
                        TabItemView(tab: tab, isSelected: tab.id == model.selectedTab?.id)
                    }
                }
            }
            .padding(.horizontal, 8)
        }
        .frame(height: 38)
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
                .font(.footnote.weight(.semibold))
                .frame(width: 12, height: 12)
                .accessibilityHidden(true)

            Button(tab.title) { model.select(tab) }
                .buttonStyle(.plain)
                .font(.subheadline)
                .help("\(tab.title) \u{2014} \(tab.statusDescription)")
                .accessibilityLabel(tab.accessibilityTitle)

            Button { model.close(tab) } label: {
                Label("Close \(tab.title)", systemImage: "xmark")
                    .labelStyle(.iconOnly)
                    .font(.caption2.weight(.medium))
            }
            .buttonStyle(.plain)
            .frame(width: 14)
            .help("Close tab")
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .padding(.vertical, 5)
        .glassEffect(isSelected ? .regular.tint(.accentColor.opacity(0.3)).interactive() : .identity, in: .capsule)
    }
}
