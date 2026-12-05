import Foundation

/// Applies carriage returns, backspaces and cursor and erase controls to the last few lines of output.
/// Older lines are committed for good, so only the small live tail changes (a progress bar redraws in place).
public struct TerminalBuffer: Sendable {
    public static let defaultLiveLines = 8

    private struct Cell {
        var character: Character
        var style: ANSIStyle
    }

    let maxLineLength: Int

    private let liveLines: Int
    private var lines: [[Cell]] = [[]]
    private var row = 0
    private var column = 0
    private var committed: [StyledText] = []

    public init(liveLines: Int = defaultLiveLines) {
        self.init(liveLines: liveLines, maxLineLength: 4000)
    }

    init(liveLines: Int, maxLineLength: Int) {
        self.liveLines = max(1, liveLines)
        self.maxLineLength = max(1, maxLineLength)
    }

    /// Applies the tokens and returns the text that scrolled out of the live window.
    public mutating func feed(_ tokens: [TerminalToken]) -> [StyledText] {
        for token in tokens {
            switch token {
            case .text(let run): write(run)
            case .control(let control): apply(control)
            }
        }
        defer { committed = [] }
        return committed
    }

    public mutating func feed(_ text: String, style: ANSIStyle = .plain) -> [StyledText] {
        feed([.text(StyledText(text, style: style))])
    }

    public var tail: [StyledText] {
        var runs: [StyledText] = []
        for (index, line) in lines.enumerated() {
            Self.append(Self.runs(of: line, newline: index < lines.count - 1), to: &runs)
        }
        return runs
    }

    public var tailText: String { tail.map(\.text).joined() }

    /// Commits whatever is still live, for the end of a run.
    public mutating func flush() -> [StyledText] {
        for (index, line) in lines.enumerated() {
            let isLast = index == lines.count - 1
            if isLast, line.isEmpty { continue }
            commit(line, newline: !isLast)
        }
        lines = [[]]
        row = 0
        column = 0
        defer { committed = [] }
        return committed
    }

    // MARK: - Writing

    private mutating func write(_ run: StyledText) {
        for character in run.text {
            switch character {
            case "\n", "\r\n": lineFeed()
            case "\r": column = 0
            case "\u{8}": column = max(0, column - 1)
            default: put(character, style: run.style)
            }
        }
    }

    private mutating func put(_ character: Character, style: ANSIStyle) {
        let cell = Cell(character: character, style: style)
        if column < lines[row].count {
            lines[row][column] = cell
        } else {
            if column > lines[row].count {
                lines[row].append(contentsOf: repeatElement(Cell(character: " ", style: .plain), count: column - lines[row].count))
            }
            lines[row].append(cell)
        }
        column += 1
        if column >= maxLineLength, row == lines.count - 1 {
            commit(lines[row], newline: false)
            lines[row] = []
            column = 0
        }
    }

    private mutating func lineFeed() {
        row += 1
        column = 0
        if row == lines.count { lines.append([]) }
        while lines.count > liveLines, row > 0 {
            commit(lines.removeFirst(), newline: true)
            row -= 1
        }
    }

    // MARK: - Controls

    private mutating func apply(_ control: TerminalControl) {
        switch control {
        case .cursorUp(let count): row = max(0, row - count)
        case .cursorDown(let count): row = min(lines.count - 1, row + count)
        case .cursorForward(let count): column = min(maxLineLength - 1, column + count)
        case .cursorBackward(let count): column = max(0, column - count)
        case .cursorColumn(let count): column = min(maxLineLength - 1, max(0, count - 1))
        case .eraseLine(let mode): eraseLine(mode)
        case .eraseDisplay(let mode): eraseDisplay(mode)
        }
    }

    private mutating func eraseLine(_ mode: EraseMode) {
        switch mode {
        case .toEnd:
            if column < lines[row].count { lines[row].removeSubrange(column...) }
        case .toStart:
            for index in 0..<min(column + 1, lines[row].count) {
                lines[row][index] = Cell(character: " ", style: .plain)
            }
        case .all:
            lines[row] = []
        }
    }

    private mutating func eraseDisplay(_ mode: EraseMode) {
        switch mode {
        case .toEnd:
            eraseLine(.toEnd)
            lines.removeSubrange((row + 1)...)
        case .toStart:
            for index in 0..<row { lines[index] = [] }
            eraseLine(.toStart)
        case .all:
            lines = [[]]
            row = 0
            column = 0
        }
    }

    // MARK: - Turning cells into text

    private mutating func commit(_ line: [Cell], newline: Bool) {
        Self.append(Self.runs(of: line, newline: newline), to: &committed)
    }

    private static func runs(of line: [Cell], newline: Bool) -> [StyledText] {
        var runs: [StyledText] = []
        for cell in line {
            if let last = runs.last, last.style == cell.style {
                runs[runs.count - 1].text.append(cell.character)
            } else {
                runs.append(StyledText(String(cell.character), style: cell.style))
            }
        }
        guard newline else { return runs }
        if runs.isEmpty {
            runs.append(StyledText("\n"))
        } else {
            runs[runs.count - 1].text.append("\n")
        }
        return runs
    }

    private static func append(_ new: [StyledText], to runs: inout [StyledText]) {
        for run in new {
            if let last = runs.last, last.style == run.style {
                runs[runs.count - 1].text += run.text
            } else {
                runs.append(run)
            }
        }
    }
}
