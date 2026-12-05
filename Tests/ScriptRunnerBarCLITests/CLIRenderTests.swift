@testable import ScriptRunnerBarCLI
@testable import ScriptRunnerBarCore
import XCTest

final class CLIRenderTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func script(_ path: String, header: String = "") -> Script {
        Script(url: URL(fileURLWithPath: path), metadata: ScriptMetadataParser.parse(header))
    }

    func testRelativeTimes() {
        let cases: [(TimeInterval, String)] = [
            (0, "just now"), (59, "just now"), (60, "1m ago"), (3599, "59m ago"), (3600, "1h ago"), (86400, "1d ago"), (86400 * 5, "5d ago"),
        ]
        for (seconds, expected) in cases {
            XCTAssertEqual(Render.relative(now.addingTimeInterval(-seconds), now: now), expected, "\(seconds)s")
        }
        XCTAssertEqual(Render.relative(now.addingTimeInterval(500), now: now), "just now", "a clock that runs ahead never shows a negative")
    }

    func testTablePadsColumnsAndLeavesTheLastRagged() {
        let text = Render.table(header: ["A", "BB"], rows: [["long cell", "x"], ["y", "z"]])
        XCTAssertEqual(text, "A          BB\nlong cell  x\ny          z")
    }

    func testScriptsTableMarksFavoritesAndLastRun() {
        let scripts = [script("/s/a.sh", header: "# @name: Alpha"), script("/s/tools/b.sh")]
        var history = RunHistory()
        history.record(RunRecord(scriptID: "/s/a.sh", outcome: .success, duration: 1, finishedAt: now.addingTimeInterval(-7200)))
        let table = Render.scriptsTable(scripts, favorites: ["/s/a.sh"], history: history, now: now)
        let lines = table.split(separator: "\n").map(String.init)
        XCTAssertTrue(lines[0].hasPrefix("NAME"), table)
        XCTAssertTrue(lines[1].hasPrefix("\u{2605} Alpha") && lines[1].hasSuffix("\u{2713} 2h ago"), table)
        XCTAssertTrue(lines[2].contains("b.sh") && !lines[2].contains("\u{2605}"), table)
        XCTAssertEqual(Render.scriptsTable([], favorites: [], history: RunHistory()), "No scripts.")
    }

    func testEveryArgumentKindHasAName() {
        let kinds: [ArgumentSpec.Kind] = [.text, .choice(["a"]), .number, .flag, .file, .folder, .repo, .secret]
        XCTAssertEqual(kinds.map(Render.kindName), ["text", "choice", "number", "flag", "file", "folder", "repo", "secret"])
    }

    func testHistoryTableAndJSON() throws {
        let scripts = [script("/s/a.sh", header: "# @name: Alpha")]
        let records = [
            RunRecord(scriptID: "/s/a.sh", outcome: .failure(exitCode: 2), duration: 65, finishedAt: now.addingTimeInterval(-90)),
            RunRecord(scriptID: "/gone/old.sh", outcome: .killed, duration: 1, finishedAt: now.addingTimeInterval(-86400)),
        ]
        let table = Render.historyTable(records, scripts: scripts, now: now)
        XCTAssertTrue(table.contains("Alpha") && table.contains("Failed (exit 2)") && table.contains("1m ago"), table)
        XCTAssertTrue(table.contains("old.sh"), "a deleted script still shows by file name")
        XCTAssertEqual(Render.historyTable([], scripts: [], now: now), "No runs yet.")

        let text = Render.historyJSON(records, scripts: scripts)
        let items = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]])
        XCTAssertEqual(items[0]["outcome"] as? String, "failure")
        XCTAssertEqual(items[0]["exitCode"] as? Int, 2)
        XCTAssertEqual(items[1]["outcome"] as? String, "stopped")
        XCTAssertNil(items[1]["exitCode"])
    }

    func testJSONIsStableAndKeepsSlashes() {
        let text = Render.scriptsJSON([script("/s/a.sh")], favorites: [])
        XCTAssertTrue(text.contains("\"path\" : \"/s/a.sh\""), text)
        XCTAssertEqual(Render.scriptsJSON([], favorites: []), "[\n\n]")
    }

    // MARK: - check output

    func testCheckLinesLookLikeACompilersAndEditorsCanClickThem() {
        let report = SyntaxReport(
            issues: [
                SyntaxIssue(line: 3, column: 5, message: "bad"),
                SyntaxIssue(severity: .warning, line: 9, message: "meh"),
                SyntaxIssue(line: nil, message: "odd"),
            ],
            wasChecked: true, note: nil
        )
        let lines = Render.checkLines(Checked(path: "/s/a.sh", report: report), showSkipped: false)
        XCTAssertEqual(lines, ["/s/a.sh:3:5: error: bad", "/s/a.sh:9: warning: meh", "/s/a.sh: error: odd"])
    }

    func testSkippedFilesAreOnlyMentionedWhenAskedForByName() {
        let skipped = Checked(path: "/s/n.md", report: SyntaxReport(issues: [], wasChecked: false, note: "No syntax checker."))
        XCTAssertEqual(Render.checkLines(skipped, showSkipped: false), [])
        XCTAssertEqual(Render.checkLines(skipped, showSkipped: true), ["/s/n.md: skipped. No syntax checker."])
    }

    func testCheckSummaryAndFailureRules() {
        let clean = Checked(path: "a", report: SyntaxReport(issues: [], wasChecked: true, note: nil))
        let warning = SyntaxIssue(severity: .warning, line: 1, message: "w")
        let warned = Checked(path: "b", report: SyntaxReport(issues: [warning], wasChecked: true, note: nil))
        let broken = Checked(path: "c", report: SyntaxReport(issues: [SyntaxIssue(line: 1, message: "e")], wasChecked: true, note: nil))
        let skipped = Checked(path: "d", report: SyntaxReport(issues: [], wasChecked: false, note: nil))
        XCTAssertEqual(Render.checkSummary([clean, warned]), "2 checked, no errors")
        XCTAssertEqual(Render.checkSummary([clean, broken, skipped]), "2 checked, 1 with errors, 1 skipped")
        XCTAssertFalse(warned.fails(strict: false))
        XCTAssertTrue(warned.fails(strict: true), "--strict makes warnings fail too")
        XCTAssertTrue(broken.fails(strict: false))
        XCTAssertFalse(skipped.fails(strict: true))
    }

    func testCheckJSONSaysWhetherAFileWasChecked() throws {
        let skipped = Checked(path: "d", report: SyntaxReport(issues: [], wasChecked: false, note: "no checker"))
        let items = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(Render.checkJSON([skipped]).utf8)) as? [[String: Any]])
        XCTAssertEqual(items.first?["checked"] as? Bool, false)
        XCTAssertEqual(items.first?["clean"] as? Bool, false, "unchecked is not clean")
        XCTAssertEqual(items.first?["note"] as? String, "no checker")
    }
}

final class CLIDoctorTests: XCTestCase {
    private func environment(
        folderExists: Bool = true, tools: Set<String> = Set(Doctor.optionalTools + ["zsh"]), path: [String] = ["/Users/me/.local/bin"], app: Bool = true
    ) -> DoctorEnvironment {
        DoctorEnvironment(
            scriptsDirectory: URL(fileURLWithPath: "/Users/me/Scripts"), scriptCount: 12, path: path, home: "/Users/me", appInstalled: app,
            toolExists: { tools.contains($0) }, directoryExists: { _ in folderExists }
        )
    }

    func testAHealthySetupHasNoProblemsOrWarnings() {
        let checks = Doctor.checks(environment())
        XCTAssertTrue(checks.allSatisfy { $0.level == .ok }, "\(checks)")
        XCTAssertTrue(checks[0].title.contains("12 scripts"))
    }

    func testAMissingFolderOrZshIsAProblem() {
        XCTAssertEqual(Doctor.checks(environment(folderExists: false)).filter { $0.level == .problem }.count, 1)
        let noZsh = Doctor.checks(environment(tools: []))
        XCTAssertTrue(noZsh.contains { $0.level == .problem && $0.title.contains("zsh") })
    }

    func testAMissingPathEntryIsAWarningWithTheFix() throws {
        let check = try XCTUnwrap(Doctor.checks(environment(path: ["/usr/bin"])).first { $0.title.contains("PATH") })
        XCTAssertEqual(check.level, .warning)
        XCTAssertTrue(check.hint?.contains("export PATH") == true)
    }

    func testMissingOptionalToolsAreNamedButNeverAProblem() throws {
        let checks = Doctor.checks(environment(tools: ["zsh", "git"]))
        let tools = try XCTUnwrap(checks.first { $0.title.hasPrefix("Optional tools missing") })
        XCTAssertEqual(tools.level, .warning)
        XCTAssertTrue(tools.title.contains("shellcheck") && !tools.title.contains("git"), tools.title)
        XCTAssertFalse(checks.contains { $0.level == .problem })
    }

    func testRenderingMarksEachLevelAndIndentsHints() {
        let text = Doctor.render([DoctorCheck(.ok, "fine"), DoctorCheck(.warning, "hmm", hint: "do this"), DoctorCheck(.problem, "bad")])
        XCTAssertEqual(text, "\u{2713} fine\n! hmm\n    do this\n\u{2717} bad")
    }

    func testTheScriptArgumentSeparator() {
        XCTAssertEqual(Run.scriptArguments(["--", "--json"]), ["--json"])
        XCTAssertEqual(Run.scriptArguments(["--json"]), ["--json"])
        XCTAssertEqual(Run.scriptArguments(["a", "--", "b"]), ["a", "--", "b"], "only a leading one is a separator")
        XCTAssertEqual(ShellQuote.quote("/a/b-c.sh"), "/a/b-c.sh")
        XCTAssertEqual(ShellQuote.quote("it's here"), "'it'\\''s here'")
    }
}
