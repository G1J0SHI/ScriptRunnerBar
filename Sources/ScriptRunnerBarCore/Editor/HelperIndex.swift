import Foundation

public struct HelperFunction: Equatable, Sendable {
    public let name: String
    public let path: String
    public let line: Int
}

/// Which functions a script can call, including those from the helper files it sources, and where they are defined.
public enum HelperIndex {
    private static let maxDepth = 3

    private static let sourceLine = #"(?:^|[;&|]\s*|&&\s*)(?:source|\.)\s+("(?:\$\([^)\n]*\)|[^"\n])+"|'[^'\n]+'|\S+)"#

    private static let ownFolderForms = [
        "${0:A:h}", "$(dirname \"$0\")", "$(dirname $0)", "${0%/*}", "${(%):-%x}", "$SCRIPT_DIR", "${SCRIPT_DIR}",
        "$(dirname \"${BASH_SOURCE[0]}\")", "$(dirname \"${(%):-%x}\")",
    ]

    /// The files a script sources: `source "${0:A:h}/.ui.sh"`, `. ~/lib.sh`, `source ../shared.sh`. Only files that exist.
    public static func sourcedFiles(in text: String, scriptURL: URL, home: String = NSHomeDirectory()) -> [URL] {
        guard let regex = try? NSRegularExpression(pattern: sourceLine, options: [.anchorsMatchLines]) else { return [] }
        let directory = scriptURL.deletingLastPathComponent()
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            let raw = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            guard let path = resolve(raw, relativeTo: directory, home: home) else { return nil }
            let url = URL(fileURLWithPath: path).standardizedFileURL
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
    }

    /// Expands `~`, `$HOME` and the forms that mean "this script's folder"; nil if anything else is left to guess.
    static func resolve(_ raw: String, relativeTo directory: URL, home: String) -> String? {
        var path = raw
        let here = directory.path
        for form in ownFolderForms { path = path.replacingOccurrences(of: form, with: here) }
        path = path.replacingOccurrences(of: "${HOME}", with: home).replacingOccurrences(of: "$HOME", with: home)
        if path.hasPrefix("~/") { path = home + path.dropFirst() }
        guard !path.contains("$"), !path.contains("`") else { return nil }
        return path.hasPrefix("/") ? path : here + "/" + path
    }

    /// `name() {`, `function name {` and `function name() {`, indented or not.
    public static func functions(in text: String, path: String) -> [HelperFunction] {
        guard let regex = try? NSRegularExpression(pattern: #"^\s*(?:function\s+([A-Za-z_][\w:.-]*)|([A-Za-z_][\w:.-]*)\s*\(\s*\))"#) else { return [] }
        return text.components(separatedBy: "\n").enumerated().compactMap { index, line in
            let ns = line as NSString
            guard let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
            let group = match.range(at: 1).location != NSNotFound ? 1 : 2
            return HelperFunction(name: ns.substring(with: match.range(at: group)), path: path, line: index + 1)
        }
    }

    /// Everything the script can call by name: its own functions, and its helpers' (their helpers too, a few levels down).
    /// A function defined in the script itself wins over one with the same name in a helper.
    public static func index(forScriptAt url: URL, text: String) -> [String: HelperFunction] {
        var found: [String: HelperFunction] = [:], visited = Set<String>()
        func visit(_ fileURL: URL, text: String, depth: Int) {
            guard visited.insert(fileURL.resolvingSymlinksInPath().path).inserted else { return }
            for function in functions(in: text, path: fileURL.path) where found[function.name] == nil { found[function.name] = function }
            guard depth < maxDepth else { return }
            for helper in sourcedFiles(in: text, scriptURL: fileURL) {
                if let helperText = try? String(contentsOf: helper, encoding: .utf8) { visit(helper, text: helperText, depth: depth + 1) }
            }
        }
        visit(url, text: text, depth: 0)
        return found
    }

    /// The identifier under `offset` (UTF-16), for command-click.
    public static func word(at offset: Int, in text: String) -> String? {
        let ns = text as NSString
        guard offset >= 0, offset <= ns.length else { return nil }
        func isPart(_ unit: unichar) -> Bool {
            guard let scalar = Unicode.Scalar(unit) else { return false }
            return CharacterSet.alphanumerics.contains(scalar) || "_-:.".unicodeScalars.contains(scalar)
        }
        var start = offset, end = offset
        while start > 0, isPart(ns.character(at: start - 1)) { start -= 1 }
        while end < ns.length, isPart(ns.character(at: end)) { end += 1 }
        let word = ns.substring(with: NSRange(location: start, length: end - start)).trimmingCharacters(in: CharacterSet(charactersIn: "-:."))
        return word.isEmpty ? nil : word
    }

    /// Every use of a function across these files, whole word only; its own definition line is left out.
    public static func usages(of name: String, in files: [URL], definition: HelperFunction? = nil) -> [SearchMatch] {
        let found = (try? ProjectSearch.search(SearchOptions(query: name, isCaseSensitive: true, matchesWholeWords: true), in: files)) ?? []
        return found.filter { !(definition != nil && $0.path == definition?.path && $0.line == definition?.line) }
    }
}
