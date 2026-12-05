import ScriptRunnerBarCore
import XCTest

final class CLIChainTests: XCTestCase {
    private func steps(in fixture: CLIFixture) throws -> CLIFixture {
        try fixture.script("one.sh", "#!/bin/zsh\necho one >> order.txt\necho step-one\n")
        try fixture.script("two.sh", "#!/bin/zsh\necho two >> order.txt\nexit 3\n")
        try fixture.script("three.sh", "#!/bin/zsh\necho three >> order.txt\necho step-three\n")
        return fixture
    }

    private func order(_ fixture: CLIFixture) -> [String] {
        ((try? String(contentsOfFile: fixture.path("order.txt"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    func testAChainRunsItsStepsInOrder() throws {
        let fixture = try steps(in: CLIFixture())
        XCTAssertEqual(try fixture.run(["chain", "add", "ok", "one", "three"]).code, 0)
        let run = try fixture.run(["chain", "run", "ok"])
        XCTAssertEqual(run.code, 0, run.err)
        XCTAssertEqual(order(fixture), ["one", "three"])
        XCTAssertTrue(run.out.contains("step-one") && run.out.contains("step-three"))
        XCTAssertTrue(run.err.contains("[1/2] one") && run.err.contains("finished"), run.err)
    }

    func testTheFirstFailureStopsItAndItsExitCodeIsTheStepsOwn() throws {
        let fixture = try steps(in: CLIFixture())
        _ = try fixture.run(["chain", "add", "ship", "one", "two", "three"])
        let run = try fixture.run(["chain", "run", "ship"])
        XCTAssertEqual(run.code, 3)
        XCTAssertEqual(order(fixture), ["one", "two"], "three never ran")
        XCTAssertTrue(run.err.contains("Stopped at step 2 (two); 1 not run."), run.err)
    }

    func testContinueRunsEverythingAndStillFails() throws {
        let fixture = try steps(in: CLIFixture())
        _ = try fixture.run(["chain", "add", "--continue", "all", "one", "two", "three"])
        let run = try fixture.run(["chain", "run", "all"])
        XCTAssertEqual(order(fixture), ["one", "two", "three"])
        XCTAssertEqual(run.code, 3, "a failed step is still a failed chain")
    }

    func testAStepThatAsksForConfirmationStopsTheChainBeforeItRuns() throws {
        let fixture = try CLIFixture()
        try fixture.script("first.sh", "#!/bin/zsh\ntouch '\(fixture.path("FIRST"))'\n")
        try fixture.script("danger.sh", "#!/bin/zsh\n# @confirm: Really?\ntouch '\(fixture.path("DANGER"))'\n")
        _ = try fixture.run(["chain", "add", "risky", "first", "danger"])
        let run = try fixture.run(["chain", "run", "risky"])
        XCTAssertNotEqual(run.code, 0, run.err)
        XCTAssertTrue(fixture.exists("FIRST"))
        XCTAssertFalse(fixture.exists("DANGER"), "a chain runs unattended, so it can\u{2019}t answer")
        XCTAssertTrue(run.err.contains("asks for confirmation"), run.err)
    }

    func testListAddReplaceAndRemove() throws {
        let fixture = try steps(in: CLIFixture())
        XCTAssertTrue(try fixture.run(["chain", "list"]).out.contains("No chains yet"))
        _ = try fixture.run(["chain", "add", "ship", "one", "three"])
        _ = try fixture.run(["chain", "add", "SHIP", "three"])
        let listed = try fixture.run(["chain", "list"]).out
        XCTAssertEqual(listed.split(separator: "\n").count, 1, "same name (ignoring case) replaces: \(listed)")
        XCTAssertTrue(listed.contains("SHIP: three"), listed)
        XCTAssertEqual(try fixture.run(["chain", "remove", "ship"]).code, 0)
        XCTAssertTrue(try fixture.run(["chain", "list"]).out.contains("No chains yet"))
    }

    func testAChainCannotBeMadeFromScriptsThatDontExist() throws {
        let fixture = try steps(in: CLIFixture())
        let add = try fixture.run(["chain", "add", "bad", "one", "nope"])
        XCTAssertNotEqual(add.code, 0)
        XCTAssertTrue(add.err.contains("nope"), add.err)
        XCTAssertTrue(try fixture.run(["chain", "list"]).out.contains("No chains yet"), "nothing half-saved")
        XCTAssertNotEqual(try fixture.run(["chain", "add", "empty"]).code, 0)
    }

    func testRunningAnUnknownChainListsTheKnownOnes() throws {
        let fixture = try steps(in: CLIFixture())
        _ = try fixture.run(["chain", "add", "ship", "one"])
        let run = try fixture.run(["chain", "run", "shpi"])
        XCTAssertNotEqual(run.code, 0)
        XCTAssertTrue(run.err.contains("Known: ship"), run.err)
    }

    func testAScriptRemovedAfterwardsFailsTheChainClearly() throws {
        let fixture = try steps(in: CLIFixture())
        _ = try fixture.run(["chain", "add", "ship", "one", "three"])
        try FileManager.default.removeItem(atPath: fixture.path("one.sh"))
        let run = try fixture.run(["chain", "run", "ship"])
        XCTAssertNotEqual(run.code, 0)
        XCTAssertTrue(run.err.contains("one"), run.err)
        XCTAssertEqual(order(fixture), [], "stopped before anything ran")
    }
}

final class CLILogsTests: XCTestCase {
    private func seeded() throws -> (CLIFixture, String) {
        let fixture = try CLIFixture()
        let url = try fixture.script("build.sh", "#!/bin/zsh\necho hi\n")
        let store = RunLogStore(root: fixture.dataDirectory.appendingPathComponent("Logs"))
        let id = try XCTUnwrap(ScriptDiscovery.discoverScripts(in: fixture.directory).first { $0.url.lastPathComponent == url.lastPathComponent }?.id)
        try store.save(output: "compiling\nERROR: failed\n", scriptPath: id, outcome: .failure(exitCode: 1), duration: 4)
        try store.save(output: "compiling\nall good\n", scriptPath: id, outcome: .success, duration: 2)
        return (fixture, id)
    }

    func testListingShowsNewestFirst() throws {
        let (fixture, _) = try seeded()
        let lines = try fixture.run(["logs", "build"]).out.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].hasPrefix("1  ") && lines[0].contains("2.0s"), lines[0])
        XCTAssertTrue(lines[1].hasPrefix("2  "), lines[1])
    }

    func testShowPrintsOneRunsOutput() throws {
        let (fixture, _) = try seeded()
        XCTAssertEqual(try fixture.run(["logs", "build", "--show", "1"]).out, "compiling\nall good\n")
        XCTAssertEqual(try fixture.run(["logs", "build", "--show", "2"]).out, "compiling\nERROR: failed\n")
        let bad = try fixture.run(["logs", "build", "--show", "9"])
        XCTAssertNotEqual(bad.code, 0)
        XCTAssertTrue(bad.err.contains("choose 1 to 2"), bad.err)
    }

    func testGrepSearchesEveryRunAndSaysWhichOne() throws {
        let (fixture, _) = try seeded()
        let hit = try fixture.run(["logs", "build", "--grep", "error"])
        XCTAssertEqual(hit.out, "run 2:2: ERROR: failed\n")
        XCTAssertEqual(try fixture.run(["logs", "build", "--grep", "compiling"]).out.split(separator: "\n").count, 2)
        XCTAssertEqual(try fixture.run(["logs", "build", "--grep", "zzz"]).code, 1, "like grep: nothing found is exit 1")
    }

    func testNoSavedRunsIsSaidKindly() throws {
        let fixture = try CLIFixture()
        try fixture.script("build.sh", "#!/bin/zsh\necho hi\n")
        let output = try fixture.run(["logs", "build"])
        XCTAssertEqual(output.code, 0)
        XCTAssertTrue(output.out.contains("No saved runs"), output.out)
    }
}
