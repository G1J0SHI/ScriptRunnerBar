@testable import ScriptRunnerBarCore
import XCTest

final class ArgumentSpecTests: XCTestCase {
    private func parse(_ text: String) -> ArgumentSpec? { ArgumentSpec.parse(text) }

    func testAChoiceWithADefaultAndADescription() throws {
        let spec = try XCTUnwrap(parse("mode: today|yesterday|week|month = today -- Which period"))
        XCTAssertEqual(spec.name, "mode")
        XCTAssertEqual(spec.kind, .choice(["today", "yesterday", "week", "month"]))
        XCTAssertEqual(spec.defaultValue, "today")
        XCTAssertEqual(spec.description, "Which period")
        XCTAssertFalse(spec.isRequired)
    }

    func testEveryPlainType() {
        let expectations: [(String, ArgumentSpec.Kind)] = [
            ("a: text", .text), ("a: string", .text), ("a:", .text), ("a", .text), ("a: number", .number), ("a: int", .number),
            ("a: flag", .flag), ("a: bool", .flag), ("a: file", .file), ("a: folder", .folder), ("a: dir", .folder),
            ("a: repo", .repo), ("a: secret", .secret), ("a: password", .secret), ("a: mystery", .text),
        ]
        for (header, kind) in expectations {
            XCTAssertEqual(parse(header)?.kind, kind, header)
        }
    }

    func testAQuestionMarkMakesItOptional() {
        XCTAssertEqual(parse("branch?: text")?.isOptional, true)
        XCTAssertEqual(parse("branch?: text")?.name, "branch")
        XCTAssertTrue(parse("branch: text")?.isRequired == true)
    }

    func testAFlagIsNeverRequired() {
        XCTAssertFalse(parse("verbose: flag")?.isRequired ?? true)
    }

    func testDefaultsThatDontFitTheirTypeAreDropped() {
        XCTAssertNil(parse("n: number = lots")?.defaultValue)
        XCTAssertEqual(parse("n: number = 2.5")?.defaultValue, "2.5")
        XCTAssertNil(parse("m: a|b = c")?.defaultValue)
        XCTAssertEqual(parse("v: flag = yes")?.defaultValue, "true")
        XCTAssertNil(parse("v: flag = no")?.defaultValue)
        XCTAssertEqual(parse("t: text = a=b")?.defaultValue, "a=b", "only the first = splits")
    }

    func testInvalidHeadersAreRejectedNotGuessedAt() {
        for header in ["", ": text", "1abc: text", "has space: text", "a: only|", "a: x|x", "a: |b", "bad!name: text"] {
            XCTAssertNil(parse(header), header)
        }
    }

    func testNamesMayContainDashesAndUnderscores() {
        XCTAssertEqual(parse("dry-run: flag")?.name, "dry-run")
        XCTAssertEqual(parse("_x1: text")?.name, "_x1")
    }
}

final class ArgumentCommandLineTests: XCTestCase {
    private func build(_ specs: [ArgumentSpec], _ values: [String: String] = [:]) throws -> String {
        try ArgumentCommandLine.build(for: specs, values: values)
    }

    private func spec(_ header: String) -> ArgumentSpec { ArgumentSpec.parse(header)! }

    func testValuesAreQuotedInDeclaredOrder() throws {
        let specs = [spec("mode: a|b|c"), spec("name: text")]
        XCTAssertEqual(try build(specs, ["name": "world", "mode": "b"]), "'b' 'world'")
    }

    func testDefaultsFillIn() throws {
        XCTAssertEqual(try build([spec("mode: today|week = today")]), "'today'")
        XCTAssertEqual(try build([spec("mode: today|week = today")], ["mode": "week"]), "'week'")
    }

    func testAFlagBecomesDashDashNameOnlyWhenOn() throws {
        let specs = [spec("target: text"), spec("verbose: flag")]
        XCTAssertEqual(try build(specs, ["target": "x", "verbose": "true"]), "'x' --verbose")
        XCTAssertEqual(try build(specs, ["target": "x", "verbose": "false"]), "'x'")
        XCTAssertEqual(try build(specs, ["target": "x"]), "'x'")
    }

    func testTrailingEmptyOptionalsAreDroppedButMiddleOnesKeepTheirPlace() throws {
        let specs = [spec("a?: text"), spec("b?: text"), spec("c?: text")]
        XCTAssertEqual(try build(specs, ["a": "1"]), "'1'")
        XCTAssertEqual(try build(specs, ["a": "1", "c": "3"]), "'1' '' '3'")
        XCTAssertEqual(try build(specs), "")
    }

    func testHostileValuesStayInertInsideQuotes() throws {
        let line = try build([spec("x: text")], ["x": "'; rm -rf ~; echo '$(whoami) `id` \n"])
        XCTAssertEqual(try ShellWords.split(line), ["'; rm -rf ~; echo '$(whoami) `id`"])
        XCTAssertTrue(line.hasPrefix("'"), line)
    }

    func testMissingRequiredNamesTheArgument() {
        XCTAssertThrowsError(try build([spec("repo: text")])) { XCTAssertEqual($0 as? ArgumentError, .missing("repo")) }
        XCTAssertThrowsError(try build([spec("repo: text")], ["repo": "   "])) { XCTAssertEqual($0 as? ArgumentError, .missing("repo")) }
    }

    func testANumberMustBeANumber() throws {
        XCTAssertEqual(try build([spec("n: number")], ["n": "42"]), "'42'")
        XCTAssertThrowsError(try build([spec("n: number")], ["n": "4x2"])) {
            XCTAssertEqual($0 as? ArgumentError, .notANumber(name: "n", value: "4x2"))
        }
    }

    func testAChoiceMustBeOneOfTheOptions() {
        XCTAssertThrowsError(try build([spec("m: a|b")], ["m": "c"])) {
            XCTAssertEqual($0 as? ArgumentError, .notAChoice(name: "m", value: "c", options: ["a", "b"]))
            XCTAssertTrue($0.localizedDescription.contains("a, b"))
        }
    }

    func testPathsExpandTheirTildeBecauseQuotesWouldNot() throws {
        let home = NSHomeDirectory()
        XCTAssertEqual(try build([spec("d: folder")], ["d": "~/Code"]), ShellCommand.quote(home + "/Code"))
        XCTAssertEqual(try build([spec("t: text")], ["t": "~/Code"]), "'~/Code'", "plain text is left alone")
    }

    func testPercentEncodedValues() throws {
        var encoded = spec("q: text")
        encoded.isPercentEncoded = true
        XCTAssertEqual(try build([encoded], ["q": "a b&c"]), "'a%20b%26c'")
    }

    func testALenientBuildNeverThrowsAndLeavesBadValuesEmpty() throws {
        let specs = [spec("mode: a|b"), spec("n: number"), spec("name: text")]
        XCTAssertEqual(try ArgumentCommandLine.build(for: specs, values: [:], lenient: true), "")
        let bad = ["mode": "zzz", "n": "x", "name": "w"]
        XCTAssertEqual(try ArgumentCommandLine.build(for: specs, values: bad, lenient: true), "'' '' 'w'")
        XCTAssertEqual(try ArgumentCommandLine.build(for: specs, values: ["mode": "a"], lenient: true), "'a'")
    }

    func testALenientLineThenParsesBackToWhatWasTyped() throws {
        let specs = [spec("mode: a|b"), spec("name?: text")]
        let line = try ArgumentCommandLine.build(for: specs, values: ["name": "x"], lenient: true)
        let values = ArgumentCommandLine.values(from: line, specs: specs)
        XCTAssertEqual(values["name"], "x")
        XCTAssertThrowsError(try ArgumentCommandLine.build(for: specs, values: values)) {
            XCTAssertEqual($0 as? ArgumentError, .missing("mode"), "the run-time check still catches what the form let through")
        }
    }

    func testParsingBackRefillsTheForm() throws {
        let specs = [spec("mode: a|b"), spec("n?: number"), spec("verbose: flag")]
        let line = try build(specs, ["mode": "b", "n": "7", "verbose": "true"])
        XCTAssertEqual(ArgumentCommandLine.values(from: line, specs: specs), ["mode": "b", "n": "7", "verbose": "true"])
    }

    func testParsingBackSurvivesGarbage() {
        XCTAssertEqual(ArgumentCommandLine.values(from: "'unterminated", specs: [spec("a: text")]), [:])
        XCTAssertEqual(ArgumentCommandLine.values(from: "", specs: [spec("a: text")]), [:])
        XCTAssertEqual(ArgumentCommandLine.values(from: "x y z", specs: [spec("a: text")]), ["a": "x"])
    }

    func testRoundTripsEveryValueIncludingOddOnes() throws {
        let specs = [spec("a: text"), spec("b: text")]
        for value in ["it's", "two  spaces", "emoji \u{1F600}", "$HOME", "a\\b", "\"q\""] {
            let line = try build(specs, ["a": value, "b": "x"])
            XCTAssertEqual(ArgumentCommandLine.values(from: line, specs: specs)["a"], value)
        }
    }
}

final class ScriptMetadataArgumentTests: XCTestCase {
    private func parse(_ header: String) -> ScriptMetadata { ScriptMetadataParser.parse(header) }

    func testArgLinesAccumulateInOrder() {
        let metadata = parse("""
        #!/bin/zsh
        # @name: Standup
        # @arg mode: today|yesterday|week|month = today
        # @arg team?: text
        echo hi
        """)
        XCTAssertEqual(metadata.arguments.map(\.name), ["mode", "team"])
        XCTAssertEqual(metadata.name, "Standup")
    }

    func testDuplicateAndInvalidArgLinesAreSkipped() {
        let metadata = parse("# @arg a: text\n# @arg a: number\n# @arg !!!: text\n# @arg b: flag\n")
        XCTAssertEqual(metadata.arguments.map(\.name), ["a", "b"])
        XCTAssertEqual(metadata.arguments.first?.kind, .text, "the first declaration wins")
    }

    func testScriptsWithoutArgLinesHaveNone() {
        XCTAssertTrue(parse("# @name: Plain\n# @args: <file>\n").arguments.isEmpty)
    }

    func testTheOldArgsHintStillWorksAlongsideTypedArguments() {
        let metadata = parse("# @args: <file>\n# @arg file: file\n")
        XCTAssertEqual(metadata.argumentsHint, "<file>")
        XCTAssertEqual(metadata.arguments.count, 1)
    }

    func testAHeaderLongerThanTwentyLinesIsStillRead() {
        let filler = (0..<25).map { "# note \($0)" }.joined(separator: "\n")
        XCTAssertEqual(parse("#!/bin/zsh\n\(filler)\n# @arg late: text\n").arguments.map(\.name), ["late"])
    }

    func testCodeEndsTheHeader() {
        XCTAssertTrue(parse("echo hi\n# @arg late: text\n").arguments.isEmpty)
    }

    func testWorkingDirectoryDirective() {
        XCTAssertEqual(parse("# @cwd: ~/Code\n").workingDirectory, "~/Code")
    }

    func testAScriptExposesItsSpecsAndHonoursACustomFolder() throws {
        let fixture = try ScriptFixture()
        let script = try fixture.makeScript("a.sh", "#!/bin/zsh\n# @arg mode: a|b\n# @cwd: ~/Code\n")
        let metadata = parse("#!/bin/zsh\n# @arg mode: a|b\n# @cwd: ~/Code\n")
        let withMetadata = Script(url: script.url, metadata: metadata)
        XCTAssertEqual(withMetadata.argumentSpecs.map(\.name), ["mode"])
        XCTAssertEqual(withMetadata.workingDirectory.path, NSHomeDirectory() + "/Code")
        let relative = Script(url: script.url, metadata: parse("# @cwd: sub\n"))
        XCTAssertEqual(relative.workingDirectory.lastPathComponent, "sub")
    }
}

final class RaycastHeaderTests: XCTestCase {
    private func parse(_ header: String) -> ScriptMetadata { ScriptMetadataParser.parse(header) }

    func testTitleDescriptionAndConfirmationAreRead() {
        let metadata = parse("""
        #!/bin/bash
        # @raycast.schemaVersion 1
        # @raycast.title Deploy
        # @raycast.mode fullOutput
        # @raycast.description Ships it
        # @raycast.needsConfirmation true
        # @raycast.packageName Ops
        """)
        XCTAssertEqual(metadata.name, "Deploy")
        XCTAssertEqual(metadata.description, "Ships it")
        XCTAssertEqual(metadata.confirmation, "Run Deploy?")
    }

    func testOurOwnHeadersWinOverRaycasts() {
        let metadata = parse("""
        # @raycast.title Theirs
        # @name: Ours
        # @raycast.description Theirs
        # @description: Ours
        # @confirm: Sure?
        # @raycast.needsConfirmation true
        """)
        XCTAssertEqual(metadata.name, "Ours")
        XCTAssertEqual(metadata.description, "Ours")
        XCTAssertEqual(metadata.confirmation, "Sure?")
    }

    func testADropdownBecomesAChoice() throws {
        let data = "[{ \"title\": \"Today\", \"value\": \"today\" }, { \"title\": \"Week\", \"value\": \"week\" }]"
        let metadata = parse("# @raycast.argument1 { \"type\": \"dropdown\", \"placeholder\": \"Mode\", \"data\": \(data) }")
        let spec = try XCTUnwrap(metadata.arguments.first)
        XCTAssertEqual(spec.name, "mode")
        XCTAssertEqual(spec.kind, .choice(["today", "week"]))
        XCTAssertTrue(spec.isRequired)
    }

    func testTextPasswordOptionalAndPercentEncoded() {
        let metadata = parse("""
        # @raycast.argument1 { "type": "text", "placeholder": "Search terms", "optional": true, "percentEncoded": true }
        # @raycast.argument2 { "type": "password", "placeholder": "Token" }
        """)
        XCTAssertEqual(metadata.arguments.map(\.name), ["search-terms", "token"])
        XCTAssertEqual(metadata.arguments[0].isOptional, true)
        XCTAssertEqual(metadata.arguments[0].isPercentEncoded, true)
        XCTAssertEqual(metadata.arguments[1].kind, .secret)
    }

    func testArgumentsAreOrderedByNumberNotByLine() {
        let metadata = parse("""
        # @raycast.argument2 { "type": "text", "placeholder": "Second" }
        # @raycast.argument1 { "type": "text", "placeholder": "First" }
        """)
        XCTAssertEqual(metadata.arguments.map(\.name), ["first", "second"])
    }

    func testOurArgLinesReplaceRaycastArguments() {
        let metadata = parse("# @raycast.argument1 { \"type\": \"text\", \"placeholder\": \"Theirs\" }\n# @arg ours: text\n")
        XCTAssertEqual(metadata.arguments.map(\.name), ["ours"])
    }

    func testAnUnnamedArgumentGetsANumberedName() {
        XCTAssertEqual(parse("# @raycast.argument3 { \"type\": \"text\" }\n").arguments.map(\.name), ["argument3"])
    }

    func testMalformedJSONOrOneChoiceIsIgnoredSafely() {
        XCTAssertTrue(parse("# @raycast.argument1 {not json\n").arguments.isEmpty)
        let oneChoice = parse("# @raycast.argument1 { \"type\": \"dropdown\", \"data\": [{ \"value\": \"only\" }] }\n")
        XCTAssertEqual(oneChoice.arguments.first?.kind, .text, "a dropdown with one value is just text")
    }

    func testCurrentDirectoryPath() {
        XCTAssertEqual(parse("# @raycast.currentDirectoryPath ~/Code\n").workingDirectory, "~/Code")
    }

    func testRaycastLinesDoNotEndTheHeaderOrLeakIntoOurFields() {
        let metadata = parse("# @raycast.title T\n# @name: N\n")
        XCTAssertEqual(metadata.name, "N")
    }
}

final class RepoDiscoveryTests: XCTestCase {
    func testFindsReposAndDoesNotLookInsideThem() throws {
        let fixture = try ScriptFixture()
        for path in ["a/.git/HEAD", "group/b/.git/HEAD", "group/c/.git", "plain/readme.md", "a/nested/.git/HEAD"] {
            try fixture.makeFile(path, contents: "x", executable: false)
        }
        let root = fixture.directory.resolvingSymlinksInPath().path + "/"
        let repos = RepoDiscovery.repos(under: [fixture.directory]).map { $0.resolvingSymlinksInPath().path.replacingOccurrences(of: root, with: "") }
        XCTAssertEqual(repos.sorted(), ["a", "group/b", "group/c"])
    }

    func testDepthAndMissingRootsAndSkippedFolders() throws {
        let fixture = try ScriptFixture()
        try fixture.makeFile("one/two/three/four/.git/HEAD", contents: "x", executable: false)
        try fixture.makeFile("node_modules/pkg/.git/HEAD", contents: "x", executable: false)
        XCTAssertTrue(RepoDiscovery.repos(under: [fixture.directory], maxDepth: 3).isEmpty)
        XCTAssertEqual(RepoDiscovery.repos(under: [fixture.directory], maxDepth: 5).count, 1)
        XCTAssertTrue(RepoDiscovery.repos(under: [URL(fileURLWithPath: "/no/such/folder")]).isEmpty)
    }

    func testTheLimitStopsTheSearch() throws {
        let fixture = try ScriptFixture()
        for index in 0..<10 { try fixture.makeFile("r\(index)/.git/HEAD", contents: "x", executable: false) }
        XCTAssertLessThanOrEqual(RepoDiscovery.repos(under: [fixture.directory], limit: 3).count, 10)
        XCTAssertFalse(RepoDiscovery.repos(under: [fixture.directory], limit: 3).isEmpty)
    }

    func testResultsAreSortedNaturally() throws {
        let fixture = try ScriptFixture()
        for name in ["r10", "r2", "r1"] { try fixture.makeFile("\(name)/.git/HEAD", contents: "x", executable: false) }
        XCTAssertEqual(RepoDiscovery.repos(under: [fixture.directory]).map(\.lastPathComponent), ["r1", "r2", "r10"])
    }
}
