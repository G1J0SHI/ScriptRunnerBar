import Foundation

public enum EraseMode: Equatable, Sendable {
    case toEnd
    case toStart
    case all
}

/// The cursor and erase sequences a progress bar needs. Everything else is dropped by the parser.
public enum TerminalControl: Equatable, Sendable {
    case cursorUp(Int)
    case cursorDown(Int)
    case cursorForward(Int)
    case cursorBackward(Int)
    case cursorColumn(Int)
    case eraseLine(EraseMode)
    case eraseDisplay(EraseMode)
}

public enum TerminalToken: Equatable, Sendable {
    case text(StyledText)
    case control(TerminalControl)
}

public extension [TerminalToken] {
    var plainText: String {
        compactMap { token in if case .text(let run) = token { run.text } else { nil } }.joined()
    }

    var runs: [StyledText] {
        var merged: [StyledText] = []
        for token in self {
            guard case .text(let run) = token else { continue }
            if let last = merged.last, last.style == run.style {
                merged[merged.count - 1].text += run.text
            } else {
                merged.append(run)
            }
        }
        return merged
    }
}
