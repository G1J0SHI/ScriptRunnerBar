import Foundation

public enum TokenKind: UInt8, CaseIterable, Sendable {
    case comment, string, keyword, number, variable
    case directive
}

/// A coloured stretch of one line. Offsets are UTF-16, what `NSTextView` uses. Plain text isn't listed.
public struct Token: Equatable, Sendable {
    public let start: Int
    public let length: Int
    public let kind: TokenKind

    public var end: Int { start + length }

    public init(start: Int, length: Int, kind: TokenKind) {
        self.start = start
        self.length = length
        self.kind = kind
    }
}

/// What carries from the end of one line into the next: an open comment, string or here-document.
public struct LineState: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        case normal
        case blockComment(depth: Int)
        case string(rule: Int)
        case heredoc(tag: String, stripsTabs: Bool)
    }

    public var mode: Mode

    public static let normal = LineState(mode: .normal)
}

public struct LexedLine: Equatable, Sendable {
    public var tokens: [Token]
    public var startState: LineState
    public var endState: LineState
}

typealias Unit = UInt16

struct StringRule {
    let open: [Unit]
    let close: [Unit]
    let escapes: Bool
    let multiline: Bool

    init(_ open: String, _ close: String? = nil, escapes: Bool = true, multiline: Bool = false) {
        self.open = Array(open.utf16)
        self.close = Array((close ?? open).utf16)
        self.escapes = escapes
        self.multiline = multiline
    }
}

/// Everything that differs between languages, as data. One lexer reads all of them.
struct LanguageSpec {
    var lineComments: [[Unit]] = []
    var commentNeedsWordStart = false
    var blockOpen: [Unit] = []
    var blockClose: [Unit] = []
    var blocksNest = false
    var strings: [StringRule] = []
    var keywords: Set<String> = []
    var sigils: Set<Unit> = []
    var heredocs = false

    var hasBlockComments: Bool { !blockOpen.isEmpty }
}

private func unit(_ char: Character) -> Unit { char.utf16.first ?? 0 }

private let backslash = unit("\\"), space = unit(" "), tab = unit("\t"), underscore = unit("_")

private func isDigit(_ value: Unit) -> Bool { value >= 48 && value <= 57 }
private func isIdentifierStart(_ value: Unit) -> Bool { (value >= 65 && value <= 90) || (value >= 97 && value <= 122) || value == underscore }
private func isIdentifierPart(_ value: Unit) -> Bool { isIdentifierStart(value) || isDigit(value) }
private func isDirectivePart(_ value: Unit) -> Bool { isIdentifierPart(value) || value == unit(".") || value == unit("-") }

/// One line at a time, starting from the state the line above ended in.
struct LineLexer {
    private let spec: LanguageSpec
    private let units: [Unit]
    private var index = 0
    private var tokens: [Token] = []
    private var state: LineState
    private var pendingHeredoc: (tag: String, stripsTabs: Bool)?

    static func lex(_ line: String, from state: LineState, spec: LanguageSpec) -> LexedLine {
        var lexer = LineLexer(spec: spec, units: Array(line.utf16), state: state)
        return lexer.run()
    }

    private init(spec: LanguageSpec, units: [Unit], state: LineState) {
        self.spec = spec
        self.units = units
        self.state = state
    }

    private mutating func run() -> LexedLine {
        let startState = state
        resume()
        while index < units.count { step() }
        if let heredoc = pendingHeredoc, state.mode == .normal {
            state.mode = .heredoc(tag: heredoc.tag, stripsTabs: heredoc.stripsTabs)
        }
        return LexedLine(tokens: tokens, startState: startState, endState: state)
    }

    // MARK: - Continuing from the line above

    private mutating func resume() {
        switch state.mode {
        case .normal: break
        case .blockComment: scanBlockComment(from: 0)
        case .string(let rule): scanString(rule: rule, from: 0)
        case .heredoc(let tag, let stripsTabs):
            var body = String(utf16CodeUnits: units, count: units.count)
            if stripsTabs { body = String(body.drop { $0 == "\t" }) }
            emit(0, units.count, .string)
            index = units.count
            if body == tag { state.mode = .normal }
        }
    }

    // MARK: - Scanning

    private mutating func step() {
        let current = units[index]
        if current == space || current == tab {
            index += 1
        } else if spec.sigils.contains(current), scanVariable() {
            return
        } else if scanLineComment() {
            return
        } else if spec.hasBlockComments, matches(spec.blockOpen, at: index) {
            let start = index
            index += spec.blockOpen.count
            state.mode = .blockComment(depth: 1)
            scanBlockComment(from: start)
        } else if let rule = spec.strings.firstIndex(where: { matches($0.open, at: index) }) {
            let start = index
            index += spec.strings[rule].open.count
            scanString(rule: rule, from: start)
        } else if spec.heredocs, scanHeredocStart() {
            return
        } else if isDigit(current), index == 0 || !isIdentifierPart(units[index - 1]) {
            scanNumber()
        } else if isIdentifierStart(current) {
            scanWord()
        } else {
            index += 1
        }
    }

    private mutating func scanLineComment() -> Bool {
        guard let marker = spec.lineComments.first(where: { matches($0, at: index) }) else { return false }
        if spec.commentNeedsWordStart, !atWordStart(index) { return false }
        let start = index
        var cursor = index + marker.count
        while cursor < units.count, units[cursor] == space || units[cursor] == tab { cursor += 1 }
        let isFirstOnLine = tokens.isEmpty
        if isFirstOnLine, cursor + 1 < units.count, units[cursor] == unit("@"), isIdentifierStart(units[cursor + 1]) {
            var end = cursor + 1
            while end < units.count, isDirectivePart(units[end]) { end += 1 }
            emit(start, cursor, .comment)
            emit(cursor, end, .directive)
            emit(end, units.count, .comment)
        } else {
            emit(start, units.count, .comment)
        }
        index = units.count
        return true
    }

    private mutating func scanBlockComment(from tokenStart: Int) {
        guard case .blockComment(var depth) = state.mode else { return }
        while index < units.count {
            if matches(spec.blockClose, at: index) {
                index += spec.blockClose.count
                depth -= 1
                if depth == 0 {
                    state.mode = .normal
                    emit(tokenStart, index, .comment)
                    return
                }
            } else if spec.blocksNest, matches(spec.blockOpen, at: index) {
                index += spec.blockOpen.count
                depth += 1
            } else {
                index += 1
            }
        }
        state.mode = .blockComment(depth: depth)
        emit(tokenStart, units.count, .comment)
    }

    private mutating func scanString(rule: Int, from tokenStart: Int) {
        let current = spec.strings[rule]
        while index < units.count {
            if current.escapes, units[index] == backslash {
                index += 2
            } else if matches(current.close, at: index) {
                index += current.close.count
                state.mode = .normal
                emit(tokenStart, index, .string)
                return
            } else {
                index += 1
            }
        }
        index = units.count
        emit(tokenStart, units.count, .string)
        state.mode = current.multiline ? .string(rule: rule) : .normal
    }

    /// `$name`, `${...}`, `$1`, `$?`, and `@name` where the language has them. `$(` is a command, not a variable.
    private mutating func scanVariable() -> Bool {
        let sigil = units[index]
        guard index + 1 < units.count else { return false }
        let next = units[index + 1]
        var end = index + 1
        if sigil == unit("$"), next == unit("{") {
            end = units[(index + 2)...].firstIndex(of: unit("}")).map { $0 + 1 } ?? units.count
        } else if isIdentifierStart(next) || (sigil == unit("$") && isDigit(next)) {
            if sigil == unit("@"), next == unit("@") { end += 1 }
            end += 1
            while end < units.count, isIdentifierPart(units[end]) { end += 1 }
        } else if sigil == unit("$"), "@#?$!*-&".utf16.contains(next) {
            end = index + 2
        } else if sigil == unit("@"), next == unit("@"), index + 2 < units.count, isIdentifierStart(units[index + 2]) {
            end = index + 3
            while end < units.count, isIdentifierPart(units[end]) { end += 1 }
        } else {
            return false
        }
        emit(index, end, .variable)
        index = end
        return true
    }

    /// `<<EOF`, `<<-EOF`, `<<'EOF'`: the lines after this one are text until the tag stands alone.
    private mutating func scanHeredocStart() -> Bool {
        guard matches(Array("<<".utf16), at: index) else { return false }
        // `<<<` is a here-string: its word is on the same line, so there is nothing to carry over.
        if matches(Array("<<<".utf16), at: index) {
            index += 3
            return true
        }
        // `$(( 1 << n ))` is arithmetic, not a here-document.
        if String(utf16CodeUnits: Array(units[..<index]), count: index).contains("((") { return false }
        var cursor = index + 2
        let stripsTabs = cursor < units.count && units[cursor] == unit("-")
        if stripsTabs { cursor += 1 }
        while cursor < units.count, units[cursor] == space { cursor += 1 }
        let quote = cursor < units.count && [unit("'"), unit("\""), backslash].contains(units[cursor]) ? units[cursor] : nil
        if quote != nil { cursor += 1 }
        let tagStart = cursor
        while cursor < units.count, isIdentifierPart(units[cursor]) { cursor += 1 }
        guard cursor > tagStart, isIdentifierStart(units[tagStart]) else { return false }
        let tag = String(utf16CodeUnits: Array(units[tagStart..<cursor]), count: cursor - tagStart)
        if let quote, quote != backslash, cursor < units.count, units[cursor] == quote { cursor += 1 }
        if pendingHeredoc == nil { pendingHeredoc = (tag, stripsTabs) }
        index = cursor
        return true
    }

    private mutating func scanNumber() {
        let start = index
        while index < units.count, isIdentifierPart(units[index]) || units[index] == unit(".") { index += 1 }
        emit(start, index, .number)
    }

    private mutating func scanWord() {
        let start = index
        while index < units.count, isIdentifierPart(units[index]) { index += 1 }
        let word = String(utf16CodeUnits: Array(units[start..<index]), count: index - start)
        let previous = start > 0 ? units[start - 1] : 0
        let isPartOfSomethingElse = [unit("-"), unit("."), unit("/")].contains(previous)
        if spec.keywords.contains(word), !isPartOfSomethingElse { emit(start, index, .keyword) }
    }

    // MARK: - Helpers

    private mutating func emit(_ start: Int, _ end: Int, _ kind: TokenKind) {
        guard end > start else { return }
        tokens.append(Token(start: start, length: end - start, kind: kind))
    }

    private func matches(_ pattern: [Unit], at position: Int) -> Bool {
        guard !pattern.isEmpty, position + pattern.count <= units.count else { return false }
        for offset in pattern.indices where units[position + offset] != pattern[offset] { return false }
        return true
    }

    private func atWordStart(_ position: Int) -> Bool {
        guard position > 0 else { return true }
        return [space, tab, unit(";"), unit("|"), unit("&"), unit("("), unit(")"), unit("{"), unit("}")].contains(units[position - 1])
    }
}
