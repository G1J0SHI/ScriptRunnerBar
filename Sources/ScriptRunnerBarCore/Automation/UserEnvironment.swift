import Foundation

public enum EnvironmentVariableName {
    /// Letters, digits and underscores, not starting with a digit.
    public static func isValid(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, first == "_" || (first.isASCII && CharacterSet.letters.contains(first)) else { return false }
        return name.unicodeScalars.allSatisfy { $0 == "_" || ($0.isASCII && CharacterSet.alphanumerics.contains($0)) }
    }
}

/// Extra PATH folders and variables given to every script, for the tools your Homebrew or version manager adds, and
/// the folders your repositories live in.
public struct UserEnvironment: Codable, Equatable, Sendable {
    public var extraPath: [String]
    public var variables: [String: String]
    public var codeFolders: [String]

    public static let codeFoldersVariable = "SCRIPTRUNNERBAR_CODE_FOLDERS"

    public init(extraPath: [String] = [], variables: [String: String] = [:], codeFolders: [String] = []) {
        self.extraPath = extraPath
        self.variables = variables
        self.codeFolders = codeFolders
    }

    /// Preferences saved before code folders existed have no such key; they must still load.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        extraPath = try container.decodeIfPresent([String].self, forKey: .extraPath) ?? []
        variables = try container.decodeIfPresent([String: String].self, forKey: .variables) ?? [:]
        codeFolders = try container.decodeIfPresent([String].self, forKey: .codeFolders) ?? []
    }

    /// `~` and blanks dealt with, in the order given.
    public func expandedCodeFolders(home: String = NSHomeDirectory()) -> [String] {
        codeFolders.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .map { $0 == "~" ? home : ($0.hasPrefix("~/") ? home + $0.dropFirst() : $0) }
    }

    /// `KEY=value` lines, one per line; blank lines and `#` comments are skipped. Returns what could not be read.
    public static func parseVariables(_ text: String) -> (variables: [String: String], invalid: [String]) {
        var variables: [String: String] = [:], invalid: [String] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let equals = line.firstIndex(of: "=") else {
                invalid.append(line)
                continue
            }
            let name = String(line[..<equals]).trimmingCharacters(in: .whitespaces)
            guard EnvironmentVariableName.isValid(name), name != "PATH" else {
                invalid.append(line)
                continue
            }
            var value = String(line[line.index(after: equals)...]).trimmingCharacters(in: .whitespaces)
            if value.count >= 2, let quote = value.first, quote == "\"" || quote == "'", value.last == quote { value = String(value.dropFirst().dropLast()) }
            variables[name] = value
        }
        return (variables, invalid)
    }

    public func applying(to base: [String: String], home: String = NSHomeDirectory()) -> [String: String] {
        var environment = base
        for (name, value) in variables { environment[name] = value }
        let folders = extraPath.map { $0.hasPrefix("~/") ? home + $0.dropFirst() : $0 }.filter { !$0.isEmpty }
        if !folders.isEmpty {
            let existing = (base["PATH"] ?? "").split(separator: ":").map(String.init)
            environment["PATH"] = (folders + existing.filter { !folders.contains($0) }).joined(separator: ":")
            environment[ShellCommand.preferredPathVariable] = folders.joined(separator: ":")
        }
        let code = expandedCodeFolders(home: home)
        if !code.isEmpty { environment[Self.codeFoldersVariable] = code.joined(separator: ":") }
        return environment
    }
}

/// `# @requires pod jq`: tools a script needs, checked before it runs so the failure says what to install.
public enum DependencyCheck {
    public static func missing(for script: Script, find: (String) -> String? = { ToolLookup.executable(named: $0) }) -> [String] {
        script.requiredTools.filter { find($0) == nil }
    }

    public static func message(missing tools: [String], script: Script) -> String {
        let list = tools.map { "\u{201C}\($0)\u{201D}" }.joined(separator: ", ")
        let hint = tools.count == 1 ? "Install it (for example with Homebrew: brew install \(tools[0])), then run it again."
            : "Install them (for example with Homebrew), then run it again."
        return "\(script.displayName) needs \(list), which \(tools.count == 1 ? "isn\u{2019}t" : "aren\u{2019}t") installed. \(hint)"
    }
}
