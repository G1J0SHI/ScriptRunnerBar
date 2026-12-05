import Foundation

/// A change to the text and where the selection ends up. Offsets are UTF-16, as in `NSTextView`.
public struct TextEdit: Equatable, Sendable {
    public var text: String
    public var selection: Range<Int>

    public init(text: String, selection: Range<Int>) {
        self.text = text
        self.selection = selection
    }
}

/// The editing keys, as pure functions so every edge case can be tested without a window.
public enum EditOperations {
    /// A tab if most indented lines start with one, otherwise the smallest space indent in use (2 or 4), else 4 spaces.
    public static func indentUnit(for text: String) -> String {
        let lines = text.components(separatedBy: "\n").filter { $0.first == " " || $0.first == "\t" }
        guard !lines.isEmpty else { return "    " }
        if lines.filter({ $0.first == "\t" }).count * 2 > lines.count { return "\t" }
        let widths = lines.filter { $0.first == " " }.map { $0.prefix { $0 == " " }.count }.filter { $0 >= 2 }
        return String(repeating: " ", count: widths.min().map { $0 <= 2 ? 2 : 4 } ?? 4)
    }

    // MARK: - Indenting

    /// Tab: a caret just gets an indent; a selection indents every line it touches.
    public static func indent(_ text: String, selection: Range<Int>, unit: String) -> TextEdit {
        guard selection.count > 0 else {
            return replacing(text, range: selection, with: unit, caretAfter: true)
        }
        return transformLines(text, selection: selection) { line in
            line.trimmingCharacters(in: .newlines).isEmpty ? line : unit + line
        }
    }

    /// Shift-Tab: takes one level off each line the selection (or caret) touches.
    public static func outdent(_ text: String, selection: Range<Int>, unit: String) -> TextEdit {
        transformLines(text, selection: selection) { line in
            if unit == "\t" || line.hasPrefix("\t") { return line.hasPrefix("\t") ? String(line.dropFirst()) : removingSpaces(line, max: 4) }
            return removingSpaces(line, max: unit.count)
        }
    }

    private static func removingSpaces(_ line: String, max count: Int) -> String {
        var removed = 0
        return String(line.drop { character in
            guard character == " ", removed < count else { return false }
            removed += 1
            return true
        })
    }

    // MARK: - Comments

    /// Command-slash: comments the touched lines, or uncomments them when every non-blank one is already commented.
    public static func toggleComment(_ text: String, selection: Range<Int>, marker: String) -> TextEdit {
        let ns = text as NSString
        let block = lineBlock(ns, selection)
        let lines = splitKeepingTerminators(ns.substring(with: block))
        let content = lines.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let allCommented = !content.isEmpty && content.allSatisfy { $0.drop { $0 == " " || $0 == "\t" }.hasPrefix(marker) }
        let column = content.map { $0.prefix { $0 == " " || $0 == "\t" }.count }.min() ?? 0

        return transformLines(text, selection: selection) { line in
            guard !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return line }
            let indent = String(line.prefix { $0 == " " || $0 == "\t" })
            let rest = line.dropFirst(indent.count)
            if allCommented {
                var after = rest.dropFirst(marker.count)
                if after.first == " " { after = after.dropFirst() }
                return indent + after
            }
            let (head, tail) = (String(line.prefix(column)), String(line.dropFirst(column)))
            return head + marker + " " + tail
        }
    }

    // MARK: - Return

    /// What Return inserts: a newline, the current line's indent, and one more level after an opener.
    public static func newlineInsertion(_ text: String, caret: Int, unit: String) -> String {
        let ns = text as NSString
        let location = min(max(caret, 0), ns.length)
        let line = ns.substring(with: ns.lineRange(for: NSRange(location: location, length: 0)))
        let beforeCaret = String(line.prefix(location - ns.lineRange(for: NSRange(location: location, length: 0)).location))
        let indent = String(beforeCaret.prefix { $0 == " " || $0 == "\t" })
        let trimmed = beforeCaret.trimmingCharacters(in: .whitespaces)
        let openers = ["{", "(", "[", "then", "do", "else", "elif", ":"]
        let opens = openers.contains { trimmed.hasSuffix($0) } && !trimmed.hasPrefix("#") && !trimmed.hasPrefix("//")
        return "\n" + indent + (opens ? unit : "")
    }

    // MARK: - Lines

    public static func lineNumber(at offset: Int, in text: String) -> Int {
        let ns = text as NSString
        let end = min(max(offset, 0), ns.length)
        return ns.substring(to: end).reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
    }

    /// The offset where a one-based line starts; the last line for a number past the end, the first for zero or less.
    public static func offset(ofLine line: Int, in text: String) -> Int {
        guard line > 1 else { return 0 }
        var seen = 1, offset = 0, lastLineStart = 0
        for unit in text.utf16 {
            offset += 1
            if unit == 10 {
                seen += 1
                lastLineStart = offset
                if seen == line { return offset }
            }
        }
        return lastLineStart
    }

    /// The comment marker a language uses.
    public static func commentMarker(for language: SyntaxChecker.Language?) -> String {
        switch language {
        case .javascript, .swift: "//"
        case .appleScript: "--"
        default: "#"
        }
    }

    // MARK: - Helpers

    private static func replacing(_ text: String, range: Range<Int>, with insertion: String, caretAfter: Bool) -> TextEdit {
        let ns = text as NSString
        let result = ns.replacingCharacters(in: NSRange(location: range.lowerBound, length: range.count), with: insertion)
        let caret = range.lowerBound + (insertion as NSString).length
        return TextEdit(text: result, selection: caret..<caret)
    }

    /// Whole lines from the first touched to the last. A selection that ends at the very start of a line doesn't touch it.
    private static func lineBlock(_ ns: NSString, _ selection: Range<Int>) -> NSRange {
        let lower = min(max(selection.lowerBound, 0), ns.length)
        var upper = min(max(selection.upperBound, lower), ns.length)
        if upper > lower, ns.character(at: upper - 1) == 10 { upper -= 1 }
        return ns.lineRange(for: NSRange(location: lower, length: upper - lower))
    }

    private static func splitKeepingTerminators(_ block: String) -> [String] {
        var lines: [String] = [], current = ""
        for character in block {
            current.append(character)
            if character == "\n" {
                lines.append(current)
                current = ""
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }

    private static func transformLines(_ text: String, selection: Range<Int>, _ change: (String) -> String) -> TextEdit {
        let ns = text as NSString
        let block = lineBlock(ns, selection)
        let original = splitKeepingTerminators(ns.substring(with: block))
        let changed = original.map(change)
        let result = ns.replacingCharacters(in: block, with: changed.joined())

        let firstDelta = (changed.first.map { ($0 as NSString).length } ?? 0) - (original.first.map { ($0 as NSString).length } ?? 0)
        let totalDelta = (changed.joined() as NSString).length - (original.joined() as NSString).length
        if selection.isEmpty {
            let caret = min(max(selection.lowerBound + firstDelta, block.location), block.location + (changed.first.map { ($0 as NSString).length } ?? 0))
            return TextEdit(text: result, selection: caret..<caret)
        }
        let start = max(block.location, selection.lowerBound + (firstDelta > 0 ? firstDelta : max(firstDelta, block.location - selection.lowerBound)))
        return TextEdit(text: result, selection: start..<max(start, selection.upperBound + totalDelta))
    }
}
