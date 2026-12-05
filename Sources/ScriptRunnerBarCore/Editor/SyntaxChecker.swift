import Foundation
import Synchronization

public struct SyntaxIssue: Equatable, Sendable {
    public enum Severity: String, Sendable {
        case error, warning
    }

    public let severity: Severity
    public let line: Int?
    public let column: Int?
    public let message: String

    public init(severity: Severity = .error, line: Int?, column: Int? = nil, message: String) {
        self.severity = severity
        self.line = line
        self.column = column
        self.message = message
    }
}

public struct SyntaxReport: Equatable, Sendable {
    public var issues: [SyntaxIssue]
    public var wasChecked: Bool
    public var note: String?

    public var isClean: Bool { wasChecked && !issues.contains { $0.severity == .error } }

    public init(issues: [SyntaxIssue], wasChecked: Bool, note: String?) {
        self.issues = issues
        self.wasChecked = wasChecked
        self.note = note
    }
}

/// Checks a script's syntax with the language's own tool (`zsh -n`, `python3 compile`, `node --check`...),
/// without running it. When shellcheck is installed it adds its warnings for bash and sh.
public enum SyntaxChecker {
    public enum Language: String, CaseIterable, Sendable {
        case zsh, bash, sh, python, javascript, ruby, perl, swift, appleScript

        var tool: String {
            switch self {
            case .python: "python3"
            case .javascript: "node"
            case .swift: "swiftc"
            case .appleScript: "osacompile"
            default: rawValue
            }
        }
    }

    private static let timeout: TimeInterval = 10

    public static func language(shebang: String?, filename: String) -> Language? {
        if let shebang {
            let words = shebang.split(separator: " ").map(String.init)
            let interpreter = words.first.map { ($0 as NSString).lastPathComponent } ?? ""
            let name = interpreter == "env" ? (words.dropFirst().first { !$0.hasPrefix("-") } ?? "") : interpreter
            if let found = fromName(name) { return found }
        }
        return fromName((filename as NSString).pathExtension.lowercased())
    }

    private static func fromName(_ name: String) -> Language? {
        switch name {
        case "zsh": .zsh
        case "bash": .bash
        case "sh", "dash", "ksh": .sh
        case "python", "python3", "py": .python
        case "node", "nodejs", "js", "mjs", "cjs": .javascript
        case "ruby", "rb": .ruby
        case "perl", "pl": .perl
        case "swift": .swift
        case "applescript", "scpt", "osascript": .appleScript
        default: nil
        }
    }

    /// The command that checks `file`, without running anything in it.
    static func arguments(for language: Language, file: String) -> [String] {
        switch language {
        case .zsh, .bash, .sh: [language.tool, "-n", file]
        case .python:
            ["python3", "-c", "import sys\ntry:\n compile(open(sys.argv[1]).read(), sys.argv[1], 'exec')\n"
                + "except SyntaxError as e:\n print(f'{e.lineno}:{e.offset or 0}: {e.msg}')\n sys.exit(1)", file]
        case .javascript: ["node", "--check", file]
        case .ruby: ["ruby", "-c", file]
        case .perl: ["perl", "-c", file]
        case .swift: ["swiftc", "-parse", file]
        case .appleScript: ["osacompile", "-o", file + ".scpt", file]
        }
    }

    /// Checks text that may not be saved yet, through a temporary file named like the script.
    public static func check(
        contents: String, shebang: String? = nil, filename: String,
        scratch: URL = URL(fileURLWithPath: NSTemporaryDirectory())
    ) -> SyntaxReport {
        guard let language = language(shebang: shebang ?? ScriptMetadataParser.shebang(in: contents), filename: filename) else {
            return SyntaxReport(issues: [], wasChecked: false, note: "No syntax checker for this kind of file.")
        }
        let folder = scratch.appendingPathComponent("srb-check-\(UUID().uuidString)")
        let file = folder.appendingPathComponent((filename as NSString).lastPathComponent)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try contents.write(to: file, atomically: true, encoding: .utf8)
        } catch {
            return SyntaxReport(issues: [], wasChecked: false, note: "Couldn\u{2019}t prepare the file to check: \(error.localizedDescription)")
        }

        guard let tool = ToolLookup.executable(named: language.tool) else {
            return SyntaxReport(issues: [], wasChecked: false, note: "\(language.tool) isn\u{2019}t installed, so \(language.rawValue) can\u{2019}t be checked.")
        }
        var arguments = arguments(for: language, file: file.path)
        arguments[0] = tool
        let result = run(arguments)
        var issues = result.timedOut ? [] : parse(result.output, language: language, status: result.status)
        if result.timedOut { issues = [SyntaxIssue(line: nil, message: "The check took too long and was stopped.")] }
        if language == .bash || language == .sh { issues += shellcheck(file: file.path) }
        return SyntaxReport(issues: issues.sorted { ($0.line ?? 0) < ($1.line ?? 0) }, wasChecked: true, note: nil)
    }

    // MARK: - Reading each tool's output

    static func parse(_ output: String, language: Language, status: Int32 = 1) -> [SyntaxIssue] {
        let lines = output.components(separatedBy: "\n")
        if status == 0 { return [] }
        switch language {
        case .zsh: return matches(lines, pattern: #"^.+?:(\d+): (.*)$"#)
        case .bash, .sh: return matches(lines, pattern: #"^.+?: line (\d+): (.*)$"#)
        case .python: return matches(lines, pattern: #"^(\d+):(\d+): (.*)$"#, hasColumn: true)
        case .javascript: return parseNode(lines)
        case .ruby: return parseRuby(lines)
        case .perl: return parsePerl(lines)
        case .swift: return parseCompiler(output)
        case .appleScript: return matches(lines, pattern: #"^.+?:(\d+): (?:error: )?(.*)$"#)
        }
    }

    private static func matches(_ lines: [String], pattern: String, hasColumn: Bool = false) -> [SyntaxIssue] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return lines.compactMap { line in
            let range = NSRange(line.startIndex..., in: line)
            guard let match = regex.firstMatch(in: line, range: range), let number = capture(1, match, line).flatMap({ Int($0) }) else { return nil }
            let column = hasColumn ? capture(2, match, line).flatMap { Int($0) }.flatMap { $0 > 0 ? $0 : nil } : nil
            return SyntaxIssue(line: number, column: column, message: capture(hasColumn ? 3 : 2, match, line) ?? "syntax error")
        }
    }

    private static func firstMatch(in lines: [String], pattern: String) -> (String, NSTextCheckingResult)? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        for line in lines {
            if let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) { return (line, match) }
        }
        return nil
    }

    private static func capture(_ index: Int, _ match: NSTextCheckingResult, _ text: String) -> String? {
        Range(match.range(at: index), in: text).map { String(text[$0]) }
    }

    /// `path:LINE` on the first line, then the code, a caret, and `SyntaxError: message`.
    private static func parseNode(_ lines: [String]) -> [SyntaxIssue] {
        guard let first = lines.first, let colon = first.lastIndex(of: ":"), let number = Int(first[first.index(after: colon)...]) else { return [] }
        let message = lines.first { $0.hasPrefix("SyntaxError:") }.map { String($0.dropFirst("SyntaxError:".count)).trimmingCharacters(in: .whitespaces) }
        let caret = lines.dropFirst(2).first { $0.contains("^") }
        return [SyntaxIssue(line: number, column: caret.flatMap { $0.firstIndex(of: "^") }.map { caret!.distance(from: caret!.startIndex, to: $0) + 1 },
                            message: message ?? "syntax error")]
    }

    /// Ruby 3.4+: `ruby: file:LINE: syntax errors found`, then a quoted snippet whose `^~ message` line says what's wrong.
    /// The macOS system ruby is older and prints `file:LINE: syntax error, unexpected ...` on its own.
    private static func parseRuby(_ lines: [String]) -> [SyntaxIssue] {
        guard let (line, match) = firstMatch(in: lines, pattern: #"^(?:ruby: )?[^\s].*?:(\d+): (.*)$"#),
              let number = capture(1, match, line).flatMap({ Int($0) })
        else { return [] }
        let detail = lines.compactMap { line -> String? in
            guard line.contains("| ^"), let tilde = line.firstIndex(of: "~") else { return nil }
            return line[line.index(after: tilde)...].trimmingCharacters(in: .whitespaces)
        }.first
        return [SyntaxIssue(line: number, message: detail ?? capture(2, match, line) ?? "syntax error")]
    }

    /// `message at FILE line N, near "..."`; the first one is the cause and the rest follow from it.
    private static func parsePerl(_ lines: [String]) -> [SyntaxIssue] {
        guard let (line, match) = firstMatch(in: lines, pattern: #"^(.*) at .+? line (\d+)(.*)$"#),
              let number = capture(2, match, line).flatMap({ Int($0) })
        else { return [] }
        let near = (capture(3, match, line) ?? "").trimmingCharacters(in: CharacterSet(charactersIn: ", ."))
        return [SyntaxIssue(line: number, message: [capture(1, match, line), near.isEmpty ? nil : near].compactMap(\.self).joined(separator: ", "))]
    }

    static func parseShellcheck(_ output: String) -> [SyntaxIssue] { parseCompiler(output) }

    /// The `file:line:column: error: message` form used by shellcheck (`-f gcc`) and swiftc. Notes and code excerpts are ignored.
    static func parseCompiler(_ output: String) -> [SyntaxIssue] {
        guard let regex = try? NSRegularExpression(pattern: #"^.+?:(\d+):(\d+): (error|warning|note|info): (.*)$"#) else { return [] }
        return output.components(separatedBy: "\n").compactMap { line in
            guard let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let number = capture(1, match, line).flatMap({ Int($0) })
            else { return nil }
            return SyntaxIssue(severity: capture(3, match, line) == "error" ? .error : .warning, line: number,
                               column: capture(2, match, line).flatMap { Int($0) }, message: capture(4, match, line) ?? "")
        }
    }

    private static func shellcheck(file: String) -> [SyntaxIssue] {
        guard let tool = ToolLookup.executable(named: "shellcheck") else { return [] }
        return parseShellcheck(run([tool, "-f", "gcc", file]).output)
    }

    // MARK: - Running tools

    private static func run(_ arguments: [String]) -> (output: String, status: Int32, timedOut: Bool) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: arguments[0])
        process.arguments = Array(arguments.dropFirst())
        process.environment = ShellCommand.environment(from: ProcessInfo.processInfo.environment)
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return ("", 127, false) }

        // Drained while the tool runs: a pipe holds about 64 KB, so a chatty checker would otherwise block on a full
        // pipe until the timeout. After the tool exits, a process it left behind can't hold the result up for long.
        let collected = Mutex(Data())
        let drained = DispatchSemaphore(value: 0)
        let reading = pipe.fileHandleForReading
        DispatchQueue.global().async {
            while true {
                let chunk = reading.availableData
                if chunk.isEmpty { break }
                collected.withLock { $0.append(chunk) }
            }
            drained.signal()
        }

        var timedOut = false
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning {
            if Date() > deadline {
                timedOut = true
                ProcessGroup.terminate(process.processIdentifier, after: 1)
                break
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        process.waitUntilExit()
        _ = drained.wait(timeout: .now() + 1)
        let data = collected.withLock { $0 }
        return (String(decoding: data, as: UTF8.self), process.terminationStatus, timedOut)
    }
}
