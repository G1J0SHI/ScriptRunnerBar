@testable import ScriptRunnerBarCore
import XCTest

final class ScriptResolverTests: XCTestCase {
    private func script(_ path: String, header: String = "") -> Script {
        Script(url: URL(fileURLWithPath: path), metadata: ScriptMetadataParser.parse(header))
    }

    private func link(_ target: String? = nil, id: String? = nil) -> ScriptLink {
        var link = ScriptLink(action: .run, target: target)
        link.id = id
        return link
    }

    func testFindsAScriptByFileNameOrNameIgnoringCase() throws {
        let scripts = [script("/s/standup.sh", header: "# @name: Daily Standup"), script("/s/build.sh")]
        XCTAssertEqual(try ScriptResolver.resolve(link("standup.sh"), in: scripts).filename, "standup.sh")
        XCTAssertEqual(try ScriptResolver.resolve(link("STANDUP.SH"), in: scripts).filename, "standup.sh")
        XCTAssertEqual(try ScriptResolver.resolve(link("daily standup"), in: scripts).filename, "standup.sh")
    }

    func testAnUnknownNameIsNotFound() {
        XCTAssertThrowsError(try ScriptResolver.resolve(link("nope"), in: [script("/s/a.sh")])) {
            XCTAssertEqual($0 as? LinkError, .notFound("nope"))
        }
        XCTAssertThrowsError(try ScriptResolver.resolve(link("a"), in: [])) { XCTAssertEqual($0 as? LinkError, .notFound("a")) }
    }

    func testAnAmbiguousNameIsRefusedAndAnIDResolvesIt() throws {
        let scripts = [script("/one/deploy.sh"), script("/two/deploy.sh")]
        XCTAssertThrowsError(try ScriptResolver.resolve(link("deploy.sh"), in: scripts)) {
            XCTAssertEqual($0 as? LinkError, .ambiguous(["deploy.sh", "deploy.sh"]))
        }
        XCTAssertEqual(try ScriptResolver.resolve(link(id: "/two/deploy.sh"), in: scripts).id, "/two/deploy.sh")
    }

    func testANameThatMatchesAnotherScriptsFileNameIsAmbiguousToo() {
        let scripts = [script("/s/build.sh"), script("/s/other.sh", header: "# @name: build.sh")]
        XCTAssertThrowsError(try ScriptResolver.resolve(link("build.sh"), in: scripts))
    }

    func testAnUnknownIDIsNotFoundEvenWithAGoodName() {
        XCTAssertThrowsError(try ScriptResolver.resolve(link("a.sh", id: "/gone/a.sh"), in: [script("/s/a.sh")])) {
            XCTAssertEqual($0 as? LinkError, .notFound("/gone/a.sh"))
        }
    }

    // MARK: - Making links

    func testALinkUsesTheFileNameWhenThatIsUnique() throws {
        let scripts = [script("/s/standup.sh"), script("/s/build.sh")]
        let made = ScriptResolver.link(for: scripts[0], among: scripts)
        XCTAssertEqual(made.target, "standup.sh")
        XCTAssertNil(made.id)
        XCTAssertEqual(try ScriptResolver.resolve(made, in: scripts).id, scripts[0].id)
    }

    func testALinkFallsBackToTheIDWhenNamesClash() throws {
        let scripts = [script("/one/deploy.sh"), script("/two/deploy.sh")]
        let made = ScriptResolver.link(for: scripts[1], among: scripts)
        XCTAssertNil(made.target)
        XCTAssertEqual(made.id, "/two/deploy.sh")
        XCTAssertEqual(try ScriptResolver.resolve(made, in: scripts).id, "/two/deploy.sh")
    }

    func testEveryLinkMadeCanBeOpenedAgain() throws {
        let scripts = [script("/s/a b.sh", header: "# @name: Odd / Name"), script("/s/c.sh", header: "# @name: Back\\slash"), script("/s/plain.sh")]
        for script in scripts {
            let made = ScriptResolver.link(for: script, among: scripts, arguments: "x y")
            let parsed = try ScriptLink.parse(made.url)
            XCTAssertEqual(try ScriptResolver.resolve(parsed, in: scripts).id, script.id, "\(script.filename) -> \(made.url)")
        }
    }

    func testPlainScriptsKeepTheirArgumentsAsText() {
        let plain = script("/s/a.sh")
        XCTAssertEqual(ScriptResolver.link(for: plain, among: [plain], arguments: "--fast 'a b'").arguments, "--fast 'a b'")
        XCTAssertNil(ScriptResolver.link(for: plain, among: [plain], arguments: "   ").arguments)
    }

    func testTypedScriptsGetNamedValuesAndNeverSecrets() {
        let typed = script("/s/a.sh", header: "# @arg mode: a|b|c\n# @arg token: secret\n# @arg n?: number\n")
        let line = (try? ArgumentCommandLine.build(for: typed.argumentSpecs, values: ["mode": "b", "token": "hunter2", "n": "3"])) ?? ""
        let made = ScriptResolver.link(for: typed, among: [typed], arguments: line)
        XCTAssertEqual(made.named, ["mode": "b", "n": "3"])
        XCTAssertNil(made.arguments)
        XCTAssertFalse(made.url.absoluteString.contains("hunter2"))
    }
}

@MainActor
final class LinkArgumentsTests: XCTestCase {
    private func script(_ header: String = "") -> Script {
        Script(url: URL(fileURLWithPath: "/s/a.sh"), metadata: ScriptMetadataParser.parse(header))
    }

    private func line(_ arguments: String? = nil, named: [String: String] = [:], for script: Script) throws -> String {
        var link = ScriptLink(action: .run, target: "a.sh")
        link.arguments = arguments
        link.named = named
        return try LinkArguments.commandLine(for: link, script: script, home: "/Users/test")
    }

    // MARK: - Plain scripts

    func testWordsAreQuotedIndividually() throws {
        XCTAssertEqual(try line("one 'two three' \"four five\"", for: script()), "'one' 'two three' 'four five'")
        XCTAssertEqual(try line(nil, for: script()), "")
        XCTAssertEqual(try line("   ", for: script()), "")
    }

    func testQuotedShellSyntaxArrivesAsPlainWords() throws {
        for text in ["$(whoami)", "`id`", "a|b", "a && b", "a > /tmp/x", "$HOME", "*", "a;b", "; rm -rf ~"] {
            let quoted = try line(ShellCommand.quote(text), for: script())
            XCTAssertEqual(try ShellWords.split(quoted), [text], text)
        }
    }

    func testUnquotedShellSyntaxIsRefusedWithAReason() {
        let hostile = [
            ("; rm -rf ~", ";"), ("a | b", "|"), ("a > /tmp/x", ">"), ("a < /tmp/x", "<"),
            ("$(whoami)", "$("), ("`id`", "`"), ("ok; rm -rf ~", ";"),
        ]
        for (text, syntax) in hostile {
            XCTAssertThrowsError(try line(text, for: script()), text) {
                guard case .invalidArguments(let reason) = $0 as? LinkError else { return XCTFail("\($0)") }
                XCTAssertTrue(reason.contains(syntax) && reason.contains("quotes"), reason)
            }
        }
    }

    func testASimpleAmpersandInAURLIsFine() throws {
        XCTAssertEqual(try line("https://x.com/?a=1&b=2", for: script()), "'https://x.com/?a=1&b=2'")
    }

    func testALeadingTildeIsExpandedBecauseQuotesWouldNot() throws {
        XCTAssertEqual(try line("~/Code ~ a~b ~x", for: script()), "'/Users/test/Code' '/Users/test' 'a~b' '~x'")
    }

    func testAnUnclosedQuoteIsRefused() {
        XCTAssertThrowsError(try line("'oops", for: script())) {
            guard case .invalidArguments = $0 as? LinkError else { return XCTFail("\($0)") }
        }
    }

    func testTooManyWordsAreRefused() {
        XCTAssertThrowsError(try line(Array(repeating: "x", count: 51).joined(separator: " "), for: script())) {
            XCTAssertEqual($0 as? LinkError, .tooLarge)
        }
        XCTAssertNoThrow(try line(Array(repeating: "x", count: 50).joined(separator: " "), for: script()))
    }

    func testNamedValuesNeedDeclaredArguments() {
        XCTAssertThrowsError(try line(named: ["mode": "week"], for: script())) { XCTAssertEqual($0 as? LinkError, .unknownArgument("mode")) }
    }

    // MARK: - Typed scripts

    private let typed = "# @arg mode: today|week = today\n# @arg count?: number\n# @arg verbose: flag\n# @arg token?: secret\n"

    func testNamedValuesBecomeQuotedPositionalArguments() throws {
        XCTAssertEqual(try line(named: ["mode": "week", "count": "3", "verbose": "true"], for: script(typed)), "'week' '3' --verbose")
    }

    func testDefaultsApplyWhenALinkLeavesAnArgumentOut() throws {
        XCTAssertEqual(try line(named: [:], for: script(typed)), "'today'")
    }

    func testFreeTextArgumentsFillTypedPositionsToo() throws {
        XCTAssertEqual(try line("week 5", for: script(typed)), "'week' '5'")
        XCTAssertEqual(try line("week", named: ["mode": "today"], for: script(typed)), "'today'", "a named value wins")
    }

    func testValuesThatDontFitTheirTypeAreRefused() {
        for named in [["mode": "yesterday"], ["mode": "week", "count": "many"], ["mode": "'; rm -rf ~"]] {
            XCTAssertThrowsError(try line(named: named, for: script(typed)), "\(named)") {
                guard case .invalidArguments = $0 as? LinkError else { return XCTFail("\($0)") }
            }
        }
    }

    func testARequiredArgumentCannotBeLeftOut() {
        let required = script("# @arg project: text\n")
        XCTAssertThrowsError(try line(named: [:], for: required)) {
            guard case .invalidArguments(let reason) = $0 as? LinkError else { return XCTFail("\($0)") }
            XCTAssertTrue(reason.contains("project"), reason)
        }
    }

    func testUnknownNamesAreRefusedEvenWhenTypedArgumentsExist() {
        XCTAssertThrowsError(try line(named: ["mode": "week", "extra": "x"], for: script(typed))) {
            XCTAssertEqual($0 as? LinkError, .unknownArgument("extra"))
        }
    }

    func testSecretsCannotTravelInALink() {
        XCTAssertThrowsError(try line(named: ["mode": "week", "token": "hunter2"], for: script(typed))) {
            guard case .invalidArguments(let reason) = $0 as? LinkError else { return XCTFail("\($0)") }
            XCTAssertTrue(reason.contains("Secrets"), reason)
        }
    }

    // MARK: - End to end

    /// The headline safety check: quoted hostile text reaches the script as inert words, and nothing else happens.
    func testAHostileLinkRunsNothingBeyondTheScript() throws {
        let fixture = try ScriptFixture()
        let marker = fixture.directory.appendingPathComponent("pwned")
        let script = try fixture.makeScript("echo-args.sh", "#!/bin/zsh\nfor a in \"$@\"; do print -r -- \"arg:$a\"; done\n")
        let touch = "touch \(marker.path)"
        var link = ScriptLink(action: .run, target: "echo-args.sh")
        link.arguments = ["'; \(touch)'", "'$(\(touch))'", "'`\(touch)`'", "'|'", "'&&'"].joined(separator: " ")

        let commandLine = try LinkArguments.commandLine(for: link, script: script)
        let run = try runToCompletion(script, arguments: commandLine)

        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path), "something in the link was executed")
        XCTAssertTrue(run.output.contains("arg:; touch"), run.output)
        XCTAssertTrue(run.output.contains("arg:$(touch"), run.output)
        XCTAssertTrue(run.output.contains("arg:|"), run.output)
        XCTAssertTrue(run.output.contains("arg:&&"), run.output)
    }

    func testTheUnquotedVersionNeverGetsAsFarAsStartingAProcess() throws {
        let fixture = try ScriptFixture()
        let marker = fixture.directory.appendingPathComponent("pwned")
        let script = try fixture.makeScript("a.sh", "#!/bin/zsh\ntrue\n")
        var link = ScriptLink(action: .run, target: "a.sh")
        link.arguments = "x; touch \(marker.path)"
        XCTAssertThrowsError(try LinkArguments.commandLine(for: link, script: script))
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    func testTheHeadlineExampleFromTheRoadmapIsRefused() throws {
        let fixture = try ScriptFixture()
        let script = try fixture.makeScript("a.sh", "#!/bin/zsh\nprint -r -- \"$#\"\n")
        let link = try ScriptLink.parse(XCTUnwrap(URL(string: "scriptrunnerbar://run/a.sh?args=%3B%20rm%20-rf%20~")))
        XCTAssertEqual(link.arguments, "; rm -rf ~")
        XCTAssertThrowsError(try LinkArguments.commandLine(for: link, script: script, home: fixture.directory.path)) {
            guard case .invalidArguments = $0 as? LinkError else { return XCTFail("\($0)") }
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.directory.path))
    }
}

final class LinkPolicyTests: XCTestCase {
    private func script(_ header: String = "") -> Script {
        Script(url: URL(fileURLWithPath: "/s/a.sh"), metadata: ScriptMetadataParser.parse(header))
    }

    private func decide(_ policy: LinkPolicy, _ action: ScriptLink.Action = .run, script: Script? = nil) -> LinkPolicy.Decision {
        policy.decide(ScriptLink(action: action, target: "a.sh"), script: script ?? self.script())
    }

    func testTheDefaultAsksBeforeRunning() {
        XCTAssertEqual(decide(LinkPolicy()), .ask)
        XCTAssertEqual(LinkPolicy().mode, .ask)
    }

    func testAllowedScriptsRunWithoutAskingInAskMode() {
        var policy = LinkPolicy()
        policy.allow("/s/a.sh")
        XCTAssertEqual(decide(policy), .run)
        policy.disallow("/s/a.sh")
        XCTAssertEqual(decide(policy), .ask)
    }

    func testOffRefusesToRunButStillShowsAndEdits() {
        let off = LinkPolicy(mode: .off, allowed: ["/s/a.sh"])
        XCTAssertEqual(decide(off), .refuse(.disabled))
        XCTAssertEqual(decide(off, .new, script: nil), .refuse(.disabled))
        XCTAssertEqual(decide(off, .show), .run)
        XCTAssertEqual(decide(off, .edit), .run)
    }

    func testAllowedOnlyRefusesEverythingElse() {
        var policy = LinkPolicy(mode: .allowedOnly)
        XCTAssertEqual(decide(policy), .refuse(.notAllowed))
        policy.allow("/s/a.sh")
        XCTAssertEqual(decide(policy), .run)
    }

    func testAScriptThatNeedsConfirmationAlwaysAsks() {
        let careful = script("# @confirm: Really deploy?\n")
        var policy = LinkPolicy()
        policy.allow(careful.id)
        XCTAssertEqual(decide(policy, script: careful), .ask)
        policy.mode = .allowedOnly
        XCTAssertEqual(decide(policy, script: careful), .ask)
    }

    func testCreatingAScriptFromALinkAlwaysAsks() {
        XCTAssertEqual(decide(LinkPolicy(), .new, script: nil), .ask)
        XCTAssertEqual(decide(LinkPolicy(mode: .allowedOnly), .new, script: nil), .ask)
    }

    func testThePolicySurvivesBeingSaved() throws {
        var policy = LinkPolicy(mode: .allowedOnly)
        policy.allow("/s/a.sh")
        let decoded = try JSONDecoder().decode(LinkPolicy.self, from: JSONEncoder().encode(policy))
        XCTAssertEqual(decoded, policy)
    }
}
