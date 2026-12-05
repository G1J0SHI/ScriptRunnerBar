import Foundation

public struct SearchOptions: Equatable, Sendable {
    public var query: String
    public var isRegex: Bool
    public var isCaseSensitive: Bool
    public var matchesWholeWords: Bool

    public init(query: String, isRegex: Bool = false, isCaseSensitive: Bool = false, matchesWholeWords: Bool = false) {
        self.query = query
        self.isRegex = isRegex
        self.isCaseSensitive = isCaseSensitive
        self.matchesWholeWords = matchesWholeWords
    }
}

public struct SearchMatch: Equatable, Identifiable, Sendable {
    public let path: String
    public let line: Int
    public let column: Int
    public let length: Int
    public let lineText: String

    public var id: String { "\(path):\(line):\(column)" }
}

public enum SearchError: LocalizedError, Equatable {
    case emptyQuery
    case invalidPattern(String)

    public var errorDescription: String? {
        switch self {
        case .emptyQuery: "Type something to search for."
        case .invalidPattern(let reason): "That isn\u{2019}t a valid pattern: \(reason)"
        }
    }
}

public struct ReplaceReport: Equatable, Sendable {
    public var replacements = 0
    public var filesChanged = 0
    public var skipped: [SearchMatch] = []
}

/// Search and replace across scripts and the helper files they source. One line at a time.
public enum ProjectSearch {
    private static let maxFileBytes = 5_000_000

    /// The files to search: each script, and the helpers it sources, once each.
    public static func files(for scripts: [Script], includingHelpers: Bool = true) -> [URL] {
        var seen = Set<String>(), result: [URL] = []
        func add(_ url: URL) {
            if seen.insert(url.resolvingSymlinksInPath().path).inserted { result.append(url) }
        }
        for script in scripts where script.isUserFile {
            add(script.url)
            guard includingHelpers, let text = try? String(contentsOf: script.url, encoding: .utf8) else { continue }
            HelperIndex.sourcedFiles(in: text, scriptURL: script.url).forEach(add)
        }
        return result
    }

    public static func search(_ options: SearchOptions, in files: [URL], limit: Int = 2000) throws -> [SearchMatch] {
        let regex = try makeRegex(options)
        var matches: [SearchMatch] = []
        for url in files {
            guard let text = readableText(at: url) else { continue }
            for (index, line) in text.components(separatedBy: "\n").enumerated() {
                let range = NSRange(line.startIndex..., in: line)
                for found in regex.matches(in: line, range: range) where found.range.length > 0 {
                    matches.append(SearchMatch(path: url.path, line: index + 1, column: found.range.location + 1, length: found.range.length, lineText: line))
                    if matches.count >= limit { return matches }
                }
            }
        }
        return matches
    }

    /// Replaces every match on the given lines (`path:line` keys from `SearchMatch`), or everywhere when `only` is nil.
    /// Each file's text is saved to its version history first, so a replace can always be undone.
    @discardableResult
    public static func replace(
        _ options: SearchOptions, with replacement: String, matches: [SearchMatch], only selected: Set<String>? = nil,
        history: VersionStore? = nil
    ) throws -> ReplaceReport {
        let regex = try makeRegex(options)
        let template = options.isRegex ? replacement : NSRegularExpression.escapedTemplate(for: replacement)
        var report = ReplaceReport()

        let wanted = matches.filter { selected == nil || selected?.contains($0.id) == true }
        for (path, fileMatches) in Dictionary(grouping: wanted, by: \.path) {
            guard let text = readableText(at: URL(fileURLWithPath: path)) else { continue }
            var lines = text.components(separatedBy: "\n")
            var changed = false
            for lineNumber in Set(fileMatches.map(\.line)) {
                let expected = fileMatches.first { $0.line == lineNumber }?.lineText
                guard lineNumber <= lines.count, lines[lineNumber - 1] == expected else {
                    report.skipped += fileMatches.filter { $0.line == lineNumber }
                    continue
                }
                let line = lines[lineNumber - 1]
                let range = NSRange(line.startIndex..., in: line)
                let count = regex.numberOfMatches(in: line, range: range)
                lines[lineNumber - 1] = regex.stringByReplacingMatches(in: line, range: range, withTemplate: template)
                report.replacements += count
                changed = changed || count > 0
            }
            guard changed else { continue }
            _ = try? history?.record(text, for: URL(fileURLWithPath: path).path)
            let updated = lines.joined(separator: "\n")
            try updated.write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
            _ = try? history?.record(updated, for: URL(fileURLWithPath: path).path)
            report.filesChanged += 1
        }
        return report
    }

    private static func makeRegex(_ options: SearchOptions) throws -> NSRegularExpression {
        guard !options.query.isEmpty else { throw SearchError.emptyQuery }
        var pattern = options.isRegex ? options.query : NSRegularExpression.escapedPattern(for: options.query)
        if options.matchesWholeWords { pattern = "\\b(?:\(pattern))\\b" }
        do {
            return try NSRegularExpression(pattern: pattern, options: options.isCaseSensitive ? [] : [.caseInsensitive])
        } catch {
            throw SearchError.invalidPattern(error.localizedDescription)
        }
    }

    /// Text files only: not too large, valid UTF-8.
    private static func readableText(at url: URL) -> String? {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= maxFileBytes, let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
