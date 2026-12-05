@testable import ScriptRunnerBarCore
import XCTest

final class ToolboxTests: XCTestCase {
    /// One category was split over several sections because the catalogs were concatenated in the order they were written.
    func testEachCategoryIsOneUnbrokenRunSoItMakesOneSection() {
        var runs: [ToolboxCategory] = []
        for tool in Toolbox.scripts where runs.last != tool.category { runs.append(tool.category) }
        XCTAssertEqual(runs, ToolboxCategory.allCases.filter { !Toolbox.scripts(in: $0).isEmpty })
    }

    func testTheListShowsOneSectionPerCategoryWhenEveryBuiltInIsShown() throws {
        let cache = try ScriptFixture()
        let scripts = Toolbox.runnableScripts(showing: Set(Toolbox.scripts.map(\.id)), cachedIn: cache.directory)
        let sections = ScriptSection.sections(of: scripts)
        XCTAssertEqual(sections.compactMap(\.toolboxCategory), ToolboxCategory.allCases)
        XCTAssertEqual(sections.map(\.scripts.count).reduce(0, +), Toolbox.scripts.count, "nothing lost or doubled")
    }

    /// What's new and the run cache both go by filename, so one may appear in only one category.
    func testFilenamesAreUniqueAcrossCategories() {
        let filenames = Toolbox.scripts.map(\.filename)
        let duplicates = Dictionary(grouping: filenames, by: { $0 }).filter { $1.count > 1 }.keys.sorted()
        XCTAssertTrue(duplicates.isEmpty, "in more than one category: \(duplicates)")
    }

    // MARK: - Catalog

    func testEveryCategoryHasScripts() {
        for category in ToolboxCategory.allCases {
            XCTAssertFalse(Toolbox.scripts(in: category).isEmpty, "\(category) is empty")
        }
    }

    func testIdsAreUnique() {
        let ids = Toolbox.scripts.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    /// Two rows with one name are indistinguishable in a list of a hundred.
    func testNamesAreUnique() {
        let names = Toolbox.scripts.map(\.name)
        let duplicates = Dictionary(grouping: names, by: { $0 }).filter { $1.count > 1 }.keys.sorted()
        XCTAssertTrue(duplicates.isEmpty, "duplicate names: \(duplicates)")
    }

    /// A snippet that failed to interpolate would ship as literal text.
    func testSharedSnippetsAreFullyExpanded() {
        for script in Toolbox.scripts {
            XCTAssertFalse(script.contents.contains("ToolboxSnippets"), "\(script.filename) has an unexpanded snippet")
            XCTAssertFalse(script.contents.contains("\\#("), "\(script.filename) has an unexpanded interpolation")
        }
    }

    func testEveryScriptDeclaresAShebangNameAndDescription() {
        for script in Toolbox.scripts {
            XCTAssertNotNil(ScriptMetadataParser.shebang(in: script.contents), "\(script.filename) has no shebang")
            XCTAssertNotEqual(script.name, script.filename, "\(script.filename) has no @name")
            XCTAssertNotNil(script.summary, "\(script.filename) has no @description")
        }
    }

    /// Raw-string indentation must be stripped, or the shebang isn't on column 0.
    func testContentsStartAtTheShebang() {
        for script in Toolbox.scripts {
            XCTAssertTrue(script.contents.hasPrefix("#!"), "\(script.filename) doesn't start with #!")
        }
    }

    func testExtensionMatchesTheInterpreter() {
        for script in Toolbox.scripts {
            let shebang = ScriptMetadataParser.shebang(in: script.contents) ?? ""
            let expected = shebang.hasSuffix("python3") ? "py" : "sh"
            XCTAssertEqual((script.filename as NSString).pathExtension, expected, script.filename)
        }
    }

    /// Catches typos in the embedded scripts without running them (many have
    /// side effects: the clipboard, Finder, Docker).
    func testEveryScriptIsSyntacticallyValid() throws {
        let fixture = try ScriptFixture()
        for script in Toolbox.scripts {
            let url = try fixture.makeFile(script.filename, contents: script.contents)
            let isPython = script.filename.hasSuffix(".py")
            let checker = isPython
                ? ["/usr/bin/env", "python3", "-c", "import ast, sys; ast.parse(open(sys.argv[1]).read())", url.path]
                : ["/bin/zsh", "-n", url.path]
            let (status, output) = try run(checker)
            if isPython, status != 0, output.contains("xcode-select") { throw XCTSkip("python3 isn't installed") }
            XCTAssertEqual(status, 0, "\(script.filename): \(output)")
        }
    }

    // MARK: - Built-ins as scripts

    /// The python3 every Mac with the command line tools has is 3.9, where an
    /// annotation like `str | None` crashes unless annotations are deferred.
    func testPythonScriptsAvoidSyntaxOlderPythonsRejectAtRunTime() throws {
        let checker = """
        import ast, sys
        source = open(sys.argv[1]).read()
        tree = ast.parse(source)
        deferred = any(isinstance(n, ast.ImportFrom) and n.module == "__future__"
                       and any(a.name == "annotations" for a in n.names) for n in ast.walk(tree))
        def has_union(node):
            return node is not None and any(isinstance(n, ast.BinOp) and isinstance(n.op, ast.BitOr) for n in ast.walk(node))
        for node in ast.walk(tree):
            if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
                notes = [node.returns] + [a.annotation for a in node.args.args + node.args.kwonlyargs]
            elif isinstance(node, ast.AnnAssign):
                notes = [node.annotation]
            else:
                continue
            if not deferred and any(has_union(n) for n in notes):
                print("line", node.lineno, "uses X | Y in an annotation without 'from __future__ import annotations'")
                sys.exit(1)
        """
        let fixture = try ScriptFixture()
        for script in Toolbox.scripts where script.filename.hasSuffix(".py") {
            let url = try fixture.makeFile(script.filename, contents: script.contents)
            let (status, output) = try run(["/usr/bin/python3", "-c", checker, url.path])
            if status != 0, output.contains("xcode-select") { throw XCTSkip("python3 isn't installed") }
            XCTAssertEqual(status, 0, "\(script.filename): \(output)")
        }
    }

    func testEveryBuiltInSharesTheSameLook() {
        for script in Toolbox.scripts {
            let title = script.filename.hasSuffix(".py") ? "header(\"\(script.name)\")" : "header \"\(script.name)\""
            XCTAssertTrue(script.contents.contains(title), "\(script.filename) should open with \(title)")
            for privateColour in ["print -P", "%F{", "\\033["] {
                XCTAssertFalse(script.contents.contains(privateColour), "\(script.filename) uses \(privateColour); use the shared helpers")
            }
        }
    }

    /// The only `rm` allowed removes a script's own temp files and Clipboard History's own data.
    func testNoBuiltInDeletesAnythingOfTheUsers() {
        let banned = ["--delete", "@confirm", "branch -D", "branch -d ", "system prune", "simctl delete",
                      "simctl erase", "empty trash", "brew cleanup", "brew autoremove", "brew upgrade", "sudo "]
        let ownFiles = ["$probes", "$log", "$du_dir", "$target", "$payload", "$PLIST", "$DATA", "$reply"]
        for script in Toolbox.scripts {
            for word in banned where script.contents.contains(word) {
                let usedAsAdvice = script.contents.components(separatedBy: "\n").filter { $0.contains(word) }
                    .allSatisfy { $0.contains("footer") || $0.contains("# @") }
                XCTAssertTrue(usedAsAdvice, "\(script.filename) uses \"\(word)\"")
            }
            for line in script.contents.components(separatedBy: "\n") where line.contains("rm -") {
                XCTAssertTrue(ownFiles.contains { line.contains($0) }, "\(script.filename) removes something it doesn't own: \(line)")
            }
        }
    }

    func testXcodeToolChecksSitOnExactlyTheScriptsThatUseThem() {
        let usage = ["simctl": "xcrun simctl", "xcodebuild": "xcodebuild -"]
        for script in Toolbox.scripts {
            for (tool, call) in usage {
                let checks = script.contents.contains("need_dev_tool \(tool)")
                let looks = script.contents.contains("xcrun --find \(tool)")
                let uses = script.contents.contains(call)
                if checks { XCTAssertTrue(uses, "\(script.filename) checks for \(tool) but never uses it") }
                if uses, tool == "simctl" { XCTAssertTrue(checks || looks, "\(script.filename) uses simctl without checking it exists") }
            }
        }
    }

    // MARK: - One structure for all of them

    /// The comment block after the shebang: `@name`, `@description`, then only typed `@arg` lines, then a blank line.
    private func headerLines(of script: ToolboxScript) -> [Substring] {
        let lines = script.contents.split(separator: "\n", omittingEmptySubsequences: false).dropFirst()
        return Array(lines.prefix { $0.hasPrefix("# @") })
    }

    func testEveryHeaderIsNameThenDescriptionThenTypedArguments() {
        for script in Toolbox.scripts {
            let header = headerLines(of: script)
            XCTAssertTrue(header.first?.hasPrefix("# @name: ") == true, "\(script.filename): the first header line is @name")
            XCTAssertTrue(header.dropFirst().first?.hasPrefix("# @description: ") == true, "\(script.filename): then @description")
            for line in header.dropFirst(2) {
                XCTAssertTrue(line.hasPrefix("# @arg "), "\(script.filename): only @arg lines follow, not '\(line)'")
            }
            let lines = script.contents.split(separator: "\n", omittingEmptySubsequences: false)
            XCTAssertTrue(lines[header.count + 1].isEmpty, "\(script.filename): a blank line ends the header")
            XCTAssertFalse(script.contents.contains("# @args:"), "\(script.filename) still uses the untyped @args hint")
        }
    }

    /// A line that doesn't parse would silently fall back to a plain text box.
    func testEveryArgumentLineParsesAndExplainsItself() {
        for script in Toolbox.scripts {
            let declared = headerLines(of: script).filter { $0.hasPrefix("# @arg ") }
            XCTAssertEqual(script.metadata.arguments.count, declared.count, "\(script.filename): an @arg line doesn't parse")
            for spec in script.metadata.arguments {
                XCTAssertFalse(spec.description?.isEmpty ?? true, "\(script.filename): '\(spec.name)' has no description after --")
            }
            let names = script.metadata.arguments.map(\.name)
            XCTAssertEqual(Set(names).count, names.count, "\(script.filename): an argument is named twice")
        }
    }

    /// Optional arguments can't come before required ones, or the form would pass them in the wrong place.
    func testRequiredArgumentsComeBeforeOptionalOnes() {
        for script in Toolbox.scripts {
            let positional = script.metadata.arguments.filter { $0.kind != .flag }
            let firstOptional = positional.firstIndex { !$0.isRequired }
            if let firstOptional {
                XCTAssertTrue(positional[firstOptional...].allSatisfy { !$0.isRequired }, "\(script.filename): a required argument follows an optional one")
            }
        }
    }

    func testEveryDescriptionIsOneTidySentenceFragment() {
        for script in Toolbox.scripts {
            let text = script.summary ?? ""
            XCTAssertTrue(text.first?.isUppercase == true, "\(script.filename): starts with a capital")
            XCTAssertFalse(text.hasSuffix("."), "\(script.filename): no closing full stop")
            XCTAssertLessThanOrEqual(text.count, 220, "\(script.filename): too long for the list row")
            XCTAssertFalse(text.contains("No arguments"), "\(script.filename): the form shows that; don't say it")
        }
    }

    func testEveryScriptEndsWithAFooterAndANewline() {
        for script in Toolbox.scripts {
            XCTAssertTrue(script.contents.contains(script.filename.hasSuffix(".py") ? "footer(" : "footer "), "\(script.filename) never closes with the shared footer")
            XCTAssertTrue(script.contents.hasSuffix("\n"), "\(script.filename) doesn't end with a newline")
            XCTAssertFalse(script.contents.hasSuffix("\n\n"), "\(script.filename) ends with a blank line")
        }
    }

    func testBuiltInsTakeTheirIdentityFromTheCatalog() throws {
        let cache = try ScriptFixture()
        let tool = try XCTUnwrap(Toolbox.scripts(in: .network).first { $0.filename == "kill-port.sh" })

        let script = Script(builtIn: tool, cachedIn: cache.directory)

        XCTAssertEqual(script.id, "builtin:Network/kill-port.sh", "can't collide with a file path")
        XCTAssertEqual(script.displayName, "Kill Port")
        XCTAssertEqual(script.argumentSpecs.map(\.name), ["ports"])
        XCTAssertTrue(script.isBuiltIn)
        XCTAssertTrue(script.isExecutable)
        XCTAssertEqual(script.workingDirectory, FileManager.default.homeDirectoryForCurrentUser)
        XCTAssertTrue(script.url.path.hasPrefix(cache.directory.path), "only ever written to the cache")
        XCTAssertTrue(script.matches(filter: "network"), "the category is searchable")
    }

    func testSearchMatchesEveryWordAcrossNameDescriptionAndCategory() {
        XCTAssertEqual(Toolbox.scripts(matching: "").count, Toolbox.scripts.count, "no query shows everything")
        XCTAssertEqual(Toolbox.scripts(matching: "   ").count, Toolbox.scripts.count)
        XCTAssertTrue(Toolbox.scripts(matching: "KILL port").contains { $0.filename == "kill-port.sh" }, "any case, any order")
        XCTAssertTrue(Toolbox.scripts(matching: "git branch").allSatisfy { $0.category == .git || $0.matches("branch") })
        XCTAssertTrue(Toolbox.scripts(matching: "zzzz-no-such-tool").isEmpty)
        XCTAssertTrue(Toolbox.scripts(matching: "Xcode").contains { $0.category == .xcode }, "category names count too")
    }

    func testRunnableScriptsAreOnlyTheChosenOnes() {
        let chosen: Set<ToolboxScript.ID> = ["Git/git-dashboard.sh", "Text/uuid.sh"]
        let unused = URL(fileURLWithPath: "/tmp/unused")

        let scripts = Toolbox.runnableScripts(showing: chosen, cachedIn: unused)

        XCTAssertEqual(Set(scripts.compactMap { $0.builtIn?.id }), chosen)
        XCTAssertTrue(Toolbox.runnableScripts(showing: [], cachedIn: unused).isEmpty, "none chosen, none listed")
    }

    func testNothingIsWrittenUntilARunIsPrepared() throws {
        let cache = try ScriptFixture()
        let scripts = Toolbox.runnableScripts(showing: Set(Toolbox.scripts.map(\.id)), cachedIn: cache.directory)

        XCTAssertFalse(scripts.contains { FileManager.default.fileExists(atPath: $0.url.path) })
    }

    func testPrepareToRunWritesAFreshPrivateCopyEveryTime() throws {
        let cache = try ScriptFixture()
        let tool = try XCTUnwrap(Toolbox.scripts.first)
        let script = Script(builtIn: tool, cachedIn: cache.directory)

        try script.prepareToRun()
        try "#!/bin/zsh\necho tampered".write(to: script.url, atomically: true, encoding: .utf8)
        try script.prepareToRun()

        XCTAssertEqual(try String(contentsOf: script.url, encoding: .utf8), tool.contents, "a stale copy is replaced")
        let mode = try FileManager.default.attributesOfItem(atPath: script.url.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o700, "executable, and private to the user")
    }

    // MARK: - Customising

    func testCopyPutsAnEditableCopyInTheScriptsFolder() throws {
        let folder = try ScriptFixture()
        let tool = try XCTUnwrap(Toolbox.scripts.first)

        let url = try Toolbox.copy(tool, to: folder.directory)

        XCTAssertEqual(url, folder.directory.appendingPathComponent(tool.filename))
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: url.path))
        let discovered = ScriptDiscovery.discoverScripts(in: folder.directory)
        XCTAssertEqual(discovered.map(\.displayName), [tool.name])
        XCTAssertFalse(discovered[0].isBuiltIn, "once copied, it's the user's own")
    }

    func testCopyingAgainMakesACopyRatherThanOverwriting() throws {
        let folder = try ScriptFixture()
        let tool = try XCTUnwrap(Toolbox.scripts.first)
        let existing = try folder.makeFile(tool.filename, contents: "#!/bin/zsh\necho mine")

        let url = try Toolbox.copy(tool, to: folder.directory)

        let name = existing.deletingPathExtension().lastPathComponent
        XCTAssertEqual(url.lastPathComponent, "\(name) copy.\(existing.pathExtension)")
        XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "#!/bin/zsh\necho mine")
    }

    func testDuplicateNamesCopiesAsFinderDoesAndKeepsThemRunnable() throws {
        let folder = try ScriptFixture()
        let original = try folder.makeScript("deploy.sh", "#!/bin/zsh\necho hi").url
        let noExtension = try folder.makeScript("tidy", "#!/bin/zsh\necho hi").url

        let first = try ScriptFile.duplicate(original)
        let second = try ScriptFile.duplicate(original)

        XCTAssertEqual(first.lastPathComponent, "deploy copy.sh")
        XCTAssertEqual(second.lastPathComponent, "deploy copy 2.sh")
        XCTAssertEqual(try ScriptFile.duplicate(noExtension).lastPathComponent, "tidy copy")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: second.path))
    }

    // MARK: - Helpers

    private func run(_ command: [String]) throws -> (Int32, String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: command[0])
        process.arguments = Array(command.dropFirst())
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = try String(decoding: pipe.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, output)
    }
}
