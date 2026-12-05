import Foundation

/// A file mentioned in output, perhaps with where in it: `Sources/App.swift:42:7`, `./a.ts(10,5)`, `~/notes.md`, or
/// Python's `File "x.py", line 12`. Only what the text says; whether the file exists is for the caller to check.
public struct FileReference: Equatable, Sendable {
    public let range: NSRange
    public let path: String
    public let line: Int?
    public let column: Int?

    /// The file this means: `~` expanded and a relative path resolved against `directory`. Nil for a relative path when
    /// there is no directory to resolve it against.
    public func resolved(from directory: URL?) -> URL? {
        let expanded = (path as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return URL(fileURLWithPath: expanded).standardizedFileURL }
        guard let directory else { return nil }
        // Joined as text: a base URL without a trailing slash would count as a file, and resolve beside it.
        return URL(fileURLWithPath: directory.path + "/" + expanded).standardizedFileURL
    }

    /// A `file:` link that carries the line and column in its fragment (`#L42C7`), for a text view to hand back when clicked.
    public func linkURL(for file: URL) -> URL {
        guard let line else { return file }
        var components = URLComponents(url: file, resolvingAgainstBaseURL: false) ?? URLComponents()
        components.fragment = "L\(line)" + (column.map { "C\($0)" } ?? "")
        return components.url ?? file
    }

    /// The line a link made by `linkURL(for:)` points at, if it has one.
    public static func line(inLink url: URL) -> Int? {
        guard url.isFileURL, let fragment = url.fragment, fragment.hasPrefix("L") else { return nil }
        return Int(fragment.dropFirst().prefix { $0.isNumber })
    }
}

public enum FileReferenceScanner {
    private static let maxLine = 10_000_000

    private static let pattern = try? NSRegularExpression(pattern: #"""
    (?<![\w/~.@+\-:])
    (  (?:~|\.{1,2})?/[\w.@+\-/]*[\w/]
     | [\w@+\-][\w.@+\-]*(?:/[\w.@+\-]*\w)+
     | [\w@+\-][\w.@+\-]*\.[A-Za-z]\w{0,7}(?=:\d|\(\d) )
    (?: :(\d+)(?::(\d+))?
      | \((\d+)(?:,\s*(\d+))?\)
      | (?=["']?,\s*line\s+(\d+)) )?
    """#, options: [.allowCommentsAndWhitespace])

    /// Every reference in `range` of `text` (all of it by default), in order.
    public static func references(in text: String, range: NSRange? = nil) -> [FileReference] {
        let scanned = range ?? NSRange(location: 0, length: (text as NSString).length)
        let source = text as NSString
        var found: [FileReference] = []
        pattern?.enumerateMatches(in: text, range: scanned) { match, _, _ in
            guard let match else { return }
            func number(_ groups: Int...) -> Int? {
                for group in groups where match.range(at: group).location != NSNotFound {
                    if let value = Int(source.substring(with: match.range(at: group))), (1 ... maxLine).contains(value) { return value }
                }
                return nil
            }
            found.append(FileReference(
                range: match.range(at: 1), path: source.substring(with: match.range(at: 1)),
                line: number(2, 4, 6), column: number(3, 5)
            ))
        }
        return found
    }
}
