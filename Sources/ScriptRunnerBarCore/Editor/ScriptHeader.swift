import Foundation

/// The header comments ScriptRunnerBar reads, as fields a form can edit and write back
/// without disturbing the rest of the file.
public struct ScriptHeader: Equatable, Sendable {
    public var name: String
    public var description: String
    public var arguments: [String]
    public var confirm: String

    public init(name: String = "", description: String = "", arguments: [String] = [], confirm: String = "") {
        self.name = name
        self.description = description
        self.arguments = arguments
        self.confirm = confirm
    }

    private static let maxHeaderLines = 50
    private static let directive = try? NSRegularExpression(pattern: #"^\s*(?:#|//|--)\s*@(name|description|arg|confirm)\b[:\s]*(.*)$"#)

    public static func parse(_ text: String) -> ScriptHeader {
        var header = ScriptHeader()
        for line in headerLines(in: text.components(separatedBy: "\n")).lines {
            guard let match = directive?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { continue }
            let key = (line as NSString).substring(with: match.range(at: 1))
            let value = (line as NSString).substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
            switch key {
            case "name" where header.name.isEmpty: header.name = value
            case "description" where header.description.isEmpty: header.description = value
            case "confirm" where header.confirm.isEmpty: header.confirm = value
            case "arg": header.arguments.append(value)
            default: break
            }
        }
        return header
    }

    /// The text with this header's lines written right after the shebang, replacing the old ones.
    /// Every other line, including other header comments and all the code, stays exactly as it was.
    public func applying(to text: String, commentMarker: String = "#") -> String {
        var lines = text.components(separatedBy: "\n")
        let (existing, start) = Self.headerLines(in: lines)
        let kept = existing.filter { line in
            Self.directive?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) == nil
        }
        let generated = [("name", name), ("description", description)].filter { !$0.1.isEmpty }.map { "\(commentMarker) @\($0.0): \($0.1)" }
            + arguments.filter { !$0.isEmpty }.map { "\(commentMarker) @arg \($0)" }
            + (confirm.isEmpty ? [] : ["\(commentMarker) @confirm: \(confirm)"])
        lines.replaceSubrange(start..<(start + existing.count), with: generated + kept)
        return lines.joined(separator: "\n")
    }

    /// The comment and blank lines at the top, after a shebang, and where they start.
    private static func headerLines(in lines: [String]) -> (lines: [String], start: Int) {
        let start = lines.first?.hasPrefix("#!") == true ? 1 : 0
        var end = start
        while end < lines.count, end - start < maxHeaderLines {
            let trimmed = lines[end].trimmingCharacters(in: .whitespaces)
            guard trimmed.isEmpty || ["#", "//", "--"].contains(where: trimmed.hasPrefix) else { break }
            end += 1
        }
        // Trailing blank lines belong to the code's spacing, not the header.
        while end > start, lines[end - 1].trimmingCharacters(in: .whitespaces).isEmpty { end -= 1 }
        return (Array(lines[start..<end]), start)
    }
}
