@testable import ScriptRunnerBarCore
import XCTest

final class SyntaxCheckerParsingTests: XCTestCase {
    func testZshParseErrorsGiveTheLine() {
        let issues = SyntaxChecker.parse("a.zsh:5: parse error near `\\n'\n", language: .zsh)
        XCTAssertEqual(issues, [SyntaxIssue(line: 5, message: "parse error near `\\n'")])
    }

    func testBashAndShGiveTheLine() {
        let output = "b.sh: line 5: syntax error: unexpected end of file\n"
        XCTAssertEqual(SyntaxChecker.parse(output, language: .bash).first?.line, 5)
        XCTAssertEqual(SyntaxChecker.parse(output, language: .sh).first?.message, "syntax error: unexpected end of file")
    }

    func testPythonGivesLineColumnAndMessage() {
        let issues = SyntaxChecker.parse("2:9: invalid syntax\n", language: .python)
        XCTAssertEqual(issues, [SyntaxIssue(line: 2, column: 9, message: "invalid syntax")])
    }

    func testPythonColumnZeroMeansUnknown() {
        XCTAssertNil(SyntaxChecker.parse("3:0: unexpected EOF", language: .python).first?.column)
    }

    func testNodeReadsTheLineTheCaretAndTheMessage() {
        let output = """
        /private/tmp/chk/d.js:1
        let a = ;
                ^

        SyntaxError: Unexpected token ';'
            at wrapSafe (node:internal/modules/cjs/loader:1900:18)

        """
        let issue = SyntaxChecker.parse(output, language: .javascript).first
        XCTAssertEqual(issue?.line, 1)
        XCTAssertEqual(issue?.column, 9)
        XCTAssertEqual(issue?.message, "Unexpected token ';'")
    }

    func testRubyUsesTheExplanationUnderTheSnippet() {
        let output = """
        ruby: e.rb:2: syntax errors found (SyntaxError)
          1 | puts "a"
        > 2 | if true
            | ^~ expected an `end` to close the conditional clause
            |        ^ unexpected end-of-input

        """
        let issue = SyntaxChecker.parse(output, language: .ruby).first
        XCTAssertEqual(issue?.line, 2)
        XCTAssertEqual(issue?.message, "expected an `end` to close the conditional clause")
    }

    func testTheOlderSystemRubyFormatIsReadToo() {
        let issue = SyntaxChecker.parse("/var/folders/x/T/e.rb:2: syntax error, unexpected end-of-input\n", language: .ruby).first
        XCTAssertEqual(issue?.line, 2)
        XCTAssertEqual(issue?.message, "syntax error, unexpected end-of-input")
    }

    func testPerlTakesTheFirstErrorAsTheCause() {
        let output = "syntax error at f.pl line 2, near \"1 {\"\nMissing right curly or square bracket at f.pl line 2, at end of line\nf.pl had compilation errors.\n"
        let issues = SyntaxChecker.parse(output, language: .perl)
        XCTAssertEqual(issues.count, 1)
        XCTAssertEqual(issues.first?.line, 2)
        XCTAssertTrue(issues.first?.message.contains("syntax error") == true)
    }

    func testAZeroExitMeansNoIssuesWhateverWasPrinted() {
        XCTAssertTrue(SyntaxChecker.parse("ruby: warning: 3:4: something\nSyntax OK\n", language: .ruby, status: 0).isEmpty)
        XCTAssertTrue(SyntaxChecker.parse("a.zsh:1: odd", language: .zsh, status: 0).isEmpty)
    }

    func testShellcheckLinesBecomeWarningsAndErrors() {
        let output = "a.sh:3:5: warning: Quote this to prevent word splitting. [SC2086]\na.sh:7:1: error: Couldn't parse this if. [SC1073]\nnoise\n"
        let issues = SyntaxChecker.parseShellcheck(output)
        XCTAssertEqual(issues.map(\.line), [3, 7])
        XCTAssertEqual(issues.map(\.severity), [.warning, .error])
        XCTAssertEqual(issues.first?.column, 5)
    }

    func testSwiftAndAppleScriptOutput() {
        let swift = "s.swift:3:1: error: expected ')' in expression list\n1 | let a = \n2 | print(a\n  |      `- note: to match this opening '('\n"
        XCTAssertEqual(SyntaxChecker.parse(swift, language: .swift), [SyntaxIssue(line: 3, column: 1, message: "expected ')' in expression list")])
        let script = "a.applescript:4: error: Expected end of line, etc. but found command name. (-2741)\n"
        XCTAssertEqual(SyntaxChecker.parse(script, language: .appleScript).first?.line, 4)
        XCTAssertEqual(SyntaxChecker.parse(script, language: .appleScript).first?.message, "Expected end of line, etc. but found command name. (-2741)")
    }

    func testUnrelatedOutputGivesNothing() {
        for language in SyntaxChecker.Language.allCases {
            XCTAssertTrue(SyntaxChecker.parse("hello\nworld\n", language: language).isEmpty, language.rawValue)
        }
    }

    // MARK: - Which language

    func testTheShebangDecidesFirst() {
        XCTAssertEqual(SyntaxChecker.language(shebang: "/bin/zsh", filename: "x.txt"), .zsh)
        XCTAssertEqual(SyntaxChecker.language(shebang: "/usr/bin/env python3", filename: "x"), .python)
        XCTAssertEqual(SyntaxChecker.language(shebang: "/usr/bin/env -S node --flag", filename: "x"), .javascript)
        XCTAssertEqual(SyntaxChecker.language(shebang: "/bin/bash", filename: "x.py"), .bash, "the shebang beats the extension")
    }

    func testTheExtensionIsTheFallback() {
        XCTAssertEqual(SyntaxChecker.language(shebang: nil, filename: "tool.py"), .python)
        XCTAssertEqual(SyntaxChecker.language(shebang: nil, filename: "run.RB"), .ruby)
        XCTAssertEqual(SyntaxChecker.language(shebang: "/usr/bin/awk", filename: "x.sh"), .sh, "an unknown interpreter falls back")
        XCTAssertEqual(SyntaxChecker.language(shebang: "/usr/bin/osascript", filename: "x"), .appleScript)
        XCTAssertNil(SyntaxChecker.language(shebang: nil, filename: "readme.md"))
        XCTAssertNil(SyntaxChecker.language(shebang: nil, filename: "noextension"))
    }
}

/// These run the real tools, and skip the ones that aren't installed.
final class SyntaxCheckerToolTests: XCTestCase {
    private func check(_ contents: String, _ filename: String) throws -> SyntaxReport {
        let report = SyntaxChecker.check(contents: contents, filename: filename)
        if !report.wasChecked, report.note?.contains("installed") == true { throw XCTSkip(report.note ?? "tool missing") }
        return report
    }

    func testAGoodScriptIsClean() throws {
        for (contents, name) in [("#!/bin/zsh\necho hi\n", "a.zsh"), ("#!/bin/bash\necho hi\n", "b.sh"), ("print(1)\n", "c.py")] {
            let report = try check(contents, name)
            XCTAssertTrue(report.isClean, "\(name): \(report)")
            XCTAssertTrue(report.issues.filter { $0.severity == .error }.isEmpty)
        }
    }

    func testZshAndBashReportTheEndOfFile() throws {
        let zsh = try check("#!/bin/zsh\necho ok\nif [[ 1 -eq 1 ]]; then\n  echo hi\n", "a.zsh")
        XCTAssertFalse(zsh.isClean)
        XCTAssertEqual(zsh.issues.first?.line, 5)
        let bash = try check("#!/bin/bash\nfor x in 1 2; do\n  echo $x\n", "b.sh")
        XCTAssertFalse(bash.isClean)
        XCTAssertNotNil(bash.issues.first { $0.severity == .error }?.line)
    }

    func testPythonPointsAtTheBrokenLine() throws {
        let report = try check("x = 1\nif x ==\n  print(x)\n", "c.py")
        XCTAssertFalse(report.isClean)
        XCTAssertEqual(report.issues.first?.line, 2)
    }

    func testNodeRubyAndPerl() throws {
        XCTAssertEqual(try check("let a = ;\n", "d.js").issues.first?.line, 1)
        XCTAssertEqual(try check("puts 'a'\nif true\n", "e.rb").issues.first?.line, 2)
        XCTAssertEqual(try check("print \"a\";\nif (1 {\n", "f.pl").issues.first?.line, 2)
    }

    func testSwiftAndAppleScriptAreChecked() throws {
        XCTAssertEqual(try check("let a = (\n", "s.swift").issues.first?.line, 2)
        XCTAssertTrue(try check("print(1)\n", "ok.swift").isClean)
        XCTAssertEqual(try check("on run\n  if true then\nend run\n", "a.applescript").issues.first?.line, 3)
    }

    func testTheShebangPicksTheTool() throws {
        let report = try check("#!/usr/bin/env python3\nx = (\n", "noextension")
        XCTAssertFalse(report.isClean)
    }

    func testCheckingNeverRunsTheScript() throws {
        let marker = NSTemporaryDirectory() + "srb-ran-\(UUID().uuidString)"
        let report = try check("#!/bin/zsh\ntouch '\(marker)'\n", "a.zsh")
        XCTAssertTrue(report.isClean)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker), "a syntax check must not execute the script")
    }

    func testAFileWithNoCheckerIsReportedAsNotChecked() {
        let report = SyntaxChecker.check(contents: "# notes", filename: "readme.md")
        XCTAssertFalse(report.wasChecked)
        XCTAssertFalse(report.isClean, "unchecked is not the same as clean")
        XCTAssertNotNil(report.note)
    }

    func testTheTemporaryFolderIsCleanedUp() throws {
        let fixture = try ScriptFixture()
        let report = SyntaxChecker.check(contents: "#!/bin/zsh\necho hi\n", filename: "a.zsh", scratch: fixture.directory)
        XCTAssertTrue(report.wasChecked, "the check must have used the scratch folder for this test to mean anything")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: fixture.directory.path), [])
    }
}
