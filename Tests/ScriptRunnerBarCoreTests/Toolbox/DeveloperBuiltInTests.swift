@testable import ScriptRunnerBarCore
import XCTest

/// The developer built-ins that read or compute only; the ones that open apps or call GitHub aren't run here.
@MainActor
final class DeveloperBuiltInTests: XCTestCase {
    private func makeRepo(_ fixture: ScriptFixture, files: [String: String]) throws -> URL {
        for (name, contents) in files { try fixture.makeFile(name, contents: contents, executable: false) }
        try runGit(["init", "-q", "."], in: fixture.directory)
        try runGit(["add", "."], in: fixture.directory)
        try runGit(["commit", "-q", "-m", "feat: first"], in: fixture.directory)
        return fixture.directory
    }

    // MARK: - Reference tools

    func testCronExplainsEachFieldAndListsFiveRuns() throws {
        let run = try runBuiltIn("cron-explain.py", ["*/15 9-17 * * 1-5"])
        XCTAssertEqual(run.outcome, .success, run.output)
        for expected in ["every 15 minutes", "9, 10, 11", "Mon, Tue, Wed, Thu, Fri", "Next runs"] {
            XCTAssertTrue(run.output.contains(expected), "missing \(expected):\n\(run.output)")
        }
        XCTAssertEqual(run.output.components(separatedBy: "\n").filter { $0.contains(" in ") && $0.contains("20") }.count, 5, run.output)
    }

    func testCronAcceptsNamesAndAliases() throws {
        XCTAssertEqual(try runBuiltIn("cron-explain.py", ["@daily"]).outcome, .success)
        let run = try runBuiltIn("cron-explain.py", ["0 12 1 jan,jul mon"])
        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("Jan, Jul"), run.output)
    }

    func testCronRefusesWhatItCannotReadWithTheRightExitCodes() throws {
        XCTAssertEqual(try runBuiltIn("cron-explain.py", ["* * *"]).outcome, .failure(exitCode: 64))
        XCTAssertEqual(try runBuiltIn("cron-explain.py").outcome, .failure(exitCode: 64))
        let outOfRange = try runBuiltIn("cron-explain.py", ["61 * * * *"])
        XCTAssertEqual(outOfRange.outcome, .failure(exitCode: 1))
        XCTAssertTrue(outOfRange.output.contains("outside 0-59"), outOfRange.output)
    }

    func testCronNeverRunsOnAnImpossibleDate() throws {
        let run = try runBuiltIn("cron-explain.py", ["0 0 31 2 *"])
        XCTAssertTrue(run.output.contains("never runs"), run.output)
    }

    func testWorldClockConvertsAGivenTimeBetweenZones() throws {
        let run = try runBuiltIn("world-clock.py", ["12:00", "UTC"])
        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("Bengaluru") && run.output.contains("17:30"), "noon UTC is 17:30 in India:\n\(run.output)")
        XCTAssertTrue(run.output.contains("Tokyo") && run.output.contains("21:00"), run.output)
    }

    func testWorldClockRefusesABadTimeOrZone() throws {
        XCTAssertEqual(try runBuiltIn("world-clock.py", ["25:99"]).outcome, .failure(exitCode: 64))
        XCTAssertEqual(try runBuiltIn("world-clock.py", ["9:00", "Mars/Base"]).outcome, .failure(exitCode: 1))
    }

    // MARK: - Files

    func testEnvCompareNamesDifferencesAndNeverPrintsAValue() throws {
        let fixture = try ScriptFixture()
        let left = try fixture.makeFile("l.env", contents: "A=1\nB=hunter2\n# note\nexport C=3\nONLY_L=x\n", executable: false)
        let right = try fixture.makeFile("r.env", contents: "A=1\nB=zq-other-9\nC=3\nONLY_R=y\n", executable: false)
        let run = try runBuiltIn("env-diff.sh", [left.path, right.path])

        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("ONLY_L") && run.output.contains("ONLY_R") && run.output.contains("Set differently"), run.output)
        XCTAssertTrue(run.output.contains("2 the same · 1 different · 1 only left · 1 only right"), run.output)
        for value in ["hunter2", "zq-other-9"] {
            XCTAssertFalse(run.output.contains(value), "a value was printed: \(value)\n\(run.output)")
        }
    }

    func testEnvCompareOfIdenticalFilesSaysSo() throws {
        let fixture = try ScriptFixture()
        let one = try fixture.makeFile("one.env", contents: "A=1\nB=2\n", executable: false)
        let two = try fixture.makeFile("two.env", contents: "B=2\nA=1\n", executable: false)
        let run = try runBuiltIn("env-diff.sh", [one.path, two.path])
        XCTAssertTrue(run.output.contains("The same 2 variables"), run.output)
    }

    func testEnvCompareNeedsTwoRealFiles() throws {
        XCTAssertEqual(try runBuiltIn("env-diff.sh").outcome, .failure(exitCode: 64))
        XCTAssertEqual(try runBuiltIn("env-diff.sh", ["/no/such", "/no/such/either"]).outcome, .failure(exitCode: 1))
    }

    func testFileDiffShowsWhatChanged() throws {
        let fixture = try ScriptFixture()
        let old = try fixture.makeFile("old.txt", contents: "one\ntwo\nthree\n", executable: false)
        let new = try fixture.makeFile("new.txt", contents: "one\n2\nthree\nfour\n", executable: false)
        let run = try runBuiltIn("file-diff.sh", [old.path, new.path])

        XCTAssertEqual(run.outcome, .success, "a difference is an answer, not a failure:\n\(run.output)")
        XCTAssertTrue(run.output.contains("-two") && run.output.contains("+2") && run.output.contains("+four"), run.output)
        XCTAssertTrue(run.output.contains("+2 added · -1 removed"), run.output)
    }

    func testFileDiffOfIdenticalFiles() throws {
        let fixture = try ScriptFixture()
        let file = try fixture.makeFile("same.txt", contents: "x\n", executable: false)
        XCTAssertTrue(try runBuiltIn("file-diff.sh", [file.path, file.path]).output.contains("identical"))
    }

    // MARK: - Projects

    func testTodoFinderCountsTagsIncludingUntrackedFilesAndIgnoresLookalikes() throws {
        let fixture = try ScriptFixture()
        let repo = try makeRepo(fixture, files: ["a.swift": "let x = 1 // TODO: later\n// FIXME bug\nprint(\"TODOs are fine\")\n", "run.sh": "# HACK\n"])
        try fixture.makeFile("untracked.swift", contents: "// XXX look\n", executable: false)
        let run = try runBuiltIn("todo-finder.sh", [repo.path])

        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("4 markers"), run.output)
        XCTAssertTrue(run.output.contains("untracked.swift:1"), run.output)
        XCTAssertFalse(run.output.contains("TODOs are fine"), "only whole words count")
    }

    func testTodoFinderOnACleanProject() throws {
        let fixture = try ScriptFixture()
        let repo = try makeRepo(fixture, files: ["a.swift": "let x = 1\n"])
        XCTAssertTrue(try runBuiltIn("todo-finder.sh", [repo.path]).output.contains("Nothing to do here"))
    }

    func testLinesOfCodeGroupsByLanguage() throws {
        let fixture = try ScriptFixture()
        let repo = try makeRepo(fixture, files: ["a.swift": "1\n2\n3\n", "b.swift": "1\n", "c.sh": "1\n2\n"])
        let run = try runBuiltIn("loc-count.sh", [repo.path])

        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains(".swift") && run.output.contains("4 lines"), run.output)
        XCTAssertTrue(run.output.contains("6 lines in 3 files"), run.output)
    }

    func testChangelogGroupsCommitsByTypeSinceTheLatestTag() throws {
        let fixture = try ScriptFixture()
        let repo = try makeRepo(fixture, files: ["a.txt": "a"])
        try runGit(["tag", "v1.0.0"], in: repo)
        for subject in ["feat(ui)!: new sidebar", "fix: typo", "tidy things up", "docs: explain"] {
            try runGit(["commit", "--allow-empty", "-q", "-m", subject], in: repo)
        }
        let run = try runBuiltIn("git-changelog.sh", [repo.path])

        XCTAssertEqual(run.outcome, .success, run.output)
        for expected in ["since v1.0.0", "### Features", "- new sidebar", "### Fixes", "- typo", "### Documentation", "### Other changes", "- tidy things up"] {
            XCTAssertTrue(run.output.contains(expected), "missing \(expected):\n\(run.output)")
        }
        XCTAssertFalse(run.output.contains("first"), "commits before the tag don't belong")
    }

    func testChangelogRefusesAnUnknownStartAndANonRepository() throws {
        let fixture = try ScriptFixture()
        let repo = try makeRepo(fixture, files: ["a.txt": "a"])
        XCTAssertEqual(try runBuiltIn("git-changelog.sh", [repo.path, "no-such-tag"]).outcome, .failure(exitCode: 1))
        let plain = try ScriptFixture()
        XCTAssertEqual(try runBuiltIn("git-changelog.sh", [plain.directory.path]).outcome, .failure(exitCode: 1))
    }

    func testLargestFilesFindsADeletedBlobStillInHistory() throws {
        let fixture = try ScriptFixture()
        let repo = try makeRepo(fixture, files: ["keep.txt": "small"])
        try fixture.makeFile("big.bin", contents: String(repeating: "x", count: 200_000), executable: false)
        try runGit(["add", "."], in: repo)
        try runGit(["commit", "-q", "-m", "add big"], in: repo)
        try runGit(["rm", "-q", "big.bin"], in: repo)
        try runGit(["commit", "-q", "-m", "remove big"], in: repo)
        let run = try runBuiltIn("git-large-files.sh", [repo.path])

        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("big.bin") && run.output.contains("deleted, still in history"), run.output)
        XCTAssertTrue(run.output.contains("keep.txt") && run.output.contains("still in the project"), run.output)
    }

    func testProjectScriptsAskForAProjectAndRefuseAMissingFolder() throws {
        for script in ["todo-finder.sh", "loc-count.sh", "outdated-deps.sh", "git-changelog.sh", "git-large-files.sh", "project-open.sh"] {
            XCTAssertEqual(try runBuiltIn(script).outcome, .failure(exitCode: 64), "\(script) with no project")
            XCTAssertEqual(try runBuiltIn(script, ["/no/such/folder"]).outcome, .failure(exitCode: 1), "\(script) with a missing folder")
        }
    }

    func testOpenProjectRefusesAPlaceItDoesNotKnow() throws {
        let fixture = try ScriptFixture()
        XCTAssertEqual(try runBuiltIn("project-open.sh", [fixture.directory.path, "Emacs"]).outcome, .failure(exitCode: 64))
    }

    func testOutdatedDependenciesSaysWhenThereIsNothingToCheck() throws {
        let fixture = try ScriptFixture()
        let run = try runBuiltIn("outdated-deps.sh", [fixture.directory.path])
        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("No package.json"), run.output)
    }

    // MARK: - Typed arguments

    func testProjectScriptsDeclareTypedArgumentsSoTheAppShowsAPicker() throws {
        let tools = Toolbox.scripts.filter { ["todo-finder.sh", "loc-count.sh", "git-changelog.sh", "project-open.sh"].contains($0.filename) }
        XCTAssertEqual(tools.count, 4)
        for tool in tools {
            let script = Script(builtIn: tool, cachedIn: URL(fileURLWithPath: "/tmp"))
            XCTAssertEqual(script.argumentSpecs.first?.kind, .repo, "\(tool.filename) should start with a repo picker")
        }
        let open = try XCTUnwrap(Toolbox.scripts.first { $0.filename == "project-open.sh" })
        let spec = try XCTUnwrap(Script(builtIn: open, cachedIn: URL(fileURLWithPath: "/tmp")).argumentSpecs.last)
        XCTAssertEqual(spec.choices, ["VS Code", "Cursor", "Zed", "Xcode", "Terminal", "Finder"])
        XCTAssertEqual(spec.defaultValue, "VS Code")
    }
}
