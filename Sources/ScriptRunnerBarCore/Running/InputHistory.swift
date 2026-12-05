import Foundation

/// The lines typed into a run, for the up and down arrows in the input bar.
public struct InputHistory: Equatable, Sendable {
    public static let limit = 100

    private var lines: [String] = []
    private var position: Int?
    private var draft = ""

    public init() {}

    /// Blank lines and repeats of the previous line are not kept. Never record hidden input.
    public mutating func record(_ line: String) {
        position = nil
        guard !line.trimmingCharacters(in: .whitespaces).isEmpty, lines.last != line else { return }
        lines.append(line)
        if lines.count > Self.limit { lines.removeFirst(lines.count - Self.limit) }
    }

    /// Up arrow: the line before the current one. `current` is kept as a draft to come back to.
    public mutating func previous(current: String) -> String? {
        guard !lines.isEmpty else { return nil }
        if let position {
            guard position > 0 else { return lines[0] }
            self.position = position - 1
        } else {
            draft = current
            position = lines.count - 1
        }
        return position.map { lines[$0] }
    }

    /// Down arrow: the next line, then the draft that was being typed.
    public mutating func next() -> String? {
        guard let position else { return nil }
        if position + 1 < lines.count {
            self.position = position + 1
            return lines[position + 1]
        }
        self.position = nil
        return draft
    }
}
