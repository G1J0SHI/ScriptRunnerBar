@testable import ScriptRunnerBarCore
import XCTest

/// Port Check, the zsh workstation tools and the two git tools, against real sockets, processes and repositories.
@MainActor
final class WorkstationToolsTests: XCTestCase {
    // MARK: - Helpers

    private func environment(_ variables: [String: String], extraPath: [String] = []) -> UserEnvironment {
        UserEnvironment(extraPath: extraPath, variables: variables)
    }

    // MARK: - Port Check

    func testAnOpenPortIsReportedOpenAndTheRunSucceeds() throws {
        let port = try listeningPort()
        let run = try runBuiltIn("port-check.py", ["127.0.0.1", "\(port)", "2"])
        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("\(port)  open"), run.output)
        XCTAssertTrue(run.output.contains("1 of 1 open"), run.output)
    }

    func testAClosedPortFailsTheRunSoItCanGateACommand() throws {
        let open = try listeningPort()
        let closed = try closedPort()
        let run = try runBuiltIn("port-check.py", ["127.0.0.1", "\(open),\(closed)", "2"])
        XCTAssertEqual(run.outcome, .failure(exitCode: 1), run.output)
        XCTAssertTrue(run.output.contains("\(open)  open"), run.output)
        XCTAssertTrue(run.output.contains("\(closed)  closed"), run.output)
        XCTAssertTrue(run.output.contains("1 of 2 open"), run.output)
    }

    func testPortCheckReadsRangesAndRefusesNonsense() throws {
        let range = try runBuiltIn("port-check.py", ["127.0.0.1", "\(closedPort())-\(closedPort() + 1)", "1"])
        XCTAssertTrue(range.output.contains("of 2 open") || range.output.contains("of 1 open") || range.output.contains("of 3 open"), range.output)
        XCTAssertEqual(try runBuiltIn("port-check.py", ["127.0.0.1", "99999"]).outcome, .failure(exitCode: 64))
        XCTAssertEqual(try runBuiltIn("port-check.py", ["127.0.0.1", "abc"]).outcome, .failure(exitCode: 64))
        XCTAssertEqual(try runBuiltIn("port-check.py", ["127.0.0.1", "1-100"]).outcome, .failure(exitCode: 64), "more than 64 ports")
        XCTAssertEqual(try runBuiltIn("port-check.py", []).outcome, .failure(exitCode: 64))
    }

    func testAnUnknownHostIsADifferentFailureFromAClosedPort() throws {
        let run = try runBuiltIn("port-check.py", ["no-such-host.invalid", "80", "1"])
        XCTAssertEqual(run.outcome, .failure(exitCode: 2), run.output)
        XCTAssertTrue(run.output.contains("Couldn't find"), run.output)
    }

    // MARK: - PATH Inspector

    func testThePathInspectorFlagsAFolderThatIsNotThere() throws {
        let run = try runBuiltIn("path-inspect.sh", environment: environment([:], extraPath: ["/srb-no-such-folder"]))
        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("Search order"), run.output)
        XCTAssertTrue(run.output.contains("/srb-no-such-folder"), run.output)
        XCTAssertTrue(run.output.contains("missing"), run.output)
        XCTAssertTrue(run.output.contains("on the PATH need a look"), run.output)
    }

    // MARK: - Environment Inspector

    func testSecretsAreHiddenAndOrdinaryValuesShown() throws {
        let run = try runBuiltIn("env-inspect.sh", ["SRB_DEMO"], environment: environment(["SRB_DEMO_NAME": "hello", "SRB_DEMO_TOKEN": "hunter2hunter2"]))
        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("hello"), run.output)
        XCTAssertTrue(run.output.contains("hidden, 14 characters"), run.output)
        XCTAssertFalse(run.output.contains("hunter2"), "a secret's value must never be printed:\n\(run.output)")
        XCTAssertTrue(run.output.contains("2 of "), run.output)
    }

    func testTheFilterNarrowsTheListAndSaysWhenNothingMatches() throws {
        let vars = environment(["SRB_DEMO_NAME": "hello", "SRB_OTHER": "x"])
        let run = try runBuiltIn("env-inspect.sh", ["SRB_DEMO_NAME"], environment: vars)
        XCTAssertTrue(run.output.contains("SRB_DEMO_NAME"), run.output)
        XCTAssertFalse(run.output.contains("SRB_OTHER"), run.output)
        let none = try runBuiltIn("env-inspect.sh", ["zz-nothing-zz"], environment: vars)
        XCTAssertTrue(none.output.contains("Nothing matches"), none.output)
    }

    func testAFilterByValueDoesNotLeakSecretsThroughTheMatch() throws {
        let run = try runBuiltIn("env-inspect.sh", ["hunter2"], environment: environment(["SRB_DEMO_TOKEN": "hunter2hunter2"]))
        XCTAssertTrue(run.output.contains("Nothing matches"), "a secret is found by name only:\n\(run.output)")
    }

    // MARK: - Find Process

    func testFindProcessListsAMatchByItsCommandLine() throws {
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["98765"]
        try sleeper.run()
        addTeardownBlock { sleeper.terminate() }

        let run = try runBuiltIn("find-process.sh", ["sleep 98765"])
        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("\(sleeper.processIdentifier)"), run.output)
        XCTAssertTrue(run.output.contains("1 process match"), "the script must not find itself:\n\(run.output)")
    }

    func testFindProcessExitsNonZeroWhenNothingMatches() throws {
        let run = try runBuiltIn("find-process.sh", ["zz-no-such-process-\(UUID().uuidString.prefix(8))"])
        XCTAssertEqual(run.outcome, .failure(exitCode: 1), run.output)
        XCTAssertTrue(run.output.contains("Nothing running matches"), run.output)
        XCTAssertEqual(try runBuiltIn("find-process.sh").outcome, .failure(exitCode: 64))
    }

    // MARK: - Launch Agents

    func testLaunchAgentsListsEveryFolderItLooksIn() throws {
        let run = try runBuiltIn("launch-agents.sh")
        XCTAssertEqual(run.outcome, .success, run.output)
        for folder in ["~/Library/LaunchAgents", "/Library/LaunchAgents", "/Library/LaunchDaemons"] {
            XCTAssertTrue(run.output.contains(folder), "missing \(folder):\n\(run.output)")
        }
        XCTAssertFalse(run.output.contains("command not found"), run.output)
    }

    // MARK: - Git Identity Audit

    private func makeRepos(_ names: [String], in fixture: ScriptFixture) throws -> [String: URL] {
        var repos: [String: URL] = [:]
        for name in names {
            let folder = fixture.directory.appendingPathComponent("projects/\(name)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try runGit(["init", "-q", "."], in: folder)
            repos[name] = folder
        }
        return repos
    }

    private func gitEnvironment(global: String, in fixture: ScriptFixture) throws -> UserEnvironment {
        let file = try fixture.makeFile("home/.gitconfig", contents: global, executable: false)
        return environment(["GIT_CONFIG_GLOBAL": file.path, "GIT_CONFIG_NOSYSTEM": "1"])
    }

    func testEachRepositoryShowsItsAddressAndWhereItCameFrom() throws {
        let fixture = try ScriptFixture()
        let repos = try makeRepos(["alpha", "beta", "gamma"], in: fixture)
        try runGit(["config", "user.email", "alpha@work.example"], in: XCTUnwrap(repos["alpha"]))
        try runGit(["config", "user.name", "Alpha Work"], in: XCTUnwrap(repos["alpha"]))
        let env = try gitEnvironment(global: "[user]\n\temail = global@example.com\n\tname = Global Me\n", in: fixture)

        let run = try runBuiltIn("git-identity.sh", [fixture.directory.appendingPathComponent("projects").path], environment: env)

        XCTAssertEqual(run.outcome, .success, run.output)
        let rows = run.output.components(separatedBy: "\n")
        XCTAssertTrue(rows.contains { $0.contains("alpha") && $0.contains("alpha@work.example") && $0.contains("Alpha Work, this repo") }, run.output)
        XCTAssertTrue(rows.contains { $0.contains("beta") && $0.contains("global@example.com") && $0.contains("Global Me, global") }, run.output)
        XCTAssertTrue(run.output.contains("More than one address is in use"), run.output)
        XCTAssertTrue(run.output.contains("global@example.com  1") || run.output.contains("global@example.com  2"), run.output)
    }

    func testARepositoryWithNoEmailAtAllIsFlagged() throws {
        let fixture = try ScriptFixture()
        _ = try makeRepos(["orphan"], in: fixture)
        let env = try gitEnvironment(global: "", in: fixture)
        let run = try runBuiltIn("git-identity.sh", [fixture.directory.appendingPathComponent("projects").path], environment: env)
        XCTAssertTrue(run.output.contains("no email set"), run.output)
        XCTAssertTrue(run.output.contains("1 without an email"), run.output)
    }

    func testAFolderWithNoRepositoriesIsAnError() throws {
        let fixture = try ScriptFixture()
        let run = try runBuiltIn("git-identity.sh", [fixture.directory.path], environment: gitEnvironment(global: "", in: fixture))
        XCTAssertEqual(run.outcome, .failure(exitCode: 1), run.output)
        XCTAssertTrue(run.output.contains("No repositories found"), run.output)
    }

    // MARK: - Git Reflog

    func testTheReflogShowsALostCommitAndHowToGetItBack() throws {
        let fixture = try ScriptFixture()
        for step in 1 ... 3 {
            try fixture.makeFile("f.txt", contents: "\(step)\n", executable: false)
            try runGit(["init", "-q", "."], in: fixture.directory)
            try runGit(["add", "f.txt"], in: fixture.directory)
            try runGit(["commit", "-q", "-m", "feat: step \(step)"], in: fixture.directory)
        }
        try runGit(["reset", "-q", "--hard", "HEAD~1"], in: fixture.directory)

        let run = try runBuiltIn("git-reflog.sh", [fixture.directory.path, "10"])

        XCTAssertEqual(run.outcome, .success, run.output)
        let rows = run.output.components(separatedBy: "\n")
        XCTAssertTrue(rows.contains { $0.contains("HEAD@{0}") && $0.contains("reset: moving to HEAD~1") }, run.output)
        XCTAssertTrue(rows.contains { $0.contains("HEAD@{1}") && $0.contains("commit: feat: step 3") }, "the lost commit is listed:\n\(run.output)")
        XCTAssertTrue(run.output.contains("git switch -c rescue HEAD@{N}"), run.output)
        XCTAssertTrue(run.output.contains("rewrote history"), run.output)
    }

    func testTheReflogRefusesWhatIsNotARepositoryOrACount() throws {
        let fixture = try ScriptFixture()
        let notRepo = try runBuiltIn("git-reflog.sh", [fixture.directory.path])
        XCTAssertEqual(notRepo.outcome, .failure(exitCode: 1), notRepo.output)
        XCTAssertTrue(notRepo.output.contains("Not a git repository"), notRepo.output)
        try runGit(["init", "-q", "."], in: fixture.directory)
        XCTAssertEqual(try runBuiltIn("git-reflog.sh", [fixture.directory.path, "0"]).outcome, .failure(exitCode: 64))
        XCTAssertEqual(try runBuiltIn("git-reflog.sh", [fixture.directory.path, "x"]).outcome, .failure(exitCode: 64))
    }

    // MARK: - Declared arguments

    func testTheNewToolsDeclareTheArgumentsTheyReadInTheOrderTheyReadThem() throws {
        let cache = try ScriptFixture()
        func names(_ filename: String) throws -> [String] {
            let tool = try XCTUnwrap(Toolbox.scripts.first { $0.filename == filename })
            return Script(builtIn: tool, cachedIn: cache.directory).argumentSpecs.map(\.name)
        }
        XCTAssertEqual(try names("port-check.py"), ["host", "ports", "timeout"])
        XCTAssertEqual(try names("sort-lines.py"), ["mode", "file"])
        XCTAssertEqual(try names("csv-markdown.py"), ["delimiter", "file"])
        XCTAssertEqual(try names("git-worktrees.sh"), ["project", "branch"])
        XCTAssertEqual(try names("git-reflog.sh"), ["project", "count"])
        XCTAssertEqual(try names("git-identity.sh"), ["root"])
        XCTAssertEqual(try names("find-process.sh"), ["name"])
    }
}
