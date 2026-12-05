@testable import ScriptRunnerBarCore
import XCTest

final class AutomationMetadataTests: XCTestCase {
    private func script(_ header: String) -> Script {
        Script(url: URL(fileURLWithPath: "/s/a.sh"), metadata: ScriptMetadataParser.parse(header))
    }

    func testEveryDirectiveIsRead() {
        let script = script("""
        #!/bin/zsh
        # @requires git jq
        # @schedule weekdays 09:00
        # @schedule every 4h
        # @watch ~/Downloads
        # @highlight "BUILD FAILED" red
        # @notify "deploy finished"
        echo hi
        """)
        XCTAssertEqual(script.requiredTools, ["git", "jq"])
        XCTAssertEqual(script.scheduleSpecs, ["weekdays 09:00", "every 4h"])
        XCTAssertEqual(script.watchPaths, ["~/Downloads"])
        XCTAssertEqual(script.outputRules.highlights.count, 1)
        XCTAssertEqual(script.outputRules.notifications.count, 1)
    }

    func testSeveralToolsPerLineAreReadOnceEach() {
        let script = script("# @requires git, git jq\n")
        XCTAssertEqual(script.requiredTools, ["git", "jq"])
    }

    func testSimilarWordsAreNotTheseDirectives() {
        let script = script("# @requirements X\n# @watcher y\n# @scheduled z\n# @notifyme q\n")
        XCTAssertTrue(script.requiredTools.isEmpty && script.watchPaths.isEmpty && script.scheduleSpecs.isEmpty)
        XCTAssertTrue(script.outputRules.isEmpty)
    }

    func testDirectivesAfterCodeAreIgnoredAndEmptyOnesToo() {
        XCTAssertTrue(script("echo hi\n# @requires LATE\n").requiredTools.isEmpty)
        XCTAssertTrue(script("# @requires\n# @schedule   \n").scheduleSpecs.isEmpty)
    }

    func testTheOlderDirectivesStillWork() {
        let script = script("# @name: N\n# @arg mode: a|b\n# @secret T\n# @confirm: sure?\n")
        XCTAssertEqual(script.displayName, "N")
        XCTAssertEqual(script.argumentSpecs.count, 1)
        XCTAssertEqual(script.confirmationPrompt, "sure?")
    }
}

final class UserEnvironmentTests: XCTestCase {
    func testVariableLines() {
        let (variables, invalid) = UserEnvironment.parseVariables("""
        # a comment
        FOO=bar
          SPACED = value with spaces
        QUOTED="in quotes"
        SINGLE='single'
        EMPTY=
        1BAD=x
        PATH=/nope
        no equals here
        """)
        XCTAssertEqual(variables, ["FOO": "bar", "SPACED": "value with spaces", "QUOTED": "in quotes", "SINGLE": "single", "EMPTY": ""])
        XCTAssertEqual(invalid, ["1BAD=x", "PATH=/nope", "no equals here"])
    }

    func testApplyingAddsVariablesAndPrependsPathOnce() {
        let environment = UserEnvironment(extraPath: ["~/.local/bin", "/opt/x", "/usr/bin"], variables: ["FOO": "1"])
        let result = environment.applying(to: ["PATH": "/usr/bin:/bin", "KEEP": "k"], home: "/Users/me")
        XCTAssertEqual(result["PATH"], "/Users/me/.local/bin:/opt/x:/usr/bin:/bin")
        XCTAssertEqual(result["SCRIPTRUNNERBAR_PATH"], "/Users/me/.local/bin:/opt/x:/usr/bin", "restored after the login profile")
        XCTAssertEqual(result["FOO"], "1")
        XCTAssertEqual(result["KEEP"], "k")
    }

    func testNothingConfiguredChangesNothing() {
        let base = ["PATH": "/usr/bin", "A": "b"]
        XCTAssertEqual(UserEnvironment().applying(to: base), base)
    }

    func testItSurvivesBeingSaved() throws {
        let environment = UserEnvironment(extraPath: ["/a"], variables: ["K": "v"])
        XCTAssertEqual(try JSONDecoder().decode(UserEnvironment.self, from: JSONEncoder().encode(environment)), environment)
    }
}

final class DependencyCheckTests: XCTestCase {
    private func script(_ header: String) -> Script {
        Script(url: URL(fileURLWithPath: "/s/Deploy.sh"), metadata: ScriptMetadataParser.parse(header))
    }

    func testMissingToolsAreFound() {
        let script = script("# @requires git pod jq\n")
        XCTAssertEqual(DependencyCheck.missing(for: script, find: { $0 == "git" ? "/usr/bin/git" : nil }), ["pod", "jq"])
        XCTAssertEqual(DependencyCheck.missing(for: script, find: { "/bin/\($0)" }), [])
        XCTAssertEqual(DependencyCheck.missing(for: self.script("echo"), find: { _ in nil }), [])
    }

    func testTheMessageNamesWhatToInstall() {
        let script = script("# @name: Deploy\n")
        XCTAssertEqual(DependencyCheck.message(missing: ["pod"], script: script),
                       "Deploy needs \u{201C}pod\u{201D}, which isn\u{2019}t installed. "
                           + "Install it (for example with Homebrew: brew install pod), then run it again.")
        XCTAssertTrue(DependencyCheck.message(missing: ["a", "b"], script: script).contains("aren\u{2019}t installed"))
    }

    func testARealToolIsFoundAndAMadeUpOneIsNot() {
        XCTAssertNotNil(ToolLookup.executable(named: "ls"))
        XCTAssertNil(ToolLookup.executable(named: "definitely-not-a-real-tool-xyz"))
    }
}

final class OutputRulesTests: XCTestCase {
    func testHighlightForms() {
        let rules = OutputRules(highlights: ["\"BUILD FAILED\" red", "'warning' yellow", "error green", "/err(or)?s? \\d+/ magenta"], notifications: [])
        XCTAssertEqual(rules.highlights.count, 4)
        XCTAssertEqual(rules.color(for: "** build failed **"), .red, "ignoring case")
        XCTAssertEqual(rules.color(for: "a Warning here"), .yellow)
        XCTAssertEqual(rules.color(for: "an error occurred"), .green)
        XCTAssertEqual(rules.color(for: "3 err 42"), .magenta)
        XCTAssertNil(rules.color(for: "all fine"))
    }

    func testTheFirstMatchingRuleWins() {
        let rules = OutputRules(highlights: ["fail red", "fail green"], notifications: [])
        XCTAssertEqual(rules.color(for: "fail"), .red)
    }

    func testBadRulesAreDroppedNotFatal() {
        let rules = OutputRules(highlights: ["\"x\" nocolour", "justoneword", "/(/ red", "", "\"\" red"], notifications: ["", "/[/"])
        XCTAssertTrue(rules.isEmpty)
    }

    func testNotifications() {
        let rules = OutputRules(highlights: [], notifications: ["\"deploy finished\"", "/exit code [1-9]/"])
        XCTAssertEqual(rules.notificationMatch(in: "log\nDEPLOY FINISHED ok\n"), "deploy finished")
        XCTAssertEqual(rules.notificationMatch(in: "exit code 2"), "exit code [1-9]")
        XCTAssertNil(rules.notificationMatch(in: "nothing"))
    }

    func testEveryColourNameIsUnderstood() {
        for color in RuleColor.allCases {
            XCTAssertEqual(OutputRules(highlights: ["x \(color.rawValue.uppercased())"], notifications: []).color(for: "x"), color)
        }
    }
}

final class ChainTests: XCTestCase {
    private let chain = Chain(name: "Ship", steps: [.init(script: "build"), .init(script: "test"), .init(script: "lint")])

    func testEveryStepRunsWhileTheyPass() {
        var seen: [String] = []
        let result = ChainRunner.run(chain) { _, step in
            seen.append(step.script)
            return .success
        }
        XCTAssertEqual(seen, ["build", "test", "lint"])
        XCTAssertTrue(result.succeeded)
        XCTAssertNil(result.stoppedAt)
        XCTAssertEqual(result.skipped, 0)
    }

    func testTheFirstFailureStopsTheChain() {
        var seen: [String] = []
        let result = ChainRunner.run(chain) { _, step in
            seen.append(step.script)
            return step.script == "test" ? .failure(exitCode: 3) : .success
        }
        XCTAssertEqual(seen, ["build", "test"], "lint never ran")
        XCTAssertFalse(result.succeeded)
        XCTAssertEqual(result.stoppedAt, 1)
        XCTAssertEqual(result.skipped, 1)
        XCTAssertEqual(result.outcomes, [.success, .failure(exitCode: 3)])
    }

    func testContinuingOnFailureRunsEverythingButStillFails() {
        var chain = chain
        chain.continueOnFailure = true
        var seen = 0
        let result = ChainRunner.run(chain) { index, _ in
            seen += 1
            return index == 0 ? .failure(exitCode: 1) : .success
        }
        XCTAssertEqual(seen, 3)
        XCTAssertFalse(result.succeeded, "a failed step is still a failed chain")
        XCTAssertNil(result.stoppedAt)
    }

    func testAStepThatWaitsIsAwaitedBeforeTheNextOne() async {
        var seen: [String] = []
        let result = await ChainRunner.run(chain) { _, step in
            await Task.yield()
            seen.append(step.script)
            return step.script == "build" ? .failure(exitCode: 2) : .success
        }
        XCTAssertEqual(seen, ["build"])
        XCTAssertEqual(result.stoppedAt, 0)
        XCTAssertEqual(result.skipped, 2)
    }

    func testAKilledStepStopsTheChainToo() {
        let result = ChainRunner.run(chain) { _, _ in .killed }
        XCTAssertEqual(result.stoppedAt, 0)
        XCTAssertEqual(result.skipped, 2)
    }

    func testAnEmptyChainSucceeds() {
        let result = ChainRunner.run(Chain(name: "none", steps: [])) { _, _ in .success }
        XCTAssertTrue(result.succeeded)
    }

    func testTheFileFormatIsPlainAndOldFilesStillLoad() throws {
        let json = #"[{"name":"Ship","steps":[{"script":"build","arguments":"--release"},{"script":"test","arguments":""}]}]"#
        let chains = try JSONDecoder().decode([Chain].self, from: Data(json.utf8))
        XCTAssertEqual(chains.first?.steps.first, Chain.Step(script: "build", arguments: "--release"))
        XCTAssertEqual(chains.first?.continueOnFailure, false, "missing means off")
    }

    func testLibraryRoundTripAndLookup() throws {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("srb-chains-\(UUID().uuidString)/chains.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let library = ChainLibrary(url: url)
        XCTAssertEqual(try library.load(), [], "no file yet")
        try library.save([chain, Chain(name: "Other", steps: [], continueOnFailure: true)])
        XCTAssertEqual(try library.chain(named: "ship"), chain, "ignoring case")
        XCTAssertEqual(try library.load().count, 2)
        XCTAssertThrowsError(try library.chain(named: "nope")) { XCTAssertEqual($0 as? ChainError, .unknown("nope", ["Ship", "Other"])) }
    }

    func testAnUnreadableFileSaysWhere() throws {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("srb-chains-bad-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try "{ not json".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try ChainLibrary(url: url).load()) {
            guard case .unreadable(let path, _) = $0 as? ChainError else { return XCTFail("\($0)") }
            XCTAssertEqual(path, url.path)
        }
        XCTAssertEqual(ChainError.unknown("x", []).errorDescription, "There are no chains yet. Add some to the chains file.")
    }
}

final class RunLogStoreTests: XCTestCase {
    private var root: URL!
    private var clock = Date(timeIntervalSince1970: 2_000_000)

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("srb-logs-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
    }

    private func store(keep: Int = 20) -> RunLogStore {
        RunLogStore(root: root, keep: keep, now: { [unowned self] in
            clock.addTimeInterval(1)
            return clock
        })
    }

    func testSavedRunsComeBackNewestFirstWithTheirOutcome() throws {
        let store = store()
        try store.save(output: "first\n", scriptPath: "/s/a.sh", outcome: .success, duration: 1.5)
        try store.save(output: "second\n", scriptPath: "/s/a.sh", outcome: .failure(exitCode: 2), duration: 3)
        let logs = store.logs(for: "/s/a.sh")
        XCTAssertEqual(logs.map(store.output(of:)), ["second\n", "first\n"])
        XCTAssertEqual(logs.map(\.outcome), [.failure(exitCode: 2), .success])
        XCTAssertEqual(logs.first?.duration, 3)
        XCTAssertEqual(store.logs(for: "/s/other.sh"), [])
    }

    func testOnlyTheNewestRunsAreKept() throws {
        let store = store(keep: 3)
        for index in 1...6 { try store.save(output: "run \(index)", scriptPath: "/s/a.sh", outcome: .success, duration: 0) }
        XCTAssertEqual(store.logs(for: "/s/a.sh").map(store.output(of:)), ["run 6", "run 5", "run 4"])
    }

    func testSearchFindsLinesAcrossRuns() throws {
        let store = store()
        try store.save(output: "ok\nERROR: disk full\n", scriptPath: "/s/a.sh", outcome: .failure(exitCode: 1), duration: 0)
        try store.save(output: "all fine\n", scriptPath: "/s/a.sh", outcome: .success, duration: 0)
        try store.save(output: "error again\nx", scriptPath: "/s/a.sh", outcome: .failure(exitCode: 1), duration: 0)
        let found = store.search("error", scriptPath: "/s/a.sh")
        XCTAssertEqual(found.map(\.text), ["error again", "ERROR: disk full"], "newest run first, ignoring case")
        XCTAssertEqual(found.map(\.line), [1, 2])
        XCTAssertTrue(store.search("", scriptPath: "/s/a.sh").isEmpty)
    }

    func testDiffAgainstThePreviousRun() throws {
        let store = store()
        let first = try store.save(output: "a\nb\nc", scriptPath: "/s/a.sh", outcome: .success, duration: 0)
        let second = try store.save(output: "a\nB\nc", scriptPath: "/s/a.sh", outcome: .success, duration: 0)
        XCTAssertNil(store.diffAgainstPrevious(first), "nothing before the oldest")
        let diff = try XCTUnwrap(store.diffAgainstPrevious(second))
        XCTAssertEqual(diff.filter { $0.kind != .same }.map(\.text), ["b", "B"])
    }

    func testBigOutputKeepsItsEndAndSaysSo() throws {
        let store = store()
        let big = String(repeating: "x", count: 1_200_000) + "THE END"
        let log = try store.save(output: big, scriptPath: "/s/a.sh", outcome: .success, duration: 0)
        let text = store.output(of: log)
        XCTAssertTrue(text.hasPrefix("[earlier output omitted]"))
        XCTAssertTrue(text.hasSuffix("THE END"))
        XCTAssertLessThan(text.utf8.count, 1_000_100)
    }

    func testUnicodeAndForgetting() throws {
        let store = store()
        let text = "\u{1F600} caf\u{00E9} \u{4E2D}\u{6587}\n\u{1B}[31mred\u{1B}[0m"
        let log = try store.save(output: text, scriptPath: "/s/a.sh", outcome: .success, duration: 0)
        XCTAssertEqual(store.output(of: log), text)
        store.forget("/s/a.sh")
        XCTAssertEqual(store.logs(for: "/s/a.sh"), [])
    }

    func testWhatWentInIsSavedWithWhatCameOut() throws {
        let store = store()
        try store.save(output: "out", scriptPath: "/s/a.sh", outcome: .success, duration: 1, arguments: "--fast main", input: "piped text", inputSource: "Other Script")
        let log = try XCTUnwrap(store.logs(for: "/s/a.sh").first)
        XCTAssertEqual(log.arguments, "--fast main")
        XCTAssertEqual(log.input, "piped text")
        XCTAssertEqual(log.inputSource, "Other Script")
    }

    func testARunSavedBeforeInputWasKeptStillLoads() throws {
        let store = store()
        let folder = store.folder(for: "/s/old.sh")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = #"{"scriptPath":"/s/old.sh","date":700000000,"outcome":{"success":{}},"duration":2,"output":"hello"}"#
        try Data(old.utf8).write(to: folder.appendingPathComponent("700000000000.json"))

        let log = try XCTUnwrap(store.logs(for: "/s/old.sh").first, "a log from before input was recorded")
        XCTAssertEqual(store.output(of: log), "hello")
        XCTAssertEqual(log.arguments, "")
        XCTAssertNil(log.input)
    }

    func testHugeInputIsCutSoOneRunCannotFillTheDisk() throws {
        let store = store()
        try store.save(output: "", scriptPath: "/s/a.sh", outcome: .success, duration: 0, input: String(repeating: "x", count: 500_000))
        XCTAssertEqual(store.logs(for: "/s/a.sh").first?.input?.utf8.count, 100_000)
    }

    func testRecentRunsOfEveryScriptComeNewestFirstUpToTheLimit() throws {
        let store = store()
        try store.save(output: "1", scriptPath: "/s/a.sh", outcome: .success, duration: 0)
        try store.save(output: "2", scriptPath: "/s/b.sh", outcome: .success, duration: 0)
        try store.save(output: "3", scriptPath: "/s/a.sh", outcome: .success, duration: 0)
        try store.save(output: "4", scriptPath: "/s/c.sh", outcome: .success, duration: 0)

        XCTAssertEqual(store.recent(limit: 10).map(store.output(of:)), ["4", "3", "2", "1"])
        XCTAssertEqual(store.recent(limit: 2).map(store.output(of:)), ["4", "3"])
        XCTAssertEqual(store.recent(limit: 2).map(\.scriptPath), ["/s/c.sh", "/s/a.sh"])
    }

    func testRecentOnAnEmptyStoreIsEmpty() {
        XCTAssertEqual(store().recent(limit: 5), [])
    }

    func testForgettingAllRemovesEveryScriptsRuns() throws {
        let store = store()
        try store.save(output: "1", scriptPath: "/s/a.sh", outcome: .success, duration: 0)
        try store.save(output: "2", scriptPath: "/s/b.sh", outcome: .success, duration: 0)
        store.forgetAll()
        XCTAssertEqual(store.recent(limit: 10), [])
        XCTAssertEqual(store.logs(for: "/s/a.sh"), [])
        try store.save(output: "3", scriptPath: "/s/a.sh", outcome: .success, duration: 0)
        XCTAssertEqual(store.recent(limit: 10).count, 1, "it keeps working afterwards")
    }

    func testOneRunCanBeRemovedWithoutTouchingTheOthers() throws {
        let store = store()
        try store.save(output: "keep", scriptPath: "/s/a.sh", outcome: .success, duration: 0)
        let doomed = try store.save(output: "drop", scriptPath: "/s/a.sh", outcome: .success, duration: 0)
        store.remove(doomed)
        XCTAssertEqual(store.recent(limit: 10).map(store.output(of:)), ["keep"])
    }

    func testFilteringRunsNeedsEveryWordAndIgnoresCase() throws {
        let store = store()
        let log = try store.save(output: "", scriptPath: "/s/deploy.sh", outcome: .failure(exitCode: 2), duration: 1, arguments: "--env Staging")
        XCTAssertTrue(log.matches("", scriptName: "Deploy"), "no query shows everything")
        XCTAssertTrue(log.matches("deploy staging", scriptName: "Deploy"), "name and arguments together")
        XCTAssertTrue(log.matches("FAILED", scriptName: "Deploy"), "the outcome is searchable")
        XCTAssertFalse(log.matches("deploy production", scriptName: "Deploy"), "every word must match")
    }

    func testFilteringRunsLooksAtTheTextItWasGiven() throws {
        let store = store()
        let log = try store.save(output: "", scriptPath: "/s/a.sh", outcome: .success, duration: 0, input: "customer 4711", inputSource: "Export")
        XCTAssertTrue(log.matches("4711", scriptName: "A"))
    }

    func testRunsOfDifferentScriptsNeverShareAnId() throws {
        let frozen = Date(timeIntervalSince1970: 3_000_000)
        let store = RunLogStore(root: root, now: { frozen })
        let one = try store.save(output: "", scriptPath: "/s/a.sh", outcome: .success, duration: 0)
        let two = try store.save(output: "", scriptPath: "/s/b.sh", outcome: .success, duration: 0)
        XCTAssertEqual(one.id, two.id, "the same millisecond gives the same file name")
        XCTAssertNotEqual(one.uniqueID, two.uniqueID)
    }

    func testTwoRunsInTheSameMillisecondBothSurvive() throws {
        let frozen = Date(timeIntervalSince1970: 3_000_000)
        let store = RunLogStore(root: root, now: { frozen })
        try store.save(output: "one", scriptPath: "/s/a.sh", outcome: .success, duration: 0)
        try store.save(output: "two", scriptPath: "/s/a.sh", outcome: .success, duration: 0)
        XCTAssertEqual(store.logs(for: "/s/a.sh").map(store.output(of:)), ["two", "one"])
    }
}
