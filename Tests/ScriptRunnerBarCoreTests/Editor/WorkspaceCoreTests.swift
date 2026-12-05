@testable import ScriptRunnerBarCore
import XCTest

final class ProjectSearchTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("srb-search-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    @discardableResult
    private func write(_ name: String, _ text: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func testFindsLiteralTextWithLineAndColumn() throws {
        let file = try write("a.sh", "echo one\nheader here\n  header again header\n")
        let found = try ProjectSearch.search(SearchOptions(query: "header"), in: [file])
        XCTAssertEqual(found.map(\.line), [2, 3, 3])
        XCTAssertEqual(found.map(\.column), [1, 3, 16])
        XCTAssertEqual(found.first?.lineText, "header here")
        XCTAssertEqual(found.first?.length, 6)
    }

    func testSpecialCharactersAreLiteralUnlessRegexIsOn() throws {
        let file = try write("a.sh", "a.b\naxb\n$(x)\n")
        XCTAssertEqual(try ProjectSearch.search(SearchOptions(query: "a.b"), in: [file]).map(\.line), [1])
        XCTAssertEqual(try ProjectSearch.search(SearchOptions(query: "a.b", isRegex: true), in: [file]).map(\.line), [1, 2])
        XCTAssertEqual(try ProjectSearch.search(SearchOptions(query: "$(x)"), in: [file]).map(\.line), [3])
    }

    func testCaseAndWholeWordOptions() throws {
        let file = try write("a.sh", "Foo\nfoo\nfoobar\n")
        XCTAssertEqual(try ProjectSearch.search(SearchOptions(query: "foo"), in: [file]).count, 3)
        XCTAssertEqual(try ProjectSearch.search(SearchOptions(query: "foo", isCaseSensitive: true), in: [file]).count, 2)
        XCTAssertEqual(try ProjectSearch.search(SearchOptions(query: "foo", matchesWholeWords: true), in: [file]).map(\.line), [1, 2])
    }

    func testBadInputIsReportedNotFatal() {
        XCTAssertThrowsError(try ProjectSearch.search(SearchOptions(query: ""), in: [])) { XCTAssertEqual($0 as? SearchError, .emptyQuery) }
        XCTAssertThrowsError(try ProjectSearch.search(SearchOptions(query: "(", isRegex: true), in: [])) {
            guard case .invalidPattern = $0 as? SearchError else { return XCTFail("\($0)") }
        }
    }

    func testBinaryAndMissingFilesAreSkippedAndTheLimitHolds() throws {
        let binary = directory.appendingPathComponent("b.bin")
        try Data([0xFF, 0xFE, 0x00, 0x66, 0x6F, 0x6F]).write(to: binary)
        let text = try write("t.sh", String(repeating: "foo\n", count: 50))
        let found = try ProjectSearch.search(SearchOptions(query: "foo"), in: [binary, directory.appendingPathComponent("gone.sh"), text], limit: 10)
        XCTAssertEqual(found.count, 10)
        XCTAssertTrue(found.allSatisfy { $0.path == text.path })
    }

    func testEmojiColumnsAreUTF16() throws {
        let file = try write("e.sh", "\u{1F600} foo\n")
        XCTAssertEqual(try ProjectSearch.search(SearchOptions(query: "foo"), in: [file]).first?.column, 4)
    }

    // MARK: - Files to search

    func testScriptsAndTheirHelpersAreSearchedOnceEach() throws {
        let helper = try write(".lib.sh", "helper() { :; }\n")
        let one = try write("one.sh", "#!/bin/zsh\nsource \"${0:A:h}/.lib.sh\"\n")
        let two = try write("two.sh", "#!/bin/zsh\nsource \"${0:A:h}/.lib.sh\"\n")
        let scripts = [one, two].map { Script(url: $0, metadata: .empty, shebang: "/bin/zsh", group: nil, isExecutable: true) }
        let files = ProjectSearch.files(for: scripts)
        XCTAssertEqual(Set(files.map(\.lastPathComponent)), ["one.sh", "two.sh", ".lib.sh"])
        XCTAssertEqual(files.filter { $0.lastPathComponent == helper.lastPathComponent }.count, 1)
        XCTAssertEqual(ProjectSearch.files(for: scripts, includingHelpers: false).count, 2)
    }

    // MARK: - Replacing

    func testReplaceChangesEveryMatchAndKeepsTheRest() throws {
        let file = try write("a.sh", "old one\nkeep\nold two old\n")
        let options = SearchOptions(query: "old")
        let matches = try ProjectSearch.search(options, in: [file])
        let report = try ProjectSearch.replace(options, with: "new", matches: matches)
        XCTAssertEqual(report.replacements, 3)
        XCTAssertEqual(report.filesChanged, 1)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "new one\nkeep\nnew two new\n")
    }

    func testReplaceOnlyTheChosenLines() throws {
        let file = try write("a.sh", "x\nx\nx\n")
        let options = SearchOptions(query: "x")
        let matches = try ProjectSearch.search(options, in: [file])
        try ProjectSearch.replace(options, with: "y", matches: matches, only: [matches[1].id])
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "x\ny\nx\n")
    }

    func testReplacementTextIsLiteralUnlessRegex() throws {
        let file = try write("a.sh", "price 5\n")
        let literal = SearchOptions(query: "5")
        try ProjectSearch.replace(literal, with: "$1 \\n", matches: ProjectSearch.search(literal, in: [file]))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "price $1 \\n\n", "a $ or backslash is just text")

        let regex = SearchOptions(query: "(price) ", isRegex: true)
        try ProjectSearch.replace(regex, with: "[$1] ", matches: ProjectSearch.search(regex, in: [file]))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "[price] $1 \\n\n", "with regex, $1 is the group")
    }

    func testALineThatChangedSinceSearchingIsSkippedNotClobbered() throws {
        let file = try write("a.sh", "old\n")
        let options = SearchOptions(query: "old")
        let matches = try ProjectSearch.search(options, in: [file])
        try "someone edited this old line\n".write(to: file, atomically: true, encoding: .utf8)
        let report = try ProjectSearch.replace(options, with: "new", matches: matches)
        XCTAssertEqual(report.replacements, 0)
        XCTAssertEqual(report.skipped.count, 1)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "someone edited this old line\n")
    }

    func testAReplaceIsRecordedInHistoryBeforeAndAfter() throws {
        let file = try write("a.sh", "old\n")
        let history = VersionStore(root: directory.appendingPathComponent("history"))
        let options = SearchOptions(query: "old")
        try ProjectSearch.replace(options, with: "new", matches: ProjectSearch.search(options, in: [file]), history: history)
        let versions = history.versions(for: file.path)
        XCTAssertEqual(try versions.map(history.contents(of:)), ["new\n", "old\n"], "the old text can be restored")
    }

    func testReplaceAcrossFiles() throws {
        let one = try write("one.sh", "foo\n"), two = try write("two.sh", "foo foo\n")
        let options = SearchOptions(query: "foo")
        let report = try ProjectSearch.replace(options, with: "bar", matches: ProjectSearch.search(options, in: [one, two]))
        XCTAssertEqual(report.filesChanged, 2)
        XCTAssertEqual(report.replacements, 3)
    }
}

final class HelperIndexTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("srb-helpers-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    @discardableResult
    private func write(_ name: String, _ text: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func testSourceFormsFoundInRealScripts() throws {
        try write(".ui.sh", "")
        try write("../shared-\(directory.lastPathComponent).sh", "")
        let script = directory.appendingPathComponent("run.sh")
        let text = """
        source "${0:A:h}/.ui.sh"
        . "$(dirname "$0")/.ui.sh"
        source ./.ui.sh
        source "${0:A:h}/../shared-\(directory.lastPathComponent).sh"
        [[ -f x ]] && source "${0:A:h}/.ui.sh"
        source "${0:A:h}/missing.sh"
        source "$SOMETHING_ELSE/x.sh"
        echo "source not-a-command"
        """
        let found = HelperIndex.sourcedFiles(in: text, scriptURL: script)
        XCTAssertEqual(found.map(\.lastPathComponent), [".ui.sh", ".ui.sh", ".ui.sh", "shared-\(directory.lastPathComponent).sh", ".ui.sh"])
    }

    func testHomeFormsAreExpanded() throws {
        let home = directory.path
        try write("lib/x.sh", "")
        let script = directory.appendingPathComponent("run.sh")
        XCTAssertEqual(HelperIndex.sourcedFiles(in: "source ~/lib/x.sh", scriptURL: script, home: home).count, 1)
        XCTAssertEqual(HelperIndex.sourcedFiles(in: "source \"$HOME/lib/x.sh\"", scriptURL: script, home: home).count, 1)
        XCTAssertEqual(HelperIndex.sourcedFiles(in: "source '${HOME}/lib/x.sh'", scriptURL: script, home: home).count, 1)
    }

    func testFunctionDefinitionForms() {
        let text = """
        plain() { echo; }
          indented() {
        function keyword { :; }
        function both() {
        not_a_function=1
        # commented() {
        call_it
        with-dash() { :; }
        ns::name() { :; }
        """
        let names = HelperIndex.functions(in: text, path: "/x").map(\.name)
        XCTAssertEqual(names, ["plain", "indented", "keyword", "both", "with-dash", "ns::name"])
        XCTAssertEqual(HelperIndex.functions(in: text, path: "/x").map(\.line), [1, 2, 3, 4, 8, 9])
    }

    func testTheIndexIncludesHelpersAndTheScriptWinsOnAClash() throws {
        try write(".ui.sh", "header() { :; }\nbadge() { :; }\nshared() { :; }\n")
        let text = "source \"${0:A:h}/.ui.sh\"\nshared() { echo mine; }\nmain() { header; }\n"
        let script = try write("run.sh", text)
        let index = HelperIndex.index(forScriptAt: script, text: text)
        XCTAssertEqual(Set(index.keys), ["header", "badge", "shared", "main"])
        XCTAssertEqual(index["header"]?.path, directory.appendingPathComponent(".ui.sh").path)
        XCTAssertEqual(index["header"]?.line, 1)
        XCTAssertEqual(index["shared"]?.path, script.path, "the script's own definition wins")
    }

    func testNestedHelpersAreFollowedButCyclesAreNot() throws {
        try write("a.sh", "source \"${0:A:h}/b.sh\"\nfrom_a() { :; }\n")
        try write("b.sh", "source \"${0:A:h}/a.sh\"\nfrom_b() { :; }\n")
        let text = "source \"${0:A:h}/a.sh\"\n"
        let index = HelperIndex.index(forScriptAt: directory.appendingPathComponent("run.sh"), text: text)
        XCTAssertEqual(Set(index.keys), ["from_a", "from_b"])
    }

    func testTheWordUnderACaret() {
        let text = "echo header_line; badge-x ns::fn"
        XCTAssertEqual(HelperIndex.word(at: 8, in: text), "header_line")
        XCTAssertEqual(HelperIndex.word(at: 5, in: text), "header_line", "at the very start of the word")
        XCTAssertEqual(HelperIndex.word(at: 16, in: text), "header_line", "right after it")
        XCTAssertEqual(HelperIndex.word(at: 20, in: text), "badge-x")
        XCTAssertEqual(HelperIndex.word(at: 30, in: text), "ns::fn")
        XCTAssertNil(HelperIndex.word(at: 4, in: "a    b"))
        XCTAssertNil(HelperIndex.word(at: 99, in: text))
        XCTAssertEqual(HelperIndex.word(at: 0, in: "x"), "x")
    }

    func testUsagesExcludeTheDefinitionItself() throws {
        let helper = try write(".ui.sh", "badge() { :; }\n")
        let one = try write("one.sh", "badge 1\necho notbadge\nbadge 2\n")
        let definition = HelperFunction(name: "badge", path: helper.path, line: 1)
        let usages = HelperIndex.usages(of: "badge", in: [helper, one], definition: definition)
        XCTAssertEqual(usages.map(\.line), [1, 3], "whole words only, and not the definition")
        XCTAssertEqual(HelperIndex.usages(of: "badge", in: [helper, one]).count, 3)
    }
}

final class ScriptHeaderTests: XCTestCase {
    private let sample = """
    #!/bin/zsh
    # @name: Daily Standup
    # @description: What I did
    # @arg mode: today|week = today
    # @arg verbose: flag
    # @confirm: Sure?
    # Some other note
    set -e

    echo hi
    """

    func testParsingReadsEveryField() {
        let header = ScriptHeader.parse(sample)
        XCTAssertEqual(header.name, "Daily Standup")
        XCTAssertEqual(header.description, "What I did")
        XCTAssertEqual(header.arguments, ["mode: today|week = today", "verbose: flag"])
        XCTAssertEqual(header.confirm, "Sure?")
    }

    func testParsingOnlyLooksAtTheHeader() {
        XCTAssertEqual(ScriptHeader.parse("#!/bin/zsh\necho hi\n# @name: late").name, "")
        XCTAssertEqual(ScriptHeader.parse("# @name: First\n# @name: Second").name, "First")
        XCTAssertEqual(ScriptHeader.parse(""), ScriptHeader())
        XCTAssertEqual(ScriptHeader.parse("// @name: JS\n// @arg x: number").arguments, ["x: number"])
    }

    func testApplyingReplacesOnlyTheDirectiveLines() {
        var header = ScriptHeader.parse(sample)
        header.name = "Standup"
        header.arguments = ["mode: today|week = week"]
        header.confirm = ""
        let result = header.applying(to: sample)
        XCTAssertEqual(result, """
        #!/bin/zsh
        # @name: Standup
        # @description: What I did
        # @arg mode: today|week = week
        # Some other note
        set -e

        echo hi
        """)
    }

    func testApplyingToAFileWithoutAHeaderAddsOneAfterTheShebang() {
        let header = ScriptHeader(name: "New", description: "d", arguments: ["a: text"], confirm: "ok?")
        XCTAssertEqual(header.applying(to: "#!/bin/zsh\necho hi"), "#!/bin/zsh\n# @name: New\n# @description: d\n# @arg a: text\n# @confirm: ok?\necho hi")
        XCTAssertEqual(header.applying(to: "echo hi"), "# @name: New\n# @description: d\n# @arg a: text\n# @confirm: ok?\necho hi", "no shebang: the top")
        XCTAssertEqual(ScriptHeader().applying(to: "#!/bin/zsh\necho hi"), "#!/bin/zsh\necho hi", "an empty header adds nothing")
    }

    func testEmptyFieldsAreOmittedAndMarkersFollowTheLanguage() {
        XCTAssertEqual(ScriptHeader(name: "X").applying(to: "console.log(1)", commentMarker: "//"), "// @name: X\nconsole.log(1)")
        XCTAssertEqual(ScriptHeader(name: "X", arguments: ["", "a: text"]).applying(to: "").contains("@arg a: text"), true)
    }

    func testRoundTripNeverChangesTheMeaningOrTheCode() {
        let texts = [
            sample, "#!/bin/zsh\n# @name: A\n\ncode\n# @name: not header\n", "# @arg x: a|b\n# @arg y: flag\nbody",
            "#!/bin/bash\n\n\n# @description: late\n\nbody",
        ]
        for text in texts {
            let header = ScriptHeader.parse(text)
            let rewritten = header.applying(to: text)
            XCTAssertEqual(ScriptHeader.parse(rewritten), header, text)
            XCTAssertEqual(header.applying(to: rewritten), rewritten, "applying twice is the same as once")
            let codeBefore = text.components(separatedBy: "\n").drop { $0.hasPrefix("#") || $0.isEmpty }
            let codeAfter = rewritten.components(separatedBy: "\n").drop { $0.hasPrefix("#") || $0.isEmpty }
            XCTAssertEqual(Array(codeAfter), Array(codeBefore), "the code is untouched")
        }
    }
}

final class ExternalEditorTests: XCTestCase {
    private let tools = ["code": "/usr/local/bin/code", "cursor": "/usr/local/bin/cursor", "zed": "/usr/local/bin/zed", "xed": "/usr/bin/xed"]

    private func command(_ editor: ExternalEditor, line: Int? = nil, installed: [String: String]? = nil) -> [String] {
        editor.command(path: "/s/a b.sh", line: line, findTool: { (installed ?? tools)[$0] })
    }

    func testCommandLineToolsJumpToTheLine() {
        XCTAssertEqual(command(.vscode, line: 12), ["/usr/local/bin/code", "--goto", "/s/a b.sh:12"])
        XCTAssertEqual(command(.cursor, line: 3), ["/usr/local/bin/cursor", "--goto", "/s/a b.sh:3"])
        XCTAssertEqual(command(.zed, line: 7), ["/usr/local/bin/zed", "/s/a b.sh:7"])
        XCTAssertEqual(command(.xcode, line: 9), ["/usr/bin/xed", "--line", "9", "/s/a b.sh"])
    }

    func testNoLineMeansJustTheFile() {
        XCTAssertEqual(command(.vscode), ["/usr/local/bin/code", "--goto", "/s/a b.sh"])
        XCTAssertEqual(command(.xcode), ["/usr/bin/open", "-b", "com.apple.dt.Xcode", "/s/a b.sh"], "xed needs a line, so the app opens it")
    }

    func testWithoutTheToolTheAppIsAskedToOpenTheFile() {
        XCTAssertEqual(command(.vscode, line: 5, installed: [:]), ["/usr/bin/open", "-b", "com.microsoft.VSCode", "/s/a b.sh"])
        XCTAssertEqual(command(.zed, installed: [:]), ["/usr/bin/open", "-b", "dev.zed.Zed", "/s/a b.sh"])
    }

    func testTheSystemChoiceUsesOpen() {
        XCTAssertEqual(command(.system, line: 4), ["/usr/bin/open", "/s/a b.sh"])
        XCTAssertNil(ExternalEditor.system.bundleIdentifier)
    }

    func testEveryEditorHasANameAndSurvivesSaving() throws {
        for editor in ExternalEditor.allCases {
            XCTAssertFalse(editor.displayName.isEmpty)
            XCTAssertEqual(try JSONDecoder().decode(ExternalEditor.self, from: JSONEncoder().encode(editor)), editor)
        }
    }

    func testChangePolicy() {
        let loaded = Date(timeIntervalSince1970: 1000)
        let later = loaded.addingTimeInterval(5)
        XCTAssertEqual(ExternalChangePolicy.decide(diskModifiedAt: loaded, loadedAt: loaded, hasUnsavedEdits: false), .nothing)
        XCTAssertEqual(ExternalChangePolicy.decide(diskModifiedAt: later, loadedAt: loaded, hasUnsavedEdits: false), .reload)
        XCTAssertEqual(ExternalChangePolicy.decide(diskModifiedAt: later, loadedAt: loaded, hasUnsavedEdits: true), .conflict)
        XCTAssertEqual(ExternalChangePolicy.decide(diskModifiedAt: loaded, loadedAt: later, hasUnsavedEdits: true), .nothing)
        XCTAssertEqual(ExternalChangePolicy.decide(diskModifiedAt: nil, loadedAt: loaded, hasUnsavedEdits: true), .nothing)
        XCTAssertEqual(ExternalChangePolicy.decide(diskModifiedAt: later, loadedAt: nil, hasUnsavedEdits: false), .nothing)
    }
}

final class MinimapTests: XCTestCase {
    func testBlocksCoverTheNonBlankStretchesColoured() {
        let document = HighlightedDocument(text: "if x; then # note\n\n  echo \"hi\"", language: .zsh)
        let blocks = MinimapModel.blocks(for: document)
        XCTAssertEqual(blocks.count, 3)
        XCTAssertEqual(blocks[0], [
            MinimapBlock(startColumn: 0, length: 2, kind: .keyword), MinimapBlock(startColumn: 3, length: 2, kind: nil),
            MinimapBlock(startColumn: 6, length: 4, kind: .keyword), MinimapBlock(startColumn: 11, length: 1, kind: .comment),
            MinimapBlock(startColumn: 13, length: 4, kind: .comment),
        ])
        XCTAssertEqual(blocks[1], [], "a blank line draws nothing")
        XCTAssertEqual(blocks[2].first, MinimapBlock(startColumn: 2, length: 4, kind: .keyword))
    }

    func testLongLinesAreCutOff() {
        let blocks = MinimapModel.blocks(for: HighlightedDocument(text: String(repeating: "x", count: 500), language: .zsh), columns: 100)
        XCTAssertEqual(blocks[0], [MinimapBlock(startColumn: 0, length: 100, kind: nil)])
    }

    /// The crash from Dec 2 2026: a token that starts past the cut-off made a backwards range.
    func testATokenStartingPastTheCutOffIsLeftOutNotACrash() {
        let line = String(repeating: "x", count: 110) + " echo \"far away\" # and a comment"
        let blocks = MinimapModel.blocks(for: HighlightedDocument(text: line, language: .zsh), columns: 100)
        XCTAssertEqual(blocks[0], [MinimapBlock(startColumn: 0, length: 100, kind: nil)])
    }

    func testATokenCrossingTheCutOffIsDrawnUpToIt() {
        let line = String(repeating: "x", count: 95) + " \"a_long_string\""
        let blocks = MinimapModel.blocks(for: HighlightedDocument(text: line, language: .zsh), columns: 100)
        XCTAssertEqual(blocks[0].last, MinimapBlock(startColumn: 96, length: 4, kind: .string))
    }

    /// Every built-in, in every language, at every width from nothing up: whatever the tokenizer says, never a crash.
    func testRealScriptsAtAnyWidthNeverCrash() {
        for tool in Toolbox.scripts {
            for language in SyntaxChecker.Language.allCases {
                let document = HighlightedDocument(text: tool.contents, language: language)
                for columns in [0, 1, 7, 40, 120] {
                    let blocks = MinimapModel.blocks(for: document, columns: columns)
                    XCTAssertTrue(blocks.joined().allSatisfy { $0.startColumn + $0.length <= columns }, "\(tool.filename) \(language)")
                }
            }
        }
    }
}

final class TraceTests: XCTestCase {
    private func script(_ name: String, shebang: String?) -> Script {
        Script(url: URL(fileURLWithPath: "/s/\(name)"), metadata: .empty, shebang: shebang, group: nil, isExecutable: true)
    }

    func testOnlyShellScriptsCanBeTraced() {
        XCTAssertTrue(ScriptLauncher.canTrace(script("a.sh", shebang: "/bin/zsh")))
        XCTAssertTrue(ScriptLauncher.canTrace(script("b.sh", shebang: "/usr/bin/env bash")))
        XCTAssertTrue(ScriptLauncher.canTrace(script("c", shebang: "/bin/sh")))
        XCTAssertTrue(ScriptLauncher.canTrace(script("d.zsh", shebang: nil)))
        XCTAssertFalse(ScriptLauncher.canTrace(script("e.py", shebang: "/usr/bin/env python3")))
        XCTAssertFalse(ScriptLauncher.canTrace(script("f.js", shebang: nil)))
    }

    func testTheTraceCommandAddsDashXAndKeepsTheArguments() {
        XCTAssertEqual(ShellCommand.traceCommand(for: script("a b.sh", shebang: "/bin/zsh"), arguments: "week 'x y'"), "/bin/zsh -x '/s/a b.sh' week 'x y'")
        XCTAssertEqual(ShellCommand.traceCommand(for: script("b.sh", shebang: "/usr/bin/env bash"), arguments: ""), "/usr/bin/env bash -x '/s/b.sh'")
        XCTAssertNil(ShellCommand.traceCommand(for: script("e.py", shebang: "/usr/bin/env python3"), arguments: ""))
    }

    @MainActor
    func testATracedRunShowsEachCommandBeforeItRuns() throws {
        let fixture = try ScriptFixture()
        let script = try fixture.makeScript("t.sh", "#!/bin/zsh\nname=world\necho \"hello $name\"\n")
        let plain = try runToCompletion(script, arguments: "")
        XCTAssertEqual(plain.output.trimmingCharacters(in: .whitespacesAndNewlines), "hello world")

        let process = try ScriptLauncher.process(for: script, arguments: "", trace: true)
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        XCTAssertTrue(output.contains("+") && output.contains("echo"), output)
        XCTAssertTrue(output.contains("hello world"), output)
        XCTAssertGreaterThan(output.count, plain.output.count, "the trace adds lines")
    }
}
