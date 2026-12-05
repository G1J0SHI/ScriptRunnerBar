@testable import ScriptRunnerBarCore
import XCTest

final class CLIScriptCommandTests: XCTestCase {
    private func json(_ text: String) throws -> [[String: Any]] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]], text)
    }

    func testListShowsScriptsAndTheirTypedArguments() throws {
        let fixture = try CLIFixture()
        try fixture.script("standup.sh", """
        #!/bin/zsh
        # @name: Daily Standup
        # @description: What I did
        # @arg mode: today|week = today
        # @arg count?: number

        """)
        try fixture.script("tools/build.sh", "#!/bin/zsh\ntrue\n")

        let table = try fixture.run(["list"]).out
        XCTAssertTrue(table.contains("Daily Standup") && table.contains("standup.sh") && table.contains("tools"), table)

        let items = try json(fixture.run(["list", "--json"]).out)
        let standup = try XCTUnwrap(items.first { $0["file"] as? String == "standup.sh" })
        XCTAssertEqual(standup["name"] as? String, "Daily Standup")
        XCTAssertEqual(standup["source"] as? String, "mine")
        XCTAssertEqual(standup["description"] as? String, "What I did")
        let arguments = try XCTUnwrap(standup["arguments"] as? [[String: Any]])
        XCTAssertEqual(arguments.map { $0["name"] as? String }, ["mode", "count"])
        XCTAssertEqual(arguments.first?["choices"] as? [String], ["today", "week"])
        XCTAssertEqual(arguments.first?["required"] as? Bool, false, "it has a default")
        XCTAssertEqual(arguments.last?["type"] as? String, "number")
        XCTAssertEqual(items.first { $0["file"] as? String == "build.sh" }?["group"] as? String, "tools")
    }

    func testListWithNothingSaysSo() throws {
        XCTAssertEqual(try CLIFixture().run(["list"]).out, "No scripts.\n")
    }

    func testScriptsDirOptionBeatsTheEnvironment() throws {
        let fixture = try CLIFixture()
        try fixture.script("env.sh", "#!/bin/zsh\ntrue\n")
        let other = try CLIFixture()
        try other.script("flag.sh", "#!/bin/zsh\ntrue\n")
        let result = try fixture.run(["list", "--scripts-dir", other.directory.path])
        XCTAssertTrue(result.out.contains("flag.sh") && !result.out.contains("env.sh"), result.out)
    }

    func testSearchRanksTheBestMatchFirst() throws {
        let fixture = try CLIFixture()
        try fixture.script("deploy.sh", "#!/bin/zsh\n# @description: ship it\n")
        try fixture.script("notes.sh", "#!/bin/zsh\n# @description: deploy notes\n")
        try fixture.script("other.sh", "#!/bin/zsh\ntrue\n")
        let found = try json(fixture.run(["search", "--json", "deploy"]).out)
        XCTAssertEqual(found.first?["file"] as? String, "deploy.sh")
        XCTAssertFalse(found.contains { $0["file"] as? String == "other.sh" })
    }

    func testShowPrintsTheSourceExactly() throws {
        let fixture = try CLIFixture()
        let body = "#!/bin/zsh\n# @name: Mine\necho \"hi\"\n"
        try fixture.script("mine.sh", body)
        XCTAssertEqual(try fixture.run(["show", "mine"]).out, body)
    }

    func testLinkPrintsAnOpenableLinkAndSkipsSecrets() throws {
        let fixture = try CLIFixture()
        try fixture.script("standup.sh", "#!/bin/zsh\n# @arg mode: today|week = today\n# @arg token?: secret\n")
        let url = try XCTUnwrap(URL(string: fixture.run(["link", "standup", "week"]).out.trimmingCharacters(in: .whitespacesAndNewlines)))
        let link = try ScriptLink.parse(url)
        XCTAssertEqual(link.target, "standup.sh")
        XCTAssertEqual(link.named, ["mode": "week"])
        XCTAssertFalse(link.background)

        let background = try fixture.run(["link", "--background", "standup"]).out
        XCTAssertTrue(background.contains("background=1"), background)
    }

    // MARK: - Making scripts

    func testNewCreatesAnExecutableScriptFromATemplate() throws {
        let fixture = try CLIFixture()
        let result = try fixture.run(["new", "Clean Branches", "--language", "python", "--description", "Tidy up"])
        XCTAssertEqual(result.code, 0, result.err)
        let path = result.out.trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertTrue(path.hasSuffix("clean-branches.py"), path)
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: path))
        let text = try String(contentsOfFile: path, encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("#!/usr/bin/env python3"))
        XCTAssertTrue(text.contains("@name: Clean Branches") && text.contains("@description: Tidy up"), text)
        XCTAssertTrue(try fixture.run(["list"]).out.contains("Clean Branches"), "and it shows up straight away")
    }

    func testNewRefusesBadLanguagesAndDuplicates() throws {
        let fixture = try CLIFixture()
        let bad = try fixture.run(["new", "x", "--language", "cobol"])
        XCTAssertEqual(bad.code, 1)
        XCTAssertTrue(bad.err.contains("Unknown language"), bad.err)
        XCTAssertFalse(fixture.exists("x.sh"))

        XCTAssertEqual(try fixture.run(["new", "Twice"]).code, 0)
        let again = try fixture.run(["new", "Twice"])
        XCTAssertEqual(again.code, 1)
        XCTAssertTrue(again.err.contains("already exists"), again.err)
    }

    func testNewCreatesTheFolderWhenItIsMissing() throws {
        let fixture = try CLIFixture()
        let nested = fixture.path("fresh/folder")
        let result = try fixture.run(["new", "First", "--scripts-dir", nested])
        XCTAssertEqual(result.code, 0, result.err)
        XCTAssertTrue(FileManager.default.fileExists(atPath: nested + "/first.sh"))
    }

    func testSaveTurnsPipedCommandsIntoAScriptThatRuns() throws {
        let fixture = try CLIFixture()
        let result = try fixture.run(["save", "Say Hi"], stdin: "\techo hello from saved\n\techo second line\n\n")
        XCTAssertEqual(result.code, 0, result.err)
        let text = try String(contentsOfFile: result.out.trimmingCharacters(in: .whitespacesAndNewlines), encoding: .utf8)
        XCTAssertTrue(text.hasSuffix("\n\necho hello from saved\necho second line\n"), text)
        XCTAssertFalse(text.contains("Your script goes here"), "the template body is replaced, not kept")
        XCTAssertEqual(try fixture.run(["run", "say-hi"]).out, "hello from saved\nsecond line\n")
    }

    func testSaveWithNothingPipedSaysSoAndMakesNothing() throws {
        let fixture = try CLIFixture()
        let result = try fixture.run(["save", "Empty"], stdin: "  \n\n")
        XCTAssertEqual(result.code, 1)
        XCTAssertTrue(result.err.contains("nothing to save"), result.err)
        XCTAssertFalse(fixture.exists("empty.sh"))
        XCTAssertEqual(try fixture.run(["save", "NoInput"]).code, 1)
    }

    func testEditUsesVisualThenEditorAndKeepsItsOptions() throws {
        let fixture = try CLIFixture()
        let url = try fixture.script("my script.sh", "#!/bin/zsh\ntrue\n")
        let viaEditor = try fixture.run(["edit", "my script"], environment: ["EDITOR": "echo editing:", "VISUAL": ""])
        XCTAssertTrue(viaEditor.out.hasPrefix("editing: "), viaEditor.err)
        let opened = String(viaEditor.out.dropFirst("editing: ".count)).trimmingCharacters(in: .newlines)
        XCTAssertEqual(URL(fileURLWithPath: opened).resolvingSymlinksInPath(), url.resolvingSymlinksInPath(), "the path survives its space")
        let viaVisual = try fixture.run(["edit", "my script"], environment: ["EDITOR": "false", "VISUAL": "echo visual:"])
        XCTAssertTrue(viaVisual.out.hasPrefix("visual: "), viaVisual.out)
    }

    func testEditRefusesBuiltInScripts() throws {
        let fixture = try CLIFixture()
        _ = try fixture.run(["list"])
        let defaults = UserDefaults(suiteName: fixture.suite)
        defaults?.set(["Dev/todo-finder.sh"], forKey: "shownBuiltInScripts")
        let listed = try fixture.run(["list", "--built-in"]).out
        guard listed.contains("built-in") else { throw XCTSkip("no built-in is shown by default") }
        let name = try XCTUnwrap(listed.split(separator: "\n").dropFirst().first?.split(separator: " ").first.map(String.init))
        XCTAssertEqual(try fixture.run(["edit", name], environment: ["EDITOR": "true"]).code, 1)
    }

    // MARK: - Checking

    func testCheckFindsBrokenScriptsAndFailsLikeAHook() throws {
        let fixture = try CLIFixture()
        try fixture.script("good.sh", "#!/bin/zsh\necho ok\n")
        try fixture.script("broken.sh", "#!/bin/zsh\nif true; then\n")
        let result = try fixture.run(["check"])
        XCTAssertEqual(result.code, 1)
        XCTAssertTrue(result.out.contains("broken.sh:3: error:"), result.out)
        XCTAssertFalse(result.out.contains("good.sh"), result.out)
        XCTAssertTrue(result.err.contains("2 checked, 1 with errors"), result.err)

        XCTAssertEqual(try fixture.run(["check", "good"]).code, 0)
    }

    func testCheckJSONListsIssuesWithLines() throws {
        let fixture = try CLIFixture()
        try fixture.script("broken.sh", "#!/bin/zsh\nif true; then\n")
        let items = try json(fixture.run(["check", "--json"]).out)
        let issues = try XCTUnwrap(items.first?["issues"] as? [[String: Any]])
        XCTAssertEqual(issues.first?["line"] as? Int, 3)
        XCTAssertEqual(items.first?["clean"] as? Bool, false)
    }

    /// A pipe holds about 64 KB; a checker that prints more used to block on it until the timeout.
    func testACheckerWithALotToSayIsReadInFullAndNotWaitedOutForTenSeconds() throws {
        let fixture = try CLIFixture()
        try fixture.script("noisy.sh", "#!/bin/bash\necho hi\n")
        let tools = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("srb-tools-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tools) }
        let fake = tools.appendingPathComponent("shellcheck")
        try "#!/bin/sh\ni=1; while [ $i -le 3000 ]; do echo \"$3:$i:1: warning: padding padding padding padding padding padding [SC2086]\"; i=$((i+1)); done\nexit 1\n"
            .write(to: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)

        let started = Date()
        let result = try fixture.run(["check", "--strict", "--json"], environment: ["PATH": tools.path + ":" + (ProcessInfo.processInfo.environment["PATH"] ?? "")])
        XCTAssertLessThan(Date().timeIntervalSince(started), 8, "it must not run into the checker\u{2019}s ten second timeout")
        XCTAssertEqual(result.code, 1, result.err)
        let items = try json(result.out)
        let issues = try XCTUnwrap(items.first?["issues"] as? [[String: Any]])
        XCTAssertEqual(issues.count, 3000, "every line of the output was read")
    }

    func testCheckingNeverRunsTheScript() throws {
        let fixture = try CLIFixture()
        try fixture.script("touchy.sh", "#!/bin/zsh\ntouch \(fixture.path("ran"))\n")
        XCTAssertEqual(try fixture.run(["check"]).code, 0)
        XCTAssertFalse(fixture.exists("ran"))
    }

    func testCheckSaysWhatItSkipped() throws {
        let fixture = try CLIFixture()
        try fixture.script("notes", "#!/bin/zsh\ntrue\n")
        try fixture.script("data.txt", "#!/usr/bin/true\nx\n")
        let result = try fixture.run(["check", "data.txt"])
        XCTAssertEqual(result.code, 0)
        XCTAssertTrue(result.out.contains("skipped"), result.out)
        XCTAssertTrue(result.err.contains("1 skipped"), result.err)
    }

    // MARK: - Setup help

    func testDoctorReportsWhatItSees() throws {
        let fixture = try CLIFixture()
        try fixture.script("a.sh", "#!/bin/zsh\ntrue\n")
        let result = try fixture.run(["doctor"], environment: ["PATH": "/usr/bin:/bin"])
        XCTAssertTrue(result.out.contains("Scripts folder: \(fixture.directory.path)") || result.out.contains("(1 scripts)"), result.out)
        XCTAssertTrue(result.out.contains("PATH"), result.out)
    }

    func testDoctorFailsWhenTheFolderIsMissing() throws {
        let fixture = try CLIFixture()
        let result = try fixture.run(["doctor", "--scripts-dir", fixture.path("nope")])
        XCTAssertEqual(result.code, 1)
        XCTAssertTrue(result.out.contains("missing"), result.out)
    }

    func testCompletionsScriptIsGeneratedForEachShell() throws {
        let fixture = try CLIFixture()
        XCTAssertTrue(try fixture.run(["completions", "zsh"]).out.contains("#compdef srb"))
        XCTAssertFalse(try fixture.run(["completions", "bash"]).out.isEmpty)
        XCTAssertEqual(try fixture.run(["completions", "tcsh"]).code, 1)
    }

    func testTabCompletionOffersNamesChoicesAndFlags() throws {
        let fixture = try CLIFixture()
        try fixture.script("standup.sh", "#!/bin/zsh\n# @arg mode: today|yesterday|week = today\n# @arg verbose: flag\n")
        try fixture.script("build.sh", "#!/bin/zsh\ntrue\n")
        func complete(_ words: [String]) throws -> [String] {
            try fixture.run(["__complete", "--", words.last ?? ""] + words.dropLast()).out.split(separator: "\n").map(String.init)
        }
        XCTAssertEqual(try complete(["run", ""]), ["build", "standup"])
        XCTAssertEqual(try complete(["run", "st"]), ["standup"])
        XCTAssertEqual(try complete(["run", "standup", ""]), ["today", "yesterday", "week"])
        XCTAssertEqual(try complete(["run", "standup", "y"]), ["yesterday"])
        XCTAssertEqual(try complete(["run", "standup", "week", "-"]), ["--verbose"])
        XCTAssertEqual(try complete(["run", "build", ""]), [])
        XCTAssertEqual(try complete(["run", "--json", "st"]), ["standup"], "options before the script don't count as its name")
    }
}
