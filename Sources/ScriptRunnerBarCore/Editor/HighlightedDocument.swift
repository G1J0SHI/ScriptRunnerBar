import Foundation

/// A script's lines with their colours, kept up to date as lines change.
/// Editing re-lexes a line and goes on down only while the state flowing out of it differs.
public struct HighlightedDocument: Equatable, Sendable {
    public private(set) var lines: [String]
    public private(set) var lexed: [LexedLine]
    public let language: SyntaxChecker.Language?
    private let spec: LanguageSpec?

    public init(text: String, language: SyntaxChecker.Language?) {
        self.language = language
        spec = language.map(LanguageSpecs.spec(for:))
        lines = text.components(separatedBy: "\n")
        lexed = []
        lexed.reserveCapacity(lines.count)
        relex(from: 0, minimumCount: lines.count)
    }

    public static func == (lhs: HighlightedDocument, rhs: HighlightedDocument) -> Bool {
        lhs.language == rhs.language && lhs.lines == rhs.lines && lhs.lexed == rhs.lexed
    }

    public var text: String { lines.joined(separator: "\n") }
    public var lineCount: Int { lines.count }

    public func tokens(inLine index: Int) -> [Token] {
        lexed.indices.contains(index) ? lexed[index].tokens : []
    }

    /// Swaps lines for new ones and returns which lines now (in the new numbering) have different colours.
    /// No new lines removes the old ones; a document always keeps at least one (empty) line.
    @discardableResult
    public mutating func replaceLines(_ range: Range<Int>, with newLines: [String]) -> Range<Int> {
        let lower = min(range.lowerBound, lines.count), upper = min(range.upperBound, lines.count)
        let replacement = newLines.isEmpty && upper - lower == lines.count ? [""] : newLines
        lines.replaceSubrange(lower..<upper, with: replacement)
        let blank = LexedLine(tokens: [], startState: .normal, endState: .normal)
        lexed.replaceSubrange(lower..<upper, with: Array(repeating: blank, count: replacement.count))
        let last = relex(from: lower, minimumCount: lower + replacement.count)
        return lower..<min(lines.count, max(lower + 1, last + 1))
    }

    /// Re-lexes from `first`, at least `minimumCount - first` lines, then on while the state entering a line has changed.
    @discardableResult
    private mutating func relex(from first: Int, minimumCount: Int) -> Int {
        guard let spec else {
            lexed = lines.map { _ in LexedLine(tokens: [], startState: .normal, endState: .normal) }
            return max(0, lines.count - 1)
        }
        let blank = LexedLine(tokens: [], startState: .normal, endState: .normal)
        if lexed.count < lines.count { lexed.append(contentsOf: Array(repeating: blank, count: lines.count - lexed.count)) }
        var index = first
        var state = first > 0 ? lexed[first - 1].endState : .normal
        while index < lines.count {
            let isOwnEdit = index < minimumCount
            if !isOwnEdit, lexed[index].startState == state { break }
            lexed[index] = LineLexer.lex(lines[index], from: state, spec: spec)
            state = lexed[index].endState
            index += 1
        }
        return index - 1
    }
}
