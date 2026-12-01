@testable import ScriptRunnerBarCore
import XCTest

final class ScriptSearchTests: XCTestCase {
    private func script(_ name: String, description: String? = nil, group: String? = nil) -> Script {
        Script(url: URL(fileURLWithPath: "/s/\(name.lowercased().replacingOccurrences(of: " ", with: "-")).sh"),
               metadata: ScriptMetadata(name: name, description: description), group: group)
    }

    private func names(_ scripts: [Script], _ query: String, history: RunHistory = RunHistory()) -> [String] {
        ScriptSearch.rank(scripts, query: query, history: history).map(\.displayName)
    }

    func testWordStartsFindScriptsFromAFewLetters() {
        let scripts = [script("Disk Usage"), script("Git Standup"), script("Port Status")]
        XCTAssertEqual(names(scripts, "gst"), ["Git Standup"])
        XCTAssertEqual(names(scripts, "du"), ["Disk Usage", "Git Standup"], "initials beat a substring mid-word (stan-du-p)")
    }

    func testBetterMatchesComeFirst() {
        let scripts = [script("Clean Branches", description: "deploy leftovers"), script("Redeploy"), script("Deploy Prod"), script("Deploy")]
        XCTAssertEqual(names(scripts, "deploy"), ["Deploy", "Deploy Prod", "Redeploy", "Clean Branches"],
                       "exact, then prefix, then substring, then description")
    }

    func testEveryWordMustMatchSomewhere() {
        let scripts = [script("Deploy", group: "prod"), script("Deploy", group: "staging")]
        XCTAssertEqual(ScriptSearch.rank(scripts, query: "deploy prod").map(\.group), ["prod"])
    }

    func testIndexCountsMatchesWithinWhatItIsAsked() {
        let index = ScriptSearch.Index([script("Deploy", group: "prod"), script("Deploy", group: "staging"), script("Backup", group: "prod")])
        let inProd: (Script) -> Bool = { $0.group == "prod" }

        XCTAssertEqual(index.count(matching: "deploy", where: inProd), 1)
        XCTAssertEqual(index.count(matching: "deploy", where: { _ in true }), 2)
        XCTAssertEqual(index.count(matching: "  ", where: inProd), 2, "an empty query matches everything asked about")
        XCTAssertEqual(index.count(matching: "zzz", where: { _ in true }), 0)
    }

    func testDescriptionsDoNotMatchLooseLetters() {
        XCTAssertNil(ScriptSearch.score(script("Thing", description: "xylophone quartet"), query: "xq"))
        XCTAssertNotNil(ScriptSearch.score(script("Thing", description: "xylophone quartet"), query: "quart"))
    }

    func testCamelCaseAndSeparatorsAreWordStarts() {
        XCTAssertNotNil(ScriptSearch.score(script("buildAndTest"), query: "bat"))
        XCTAssertNotNil(ScriptSearch.score(Script(url: URL(fileURLWithPath: "/s/run_unit-tests.sh")), query: "rut"))
    }

    func testRecentRunsBreakTiesButNeverBeatABetterMatch() {
        let scripts = [script("Deploy Prod"), script("Deploy Stage"), script("Redeploy")]
        let history = RunHistory(records: ["/s/deploy-stage.sh", "/s/redeploy.sh"].map {
            RunRecord(scriptID: $0, outcome: .success, duration: 1)
        })
        XCTAssertEqual(names(scripts, "deploy", history: history), ["Deploy Stage", "Deploy Prod", "Redeploy"])
    }
}

final class ArgumentMemoryTests: XCTestCase {
    func testRemembersRecentArgumentsNewestFirstWithoutDuplicates() {
        var memory = ArgumentMemory()
        for arguments in ["a", "b", " a ", "", "c"] { memory.remember(arguments, for: "x") }
        XCTAssertEqual(memory.recent(for: "x"), ["c", "a", "b"])
        XCTAssertEqual(memory.recent(for: "other"), [])
    }

    func testKeepsOnlyTheLatestFew() {
        var memory = ArgumentMemory()
        (1...20).forEach { memory.remember("\($0)", for: "x") }
        XCTAssertEqual(memory.recent(for: "x").count, ArgumentMemory.recentLimit)
        XCTAssertEqual(memory.recent(for: "x").first, "20")
    }

    func testPresetsAreSavedOnceAndLeaveTheRecentList() {
        var memory = ArgumentMemory()
        memory.remember("--env staging", for: "x")
        memory.remember("--env prod", for: "x")
        memory.savePreset("--env staging", for: "x")
        memory.savePreset("--env staging", for: "x")

        XCTAssertEqual(memory.presets(for: "x"), ["--env staging"])
        XCTAssertEqual(memory.recent(for: "x"), ["--env prod"])

        memory.removePreset("--env staging", for: "x")
        XCTAssertEqual(memory.recent(for: "x"), ["--env prod", "--env staging"])
    }

    func testSurvivesARelaunchAndForgetsDeletedScripts() throws {
        let preferences = try PreferenceStore(defaults: XCTUnwrap(UserDefaults(suiteName: "ArgumentMemory-\(UUID())")))
        var memory = preferences.argumentMemory
        memory.remember("-v", for: "x")
        memory.savePreset("-q", for: "x")
        preferences.argumentMemory = memory
        XCTAssertEqual(preferences.argumentMemory, memory)

        memory.forget(scriptID: "x")
        XCTAssertEqual(memory, ArgumentMemory())
    }
}

final class LineChangesTests: XCTestCase {
    func testFindsLinesThatWereNotThereLastTime() {
        XCTAssertEqual(LineChanges.changedLines(from: "a\nb\nc", to: "a\nB\nc\nd"), [1, 3])
        XCTAssertEqual(LineChanges.changedLines(from: "a\nb", to: "b\na"), [], "reordering isn't a change")
        XCTAssertEqual(LineChanges.changedLines(from: "a", to: "a\na"), [1], "a second copy is new")
        XCTAssertEqual(LineChanges.changedLines(from: "a", to: "a\n\n  "), [], "blank lines never count")
    }
}

private final class MemorySecretStore: SecretStore {
    var items: [String: Data] = [:]
    func data(for key: String) -> Data? { items[key] }
    func setData(_ data: Data, for key: String) throws { items[key] = data }
}

@MainActor
final class RequestEnvironmentTests: XCTestCase {
    func testPlaceholdersAreFoundAndFilledButUnknownOnesStay() {
        XCTAssertEqual(Placeholders.names(in: "{{base}}/u/{{ id }}?t={{base}}"), ["base", "id"])
        XCTAssertEqual(Placeholders.fill("{{base}}/u/{{ id }} {{nope}}", with: ["base": "https://x.dev", "id": "7"]),
                       "https://x.dev/u/7 {{nope}}")
    }

    func testDefaultsFillInOnlyWhenNoValueIsGiven() {
        let text = "{{host|localhost}}:{{port | 8080}}/{{path|}}"
        XCTAssertEqual(Placeholders.fill(text, with: [:]), "localhost: 8080/")
        XCTAssertEqual(Placeholders.fill(text, with: ["host": "x.dev", "path": "api"]), "x.dev: 8080/api")
        XCTAssertEqual(Placeholders.requiredNames(in: "{{a}} {{b|1}} {{a}} {{c}}"), ["a", "c"])
    }

    /// Where UTF-16 offsets and characters differ: emoji, accents and flags
    /// before, between and inside the values.
    func testFillingKeepsTheTextAroundPlaceholdersIntact() {
        let text = "\u{1F680} caf\u{00E9} {{a}}\u{1F1EE}\u{1F1F3}{{b}}e\u{0301} {{a}}!"
        XCTAssertEqual(Placeholders.fill(text, with: ["a": "\u{1F468}\u{200D}\u{1F4BB}", "b": "\u{00FC}"]),
                       "\u{1F680} caf\u{00E9} \u{1F468}\u{200D}\u{1F4BB}\u{1F1EE}\u{1F1F3}\u{00FC}e\u{0301} \u{1F468}\u{200D}\u{1F4BB}!")
        XCTAssertEqual(Placeholders.names(in: text), ["a", "b"])
    }

    func testAdjacentPlaceholdersAndValuesThatLookLikePlaceholders() {
        XCTAssertEqual(Placeholders.fill("{{a}}{{b}}{{a}}", with: ["a": "1", "b": "2"]), "121")
        XCTAssertEqual(Placeholders.fill("{{a}} {{b}}", with: ["a": "{{b}}", "b": "x"]), "{{b}} x", "values are not filled again")
        XCTAssertEqual(Placeholders.fill("no placeholders", with: ["a": "1"]), "no placeholders")
        XCTAssertEqual(Placeholders.fill("{{ }} {{a b}} {a}", with: ["a": "1"]), "{{ }} {{a b}} {a}", "not placeholders")
    }

    func testValuesCannotChangeHowTheCommandIsRead() {
        let request = SavedRequest(name: "R", command: "curl '{{base}}/items' -H 'Authorization: Bearer {{token}}'")
        let script = Script(request: request, cachedIn: URL(fileURLWithPath: "/tmp/c"),
                            variables: ["base": "https://x.dev", "token": "a' -o /etc/x '"])

        XCTAssertEqual(script.requestInvocation(typed: "")?.curlArguments,
                       ["https://x.dev/items", "-H", "Authorization: Bearer a' -o /etc/x '"])
        XCTAssertEqual(script.subtitle, "GET x.dev/items", "the list shows the real host")
        XCTAssertEqual(script.requestInvocation(typed: "")?.missing, [])
        let bare = Script(request: request, cachedIn: URL(fileURLWithPath: "/tmp/c"))
        XCTAssertEqual(bare.requestInvocation(typed: "")?.missing, ["base", "token"])
    }

    func testEnvironmentsLiveInTheSecretStoreNotThePreferences() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "Environments-\(UUID())"))
        let preferences = PreferenceStore(defaults: defaults)
        let store = MemorySecretStore()
        let library = EnvironmentLibrary(store: store, preferences: preferences)
        var changes = 0
        library.onChange = { changes += 1 }

        let staging = RequestEnvironment(name: "Staging", variables: [
            .init(name: "base", value: "https://staging.x.dev"), .init(name: "token", value: "s3cret", isSecret: true),
            .init(name: "  ", value: "ignored"),
        ])
        try library.replace(with: [staging])
        library.activate(staging.id)

        XCTAssertEqual(library.activeValues, ["base": "https://staging.x.dev", "token": "s3cret"])
        XCTAssertEqual(EnvironmentLibrary(store: store, preferences: preferences).environments, [staging], "survives a relaunch")
        let plist = defaults.dictionaryRepresentation().description
        XCTAssertFalse(plist.contains("s3cret"), "no value ever reaches the preferences file")

        try library.replace(with: [])
        XCTAssertNil(library.active, "deleting the active environment leaves none active")
        XCTAssertEqual(changes, 3)
    }
}

@MainActor
final class ScriptInputTests: XCTestCase {
    func testAScriptReadsWhatIsTyped() throws {
        let fixture = try ScriptFixture()
        let script = try fixture.makeScript("ask.sh", "#!/bin/zsh\nread 'name?Name: '\necho \"hello $name\"")
        let finished = expectation(description: "finished")
        var output = ""
        let coordinator = RunCoordinator()

        let run = try coordinator.start(script, arguments: "", onOutput: { output += $0.plainText }, onFinish: { _, _ in finished.fulfill() })
        XCTAssertTrue(run.acceptsInput)
        run.send("Ada\n")
        wait(for: [finished], timeout: 10)

        XCTAssertTrue(output.contains("hello Ada"), output)
        XCTAssertTrue(output.contains("Name: "), "the prompt shows because stdin is a terminal: \(output)")
        XCTAssertFalse(run.acceptsInput, "nothing to type into once it ends")
    }

    func testEndOfInputReleasesAScriptThatReadsEverything() throws {
        let fixture = try ScriptFixture()
        let script = try fixture.makeScript("count.sh", "#!/bin/zsh\nwc -l | tr -d ' '")
        let finished = expectation(description: "finished")
        var output = ""
        let coordinator = RunCoordinator()

        let run = try coordinator.start(script, arguments: "", onOutput: { output += $0.plainText }, onFinish: { _, _ in finished.fulfill() })
        run.send("one\ntwo\n")
        run.endInput()
        wait(for: [finished], timeout: 10)

        XCTAssertEqual(output.trimmingCharacters(in: .whitespacesAndNewlines), "2")
    }

    func testRequestsGetNoInput() throws {
        let cache = try ScriptFixture()
        let request = Script(request: SavedRequest(name: "R", command: "curl x.dev"), cachedIn: cache.directory)
        let coordinator = RunCoordinator()
        let run = try coordinator.start(request, arguments: "--max-time 1", onOutput: { _ in }, onFinish: { _, _ in })
        XCTAssertFalse(run.acceptsInput)
        run.stop()
    }
}

final class RequestArgumentTests: XCTestCase {
    private func invocation(_ command: String, typed: String, environment: [String: String] = [:]) throws -> RequestInvocation {
        try RequestInvocation(curl: CurlCommand(parsing: command), environment: environment, typed: typed)
    }

    func testPositionalWordsFillNumberedPlaceholders() throws {
        let result = try invocation("curl https://x.dev/users/{{1}}/posts/{{2}}", typed: "7 'hello world'")
        XCTAssertEqual(result.curlArguments, ["https://x.dev/users/7/posts/hello world"])
        XCTAssertEqual(result.extraArguments, "")
        XCTAssertEqual(result.missing, [])
    }

    func testNameValueWordsFillNamedPlaceholdersAndBeatTheEnvironment() throws {
        let result = try invocation("curl {{base}}/items?id={{id}}", typed: "id=42 base=http://other.dev",
                                    environment: ["base": "https://x.dev", "id": "1"])
        XCTAssertEqual(result.curlArguments, ["http://other.dev/items?id=42"])
    }

    func testWordsNothingUsedStillGoToCurl() throws {
        XCTAssertEqual(try invocation("curl x.dev/{{1}}", typed: "5 -v").extraArguments, "'-v'")
        let plain = try invocation("curl x.dev/a", typed: "-v --max-time $T")
        XCTAssertEqual(plain.extraArguments, "-v --max-time $T", "with no placeholders used, what you typed is passed as it always was")
        XCTAssertEqual(try invocation("curl --data a=b x.dev/{{id}}", typed: "a=b id=3").curlArguments, ["--data", "a=b", "x.dev/3"],
                       "name=value only fills names the request uses")
    }

    func testDefaultsFillInWhenNothingElseDoes() throws {
        let result = try invocation("curl 'x.dev/items?limit={{limit|10}}&q={{q}}'", typed: "")
        XCTAssertEqual(result.curlArguments, ["x.dev/items?limit=10&q={{q}}"])
        XCTAssertEqual(result.missing, ["q"], "a default makes a value optional; the rest are required")
        XCTAssertEqual(try invocation("curl 'x.dev?limit={{limit|10}}'", typed: "limit=50").curlArguments, ["x.dev?limit=50"])
    }

    func testMissingValuesAndTheFieldHint() throws {
        let result = try invocation("curl x.dev/{{1}}/{{id}}", typed: "")
        XCTAssertEqual(result.missing, ["1", "id"])
        XCTAssertEqual(try RequestInvocation.hint(for: CurlCommand(parsing: "curl x.dev/{{1}}/{{id}}/{{token}}"), environment: ["token": "t"]),
                       "<1> id=")
        XCTAssertNil(try RequestInvocation.hint(for: CurlCommand(parsing: "curl 'x.dev/{{n|1}}'"), environment: [:]))
    }

    func testTypedValuesCannotInjectIntoTheShellCommand() {
        let request = SavedRequest(name: "R", command: "curl x.dev/{{1}}")
        let script = Script(request: request, cachedIn: URL(fileURLWithPath: "/tmp/c"))
        let command = ShellCommand.command(for: script, arguments: "'$(touch /tmp/pwned)' -v")
        XCTAssertTrue(command.contains("'x.dev/$(touch /tmp/pwned)'"), command)
        XCTAssertTrue(command.hasSuffix("'-v'"), command)
    }
}
