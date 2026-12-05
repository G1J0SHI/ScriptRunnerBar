import Foundation
import ScriptRunnerBarCore

enum Check: Command {
    static let spec = CommandSpec(
        name: "check",
        abstract: "Check scripts for syntax errors without running them.",
        discussion: "With no names, checks every script in your folder. Exits 1 if any has an error, so it works as a pre-commit hook.",
        options: [
            .scriptsDirectory,
            .flag("json", help: "Print JSON."),
            .flag("strict", help: "Treat warnings (from shellcheck, when installed) as failures too."),
        ],
        positionals: [PositionalSpec(name: "scripts", help: "Scripts to check: names or paths.", isRequired: false, isVariadic: true, completion: .scripts)]
    )

    static func run(_ input: ParsedInput) throws {
        let context = CLIContext(input)
        let scripts = input.list("scripts")
        let (json, strict) = (input.flag("json"), input.flag("strict"))
        let explicit = !scripts.isEmpty
        let targets = try explicit ? scripts.map(context.script) : context.scripts.filter(\.isUserFile)

        var results: [Checked] = []
        for script in targets {
            try script.prepareToRun()
            let contents = (try? String(contentsOf: script.url, encoding: .utf8)) ?? ""
            let report = SyntaxChecker.check(contents: contents, shebang: script.shebang, filename: script.filename)
            results.append(Checked(path: script.id, report: report))
        }

        if json {
            print(Render.checkJSON(results))
        } else {
            let lines = results.flatMap { Render.checkLines($0, showSkipped: explicit) }
            if !lines.isEmpty { print(lines.joined(separator: "\n")) }
            FileHandle.standardError.write(Data((Render.checkSummary(results) + "\n").utf8))
        }
        if results.contains(where: { $0.fails(strict: strict) }) { throw ExitCode.failure }
    }
}

struct Checked {
    let path: String
    let report: SyntaxReport

    func fails(strict: Bool) -> Bool {
        report.issues.contains { $0.severity == .error || strict }
    }
}

private struct CheckIssueSummary: Encodable {
    let severity: String
    let line: Int?
    let column: Int?
    let message: String
}

extension Render {
    private struct CheckSummary: Encodable {
        let path: String
        let checked: Bool
        let clean: Bool
        let note: String?
        let issues: [CheckIssueSummary]
    }

    /// `path:line:column: error: message`, the form editors and terminals turn into clickable links.
    static func checkLines(_ checked: Checked, showSkipped: Bool) -> [String] {
        if !checked.report.wasChecked { return showSkipped ? ["\(checked.path): skipped. \(checked.report.note ?? "")"] : [] }
        return checked.report.issues.map { issue in
            let place = [issue.line, issue.line == nil ? nil : issue.column].compactMap { $0.map(String.init) }.joined(separator: ":")
            return "\(checked.path):\(place.isEmpty ? "" : place + ":") \(issue.severity.rawValue): \(issue.message)"
        }
    }

    static func checkSummary(_ results: [Checked]) -> String {
        let checked = results.filter(\.report.wasChecked)
        let broken = checked.filter { $0.report.issues.contains { $0.severity == .error } }.count
        let skipped = results.count - checked.count
        let base = "\(checked.count) checked, \(broken == 0 ? "no errors" : "\(broken) with errors")"
        return skipped == 0 ? base : base + ", \(skipped) skipped"
    }

    static func checkJSON(_ results: [Checked]) -> String {
        json(results.map { result in
            CheckSummary(
                path: result.path, checked: result.report.wasChecked, clean: result.report.isClean, note: result.report.note,
                issues: result.report.issues.map { CheckIssueSummary(severity: $0.severity.rawValue, line: $0.line, column: $0.column, message: $0.message) }
            )
        })
    }
}
