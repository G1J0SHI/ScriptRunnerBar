import Foundation

/// One stretch of a line in the minimap: columns, not points, so any width can draw it.
public struct MinimapBlock: Equatable, Sendable {
    public let startColumn: Int
    public let length: Int
    public let kind: TokenKind?
}

/// The numbers behind the minimap, so the drawing code only has to fill rectangles.
public enum MinimapModel {
    /// For each line, its non-blank stretches, coloured by the tokenizer, cut off at `columns`.
    public static func blocks(for document: HighlightedDocument, columns: Int = 120) -> [[MinimapBlock]] {
        document.lines.indices.map { index in
            let units = Array(document.lines[index].utf16)
            let limit = min(units.count, columns)
            var kinds = [TokenKind?](repeating: nil, count: limit)
            // Clamped at both ends: a token may start past the cut-off, and a backwards range would crash.
            for token in document.tokens(inLine: index) {
                let lower = max(token.start, 0), upper = min(token.end, limit)
                guard lower < upper else { continue }
                for column in lower..<upper { kinds[column] = token.kind }
            }

            var blocks: [MinimapBlock] = []
            var column = 0
            while column < limit {
                if units[column] == 32 || units[column] == 9 {
                    column += 1
                    continue
                }
                let start = column, kind = kinds[column]
                while column < limit, units[column] != 32, units[column] != 9, kinds[column] == kind { column += 1 }
                blocks.append(MinimapBlock(startColumn: start, length: column - start, kind: kind))
            }
            return blocks
        }
    }
}

/// Where everything in the minimap goes. Lines keep one height, so a long script scrolls the minimap
/// along with the editor, and the slider travels the whole height from top to end.
public struct MinimapLayout: Equatable, Sendable {
    public static let defaultRowHeight = 2.0

    public let lineCount: Int
    public let firstLine: Int
    public let visibleLines: Int
    public let height: Double
    public let rowHeight: Double

    public init(lineCount: Int, firstVisibleLine: Int, visibleLines: Int, height: Double, rowHeight: Double = defaultRowHeight) {
        self.lineCount = max(lineCount, 1)
        self.visibleLines = max(visibleLines, 1)
        self.height = max(height, 0)
        self.rowHeight = max(rowHeight, 0.5)
        let last = max(1, self.lineCount - self.visibleLines + 1)
        firstLine = min(max(firstVisibleLine, 1), last)
    }

    public var maxFirstLine: Int { max(1, lineCount - visibleLines + 1) }

    private var contentHeight: Double { Double(lineCount) * rowHeight }

    private var scrollFraction: Double {
        maxFirstLine > 1 ? Double(firstLine - 1) / Double(maxFirstLine - 1) : 0
    }

    public var offset: Double { max(0, contentHeight - height) * scrollFraction }

    public var sliderTop: Double { Double(firstLine - 1) * rowHeight - offset }

    public var sliderHeight: Double { min(Double(min(visibleLines, lineCount)) * rowHeight, height) }

    public var visibleRows: Range<Int> {
        let first = min(max(Int(offset / rowHeight), 0), lineCount)
        let last = min(lineCount, Int(((offset + height) / rowHeight).rounded(.up)))
        return first..<max(first, last)
    }

    /// The top of a zero-based line, in the minimap's coordinates.
    public func y(ofLineIndex index: Int) -> Double { Double(index) * rowHeight - offset }

    /// The one-based line at a point in the minimap.
    public func line(atY position: Double) -> Int {
        clamped(Int(((position + offset) / rowHeight).rounded(.down)) + 1, to: 1...lineCount)
    }

    public func sliderContains(_ position: Double) -> Bool { position >= sliderTop && position <= sliderTop + sliderHeight }

    /// A click: the first line that puts the clicked line in the middle of the editor.
    public func firstLine(centeringY position: Double) -> Int {
        clamped(line(atY: position) - visibleLines / 2, to: 1...maxFirstLine)
    }

    /// A drag: the slider follows the pointer from wherever it was grabbed, rather than jumping to put its top there.
    public func firstLine(draggingFrom start: Int, by distance: Double) -> Int {
        let track = min(height, contentHeight) - sliderHeight
        guard track > 0, maxFirstLine > 1 else { return clamped(start, to: 1...maxFirstLine) }
        let lines = (distance / track * Double(maxFirstLine - 1)).rounded()
        return clamped(start + Int(lines), to: 1...maxFirstLine)
    }

    private func clamped(_ value: Int, to range: ClosedRange<Int>) -> Int { min(max(value, range.lowerBound), range.upperBound) }
}
