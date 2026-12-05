@testable import ScriptRunnerBarCore
import XCTest

final class CLIRunTests: XCTestCase {
    private let typed = """
    #!/bin/zsh
    # @name: Daily Standup
    # @arg mode: today|yesterday|week = today
    # @arg verbose: flag
    print -r -- "mode=$1 verbose=${2:-no} argc=$#"
    """

    func testVersionMatchesTheApp() throws {
        let result = try CLIFixture().run(["--version"])
        XCTAssertEqual(result.out.trimmingCharacters(in: .whitespacesAndNewlines), AppVersion.current)
    }

    func testRunsATypedScriptAndPassesFlagsThrough() throws {
        let fixture = try CLIFixture()
        try fixture.script("standup.sh", typed)
        let result = try fixture.run(["run", "standup", "week", "--verbose"])
        XCTAssertEqual(result.code, 0, result.err)
        XCTAssertEqual(result.out, "mode=week verbose=--verbose argc=2\n")
    }

    func testAScriptThatConfirmsIsRefusedWhenThereIsNoTerminalToAsk() throws {
        let fixture = try CLIFixture()
        try fixture.script("deploy.sh", "#!/bin/zsh\n# @confirm: Really deploy?\ntouch '\(fixture.path("RAN"))'\n")
        let result = try fixture.run(["run", "deploy"])
        XCTAssertEqual(result.code, 1, result.err)
        XCTAssertTrue(result.err.contains("--yes"), result.err)
        XCTAssertFalse(fixture.exists("RAN"), "it must not run")
    }

    func testPipedInputCannotAnswerAConfirmation() throws {
        let fixture = try CLIFixture()
        try fixture.script("deploy.sh", "#!/bin/zsh\n# @confirm: Really deploy?\ntouch '\(fixture.path("RAN"))'\n")
        let result = try fixture.run(["run", "deploy"], stdin: "y\n")
        XCTAssertEqual(result.code, 1, result.err)
        XCTAssertFalse(fixture.exists("RAN"), "text piped to the script is not a person saying yes")
    }

    func testYesSkipsTheQuestion() throws {
        let fixture = try CLIFixture()
        try fixture.script("deploy.sh", "#!/bin/zsh\n# @confirm: Really deploy?\necho deployed\n")
        let result = try fixture.run(["run", "--yes", "deploy"])
        XCTAssertEqual(result.code, 0, result.err)
        XCTAssertEqual(result.out, "deployed\n")
    }

    func testDefaultsFillInWhatIsLeftOut() throws {
        let fixture = try CLIFixture()
        try fixture.script("standup.sh", typed)
        XCTAssertEqual(try fixture.run(["run", "standup"]).out, "mode=today verbose=no argc=1\n")
    }

    func testABadChoiceIsRefusedAndTheScriptNeverRuns() throws {
        let fixture = try CLIFixture()
        try fixture.script("standup.sh", typed.replacingOccurrences(of: "print -r", with: "touch \(fixture.path("ran")); print -r"))
        let result = try fixture.run(["run", "standup", "nope"])
        XCTAssertEqual(result.code, 1)
        XCTAssertTrue(result.err.contains("must be one of today, yesterday, week"), result.err)
        XCTAssertFalse(fixture.exists("ran"))
    }

    func testTheScriptsExitCodeIsOurs() throws {
        let fixture = try CLIFixture()
        try fixture.script("fail.sh", "#!/bin/zsh\necho out; echo err >&2; exit 7\n")
        let result = try fixture.run(["run", "fail"])
        XCTAssertEqual(result.code, 7)
        XCTAssertEqual(result.out, "out\n")
        XCTAssertEqual(result.err, "err\n")
    }

    func testASignalBecomesOneTwentyEightPlusTheSignal() throws {
        let fixture = try CLIFixture()
        try fixture.script("term.sh", "#!/bin/zsh\nkill -TERM $$\nsleep 5\n")
        XCTAssertEqual(try fixture.run(["run", "term"]).code, 143)
    }

    func testJSONCollectsOutputAndStillReportsTheExitCode() throws {
        let fixture = try CLIFixture()
        try fixture.script("fail.sh", "#!/bin/zsh\necho out; echo err >&2; exit 3\n")
        let result = try fixture.run(["run", "--json", "fail"])
        XCTAssertEqual(result.code, 3)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(result.out.utf8)) as? [String: Any])
        XCTAssertEqual(json["exitCode"] as? Int, 3)
        XCTAssertEqual(json["stdout"] as? String, "out\n")
        XCTAssertEqual(json["stderr"] as? String, "err\n")
        XCTAssertEqual(json["script"] as? String, "fail.sh")
        XCTAssertGreaterThanOrEqual(json["durationSeconds"] as? Double ?? -1, 0)
    }

    func testWordsReachAPlainScriptAsInertText() throws {
        let fixture = try CLIFixture()
        try fixture.script("args.sh", "#!/bin/zsh\nfor a in \"$@\"; do print -r -- \"arg:$a\"; done\n")
        let result = try fixture.run(["run", "args", ";", "touch \(fixture.path("pwned"))", "$(id)", "a b", "--release", "'q'"])
        XCTAssertEqual(result.code, 0, result.err)
        XCTAssertEqual(result.out, "arg:;\narg:touch \(fixture.path("pwned"))\narg:$(id)\narg:a b\narg:--release\narg:'q'\n")
        XCTAssertFalse(fixture.exists("pwned"))
    }

    func testADoubleDashJustSeparatesOptionsFromArguments() throws {
        let fixture = try CLIFixture()
        try fixture.script("args.sh", "#!/bin/zsh\nprint -r -- \"$#:$*\"\n")
        XCTAssertEqual(try fixture.run(["run", "args", "--", "--json", "x"]).out, "2:--json x\n")
    }

    func testAnUnknownNameSuggestsNearMatches() throws {
        let fixture = try CLIFixture()
        try fixture.script("standup.sh", typed)
        let result = try fixture.run(["run", "standpu"])
        XCTAssertEqual(result.code, 1)
        XCTAssertTrue(result.err.contains("No script matches"), result.err)
        XCTAssertTrue(result.err.contains("Did you mean: standup.sh"), result.err)
    }

    func testAnAmbiguousNameListsThePaths() throws {
        let fixture = try CLIFixture()
        try fixture.script("one/deploy.sh", "#!/bin/zsh\necho 1\n")
        try fixture.script("two/deploy.sh", "#!/bin/zsh\necho 2\n")
        let result = try fixture.run(["run", "deploy"])
        XCTAssertEqual(result.code, 1)
        XCTAssertTrue(result.err.contains("one/deploy.sh") && result.err.contains("two/deploy.sh"), result.err)
        XCTAssertEqual(try fixture.run(["run", fixture.path("two/deploy.sh")]).out, "2\n", "a path is exact")
    }

    func testAScriptThatIsNotExecutableSaysHowToFixIt() throws {
        let fixture = try CLIFixture()
        try fixture.script("plain.sh", "#!/bin/zsh\necho hi\n", executable: false)
        let result = try fixture.run(["run", "plain"])
        XCTAssertEqual(result.code, 1)
        XCTAssertTrue(result.err.contains("chmod +x"), result.err)
    }

    func testRunsAreRecordedInHistory() throws {
        let fixture = try CLIFixture()
        try fixture.script("ok.sh", "#!/bin/zsh\ntrue\n")
        try fixture.script("bad.sh", "#!/bin/zsh\nexit 9\n")
        _ = try fixture.run(["run", "ok"])
        _ = try fixture.run(["run", "bad"])

        let table = try fixture.run(["history"]).out
        XCTAssertTrue(table.contains("ok.sh") && table.contains("Succeeded"), table)
        XCTAssertTrue(table.contains("Failed (exit 9)"), table)

        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(fixture.run(["history", "--json"]).out.utf8)) as? [[String: Any]])
        XCTAssertEqual(json.map { $0["script"] as? String }, ["bad.sh", "ok.sh"], "newest first")
        XCTAssertEqual(json.first?["exitCode"] as? Int, 9)
        XCTAssertEqual(try fixture.run(["history", "ok"]).out.contains("bad.sh"), false)
    }
}

/// `git log | srb run sort-lines`: piped text goes to the script, and built-in text tools read it, not the clipboard.
final class CLIPipedRunTests: XCTestCase {
    func testAScriptGetsPipedTextAndIsToldSo() throws {
        let fixture = try CLIFixture()
        try fixture.script("echo.sh", "#!/bin/zsh\nprint -r -- \"flag=${SRB_INPUT-none}\"\ncat")
        let result = try fixture.run(["run", "echo"], stdin: "one\ntwo\n")
        XCTAssertEqual(result.out, "flag=stdin\none\ntwo\n", result.err)
    }

    func testNothingPipedMeansNoFlagAndNoWaiting() throws {
        let fixture = try CLIFixture()
        try fixture.script("echo.sh", "#!/bin/zsh\nprint -r -- \"flag=${SRB_INPUT-none}\"")
        XCTAssertEqual(try fixture.run(["run", "echo"]).out, "flag=none\n") // stdin is /dev/null, as under cron
    }

    func testJSONOutputStillGetsThePipedText() throws {
        let fixture = try CLIFixture()
        try fixture.script("echo.sh", "#!/bin/zsh\ncat")
        let result = try fixture.run(["run", "--json", "echo"], stdin: "piped")
        XCTAssertTrue(result.out.contains("\"stdout\" : \"piped\""), result.out)
    }

    func testABuiltInTextToolReadsThePipedText() throws {
        let fixture = try CLIFixture()
        _ = try fixture.run(["list"]) // the command line only knows the built-ins you've added to the list
        UserDefaults(suiteName: fixture.suite)?.set(["Text/sort-lines.py"], forKey: "shownBuiltInScripts")
        let result = try fixture.run(["run", "sort-lines", "reverse"], stdin: "a\nb\nc\n")
        XCTAssertEqual(result.code, 0, result.err)
        XCTAssertTrue(result.out.contains("the clipboard was left alone"), result.out)
        XCTAssertTrue(result.out.contains("·  c\n   ·  b\n   ·  a"), result.out)
    }
}
