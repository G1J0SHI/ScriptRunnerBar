import ScriptRunnerBarCore
import SwiftUI

/// One run's output. Each run gets its own tab, so concurrent runs never
/// interleave; Run Again and repeats rerun in place and show what changed.
@Observable
@MainActor
final class OutputTab: Identifiable {
    struct Piece {
        let text: String
        let style: ANSIStyle
    }

    static let renderLimit = 2_000_000
    static let storedLimit = 20_000_000

    private static let timeFormat = Date.VerbatimFormatStyle(
        format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
        timeZone: .autoupdatingCurrent, calendar: .autoupdatingCurrent
    )

    private static let dimStyle: ANSIStyle = {
        var style = ANSIStyle.plain
        style.isDim = true
        return style
    }()

    let id = UUID()
    let command: String
    let shebang: String?
    let scriptID: Script.ID
    let arguments: String
    let workingDirectory: URL
    let piped: PipedOutput?
    private let scriptName: String
    let scriptDisplayName: String
    private(set) var startedAt = Date()
    private var stored = BoundedText(limit: OutputTab.storedLimit)
    private var terminal = TerminalBuffer()
    private var inputHistory = InputHistory()
    var text: String { stored.value + terminal.tailText }
    var discardedCount: Int { stored.discardedCount }
    private(set) var pieces: [Piece] = []
    private(set) var tail: [Piece] = []
    private(set) var tailVersion = 0
    private(set) var generation = 0
    private(set) var omittedCount = 0
    private var displayedCount = 0
    private(set) var outcome: RunOutcome?
    private(set) var previousOutcome: RunOutcome?
    private(set) var duration: TimeInterval?

    // MARK: - Repeating

    var repeatInterval: TimeInterval?
    private(set) var runNumber = 1
    var nextRunAt: Date?
    private(set) var changedLines: [Int] = []
    private var outputBeforeSummary = ""
    private var previousOutput: String?

    @ObservationIgnored weak var run: ScriptRun?

    init(script: Script, arguments: String, piped: PipedOutput? = nil) {
        let path = script.url.abbreviatedPath
        let trimmedArguments = arguments.trimmingCharacters(in: .whitespaces)
        command = trimmedArguments.isEmpty ? path : "\(path) \(trimmedArguments)"
        shebang = script.shebang
        scriptID = script.id
        workingDirectory = script.workingDirectory
        scriptName = piped.map { "\($0.source) \u{2192} \(script.displayName)" } ?? script.displayName
        scriptDisplayName = script.displayName
        self.piped = piped
        self.arguments = arguments
    }

    private var startTime: String { startedAt.formatted(Self.timeFormat) }

    var title: String { "\(scriptName) @ \(startTime)" }

    var detailLine: String {
        let repeating = repeatInterval.map { "Run \(runNumber), every \(RunDuration.string(from: $0))" }
        let input = piped.map { "Input from \($0.source) (\($0.text.count.formatted()) characters)" }
        return [shebang.map { "#!\($0)" }, "Started \(startTime)", input, repeating]
            .compactMap(\.self).joined(separator: " \u{00B7} ")
    }

    var typicalDuration: TimeInterval?

    var outputText: String { isFinished ? outputBeforeSummary : text }

    var markdown: String {
        OutputMarkdown.format(command: command, output: outputText, outcome: outcome, duration: duration)
    }

    var isFinished: Bool { outcome != nil }
    var isRepeating: Bool { repeatInterval != nil }
    var acceptsInput: Bool { !isFinished && !isInputClosed && run?.acceptsInput == true }
    private var isInputClosed = false

    var suggestedFilename: String {
        title.replacingOccurrences(of: " @ ", with: " ").replacingOccurrences(of: ":", with: "-") + ".log"
    }

    func append(_ tokens: [TerminalToken]) {
        commit(terminal.feed(tokens))
        refreshTail()
    }

    func append(_ runs: [StyledText]) {
        append(runs.map { TerminalToken.text($0) })
    }

    func append(_ plain: String) {
        append([StyledText(plain)])
    }

    private func commit(_ runs: [StyledText]) {
        for run in runs {
            for styled in OutputStyler.style(run, prettifyJSON: true) {
                stored.append(styled.text)
                pieces.append(Piece(text: styled.text, style: styled.style))
                displayedCount += styled.text.count
            }
        }
        trimToRenderLimit()
    }

    private func refreshTail() {
        tail = terminal.tail.flatMap { OutputStyler.style($0, prettifyJSON: false) }.map { Piece(text: $0.text, style: $0.style) }
        tailVersion += 1
    }

    /// Sends a line to the script and echoes it, dimmed (a pipe has no terminal
    /// to echo it). Secrets are echoed as dots and never kept in the input history.
    func send(_ line: String, isSecret: Bool) {
        guard acceptsInput else { return }
        run?.send(line + "\n")
        if !isSecret { inputHistory.record(line) }
        let echo = isSecret ? String(repeating: "\u{2022}", count: line.count) : line
        append([StyledText(echo + "\n", style: Self.dimStyle)])
    }

    func recallPreviousInput(current: String) -> String? { inputHistory.previous(current: current) }
    func recallNextInput() -> String? { inputHistory.next() }

    var asksForSecret: Bool { !isFinished && PromptDetector.asksForSecret(terminal.tailText) }

    /// Control-C: a polite stop that a script may handle or ignore. Stop is the forceful one.
    func interrupt() { run?.interrupt() }

    /// End of input, like Control-D in Terminal.
    func endInput() {
        run?.endInput()
        isInputClosed = true
    }

    func clear() {
        stored.removeAll()
        terminal = TerminalBuffer()
        pieces = []
        tail = []
        tailVersion += 1
        displayedCount = 0
        omittedCount = 0
        changedLines = []
        generation += 1
    }

    func finish(_ outcome: RunOutcome, duration: TimeInterval) {
        self.outcome = outcome
        self.duration = duration
        commit(terminal.flush())
        refreshTail()
        outputBeforeSummary = text
        if let previousOutput, omittedCount == 0 {
            changedLines = LineChanges.changedLines(from: previousOutput, to: outputBeforeSummary)
        }
        append("\n\(outcome.summaryLine(duration: duration))\n")
        if let hint = outcome.hint { append([StyledText(hint + "\n", style: Self.dimStyle)]) }
    }

    /// Clears the tab for another run in it, keeping this run's output to compare against.
    func prepareForNextRun() {
        previousOutput = outputBeforeSummary
        previousOutcome = outcome
        clear()
        outcome = nil
        duration = nil
        nextRunAt = nil
        isInputClosed = false
        runNumber += 1
        startedAt = Date()
    }

    /// Trims in batches (at 125% of the limit) so it isn't paid on every append.
    private func trimToRenderLimit() {
        guard displayedCount > Self.renderLimit + Self.renderLimit / 4 else { return }
        var removed = 0
        var count = 0
        while count < pieces.count, removed < displayedCount - Self.renderLimit {
            removed += pieces[count].text.count
            count += 1
        }
        pieces.removeFirst(count)
        displayedCount -= removed
        omittedCount += removed
        generation += 1
    }

    // MARK: - Status presentation (shape and colour, never colour alone)

    var statusSymbol: String { outcome?.symbol ?? "circle.dashed" }

    var statusColor: Color { outcome?.color ?? Theme.sparkle }

    var statusDescription: String {
        guard let outcome, let duration else { return "Running" }
        return "\(outcome.statusDescription) after \(RunDuration.string(from: duration))"
    }

    var accessibilityTitle: String {
        "Output for \(title), \(statusDescription)"
    }
}
