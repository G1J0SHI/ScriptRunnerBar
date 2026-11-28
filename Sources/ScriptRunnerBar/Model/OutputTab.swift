import ScriptRunnerBarCore
import SwiftUI

/// One run's output. Each run gets its own tab, so concurrent runs never
/// interleave; a repeating tab reruns in place and remembers what changed.
@MainActor @Observable
final class OutputTab: Identifiable {
    /// A chunk as printed, with its terminal style.
    struct Piece {
        let text: String
        let style: ANSIStyle
    }

    /// The view appends to a text view, so this is generous; past it the oldest
    /// pieces are dropped from display. `text` keeps everything for copying.
    static let renderLimit = 2_000_000

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private static let inputStyle: ANSIStyle = {
        var style = ANSIStyle.plain
        style.isDim = true
        return style
    }()

    let id = UUID()
    let command: String
    let shebang: String?
    let scriptID: Script.ID
    let arguments: String
    private let scriptName: String
    private(set) var startedAt = Date()
    /// Everything printed, without styling: what Copy Tab Output copies.
    private(set) var text = ""
    /// What's drawn, appended to in place.
    private(set) var pieces: [Piece] = []
    /// Bumped whenever `pieces` changes other than by appending, so the view
    /// knows to redraw from scratch rather than append.
    private(set) var generation = 0
    private(set) var omittedCount = 0
    private var displayedCount = 0
    /// nil while running.
    private(set) var outcome: RunOutcome?
    /// How the previous run of a repeating tab ended.
    private(set) var previousOutcome: RunOutcome?
    private(set) var duration: TimeInterval?

    // MARK: Repeating

    /// Rerun this often after each run ends; nil runs once.
    var repeatInterval: TimeInterval?
    private(set) var runNumber = 1
    /// When the next repeat starts, while waiting for it.
    var nextRunAt: Date?
    /// Lines (of this run's output) that weren't in the previous run's.
    private(set) var changedLines: [Int] = []
    /// Output without the summary line, to compare with the next run.
    private var outputBeforeSummary = ""
    private var previousOutput: String?

    /// The run printing into this tab, so closing the tab stops exactly it.
    @ObservationIgnored weak var run: ScriptRun?

    init(script: Script, arguments: String) {
        let path = (script.url.path as NSString).abbreviatingWithTildeInPath
        let trimmedArguments = arguments.trimmingCharacters(in: .whitespaces)
        command = trimmedArguments.isEmpty ? path : "\(path) \(trimmedArguments)"
        shebang = script.shebang
        scriptID = script.id
        scriptName = script.displayName
        self.arguments = arguments
    }

    var title: String { "\(scriptName) @ \(Self.timeFormatter.string(from: startedAt))" }

    var detailLine: String {
        let repeating = repeatInterval.map { "Run \(runNumber), every \(RunDuration.string(from: $0))" }
        return [shebang.map { "#!\($0)" }, "Started \(Self.timeFormatter.string(from: startedAt))", repeating]
            .compactMap { $0 }.joined(separator: " \u{00B7} ")
    }

    var isFinished: Bool { outcome != nil }
    var isRepeating: Bool { repeatInterval != nil }
    /// True while the run can read what's typed into the input field.
    var acceptsInput: Bool { !isFinished && !isInputClosed && run?.acceptsInput == true }
    private var isInputClosed = false

    /// A filename for Save Output: "deploy 14-02-09.log".
    var suggestedFilename: String {
        title.replacingOccurrences(of: " @ ", with: " ").replacingOccurrences(of: ":", with: "-") + ".log"
    }

    func append(_ runs: [StyledText]) {
        for run in runs {
            let piece = JSONPrettyPrinter.prettify(chunk: run.text)
            guard !piece.isEmpty else { continue }
            text += piece
            pieces.append(Piece(text: piece, style: run.style))
            displayedCount += piece.count
        }
        trimToRenderLimit()
    }

    func append(_ plain: String) {
        append([StyledText(plain)])
    }

    /// Sends a line to the script and echoes it, dimmed (a pipe has no terminal
    /// to echo it). Secrets are echoed as dots.
    func send(_ line: String, isSecret: Bool) {
        guard acceptsInput else { return }
        run?.send(line + "\n")
        let echo = isSecret ? String(repeating: "\u{2022}", count: line.count) : line
        append([StyledText(echo + "\n", style: Self.inputStyle)])
    }

    /// End of input, like Control-D in Terminal.
    func endInput() {
        run?.endInput()
        isInputClosed = true
    }

    func clear() {
        text = ""
        pieces = []
        displayedCount = 0
        omittedCount = 0
        changedLines = []
        generation += 1
    }

    func finish(_ outcome: RunOutcome, duration: TimeInterval) {
        self.outcome = outcome
        self.duration = duration
        outputBeforeSummary = text
        if let previousOutput, omittedCount == 0 {
            changedLines = LineChanges.changedLines(from: previousOutput, to: outputBeforeSummary)
        }
        append("\n\(outcome.summaryLine(duration: duration))\n")
    }

    /// Clears the tab for the next run of a repeat, keeping this run's output
    /// to compare against.
    func prepareForRepeat() {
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

    var statusColor: Color { outcome?.color ?? .accentColor }

    var statusDescription: String {
        guard let outcome, let duration else { return "Running" }
        return "\(outcome.statusDescription) after \(RunDuration.string(from: duration))"
    }

    var accessibilityTitle: String {
        "Output for \(title), \(statusDescription)"
    }
}
