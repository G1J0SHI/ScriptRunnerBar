@testable import ScriptRunnerBarCore
import XCTest

final class SyntaxTokenTests: XCTestCase {
    /// `kind:text` for every coloured stretch, so expectations read like the line they describe.
    private func lex(_ text: String, _ language: SyntaxChecker.Language = .zsh) -> [[String]] {
        let document = HighlightedDocument(text: text, language: language)
        return document.lines.indices.map { index in
            let units = Array(document.lines[index].utf16)
            return document.tokens(inLine: index).map { token in
                "\(token.kind):" + String(utf16CodeUnits: Array(units[token.start..<token.end]), count: token.length)
            }
        }
    }

    // MARK: - Shell

    func testShellBasics() {
        XCTAssertEqual(lex("if [[ -n $HOME ]]; then echo \"hi $USER\"; fi"), [[
            "keyword:if", "variable:$HOME", "keyword:then", "keyword:echo", "string:\"hi $USER\"", "keyword:fi",
        ]])
    }

    func testShellCommentsOnlyStartAtTheStartOfAWord() {
        XCTAssertEqual(lex("echo hi # trailing"), [["keyword:echo", "comment:# trailing"]])
        XCTAssertEqual(lex("echo a#b $#"), [["keyword:echo", "variable:$#"]], "a#b and $# are not comments")
        XCTAssertEqual(lex("  # indented"), [["comment:# indented"]])
    }

    func testShellVariablesInAllTheirForms() {
        XCTAssertEqual(lex("$a ${b:-x} $1 $@ $? $$ $(cmd)"), [["variable:$a", "variable:${b:-x}", "variable:$1", "variable:$@", "variable:$?", "variable:$$"]])
    }

    func testShellStringsSpanLines() {
        XCTAssertEqual(lex("echo 'one\ntwo'\necho done"), [["keyword:echo", "string:'one"], ["string:two'"], ["keyword:echo", "keyword:done"]])
        XCTAssertEqual(lex("x=\"a \\\" b\""), [["string:\"a \\\" b\""]], "an escaped quote does not end it")
        XCTAssertEqual(lex("echo 'a \\' b"), [["keyword:echo", "string:'a \\'"]], "single quotes have no escapes")
    }

    func testHereDocumentsAreStringsUntilTheirTag() {
        let lines = lex("echo <<EOF\nif $x # not code\nEOF\necho after")
        XCTAssertEqual(lines[0], ["keyword:echo"])
        XCTAssertEqual(lines[1], ["string:if $x # not code"])
        XCTAssertEqual(lines[2], ["string:EOF"])
        XCTAssertEqual(lines[3], ["keyword:echo"])
    }

    func testHereDocumentVariants() {
        XCTAssertEqual(lex("echo <<-'END'\n\tbody\n\tEND\nfi")[3], ["keyword:fi"], "<<- allows an indented tag")
        XCTAssertEqual(lex("echo <<END\n  END\nfi")[2], ["string:fi"], "an indented tag does not end a plain here-document")
        XCTAssertEqual(lex("echo <<< \"word\"")[0], ["keyword:echo", "string:\"word\""], "a here-string is not a here-document")
        XCTAssertEqual(lex("echo $(( 1 << n ))\nfi")[1], ["keyword:fi"], "shifting is not a here-document")
    }

    func testFlagsAndPathsAreNotKeywords() {
        XCTAssertEqual(lex("cmd --if --for ./do/while file.then"), [[]])
    }

    func testNumbers() {
        XCTAssertEqual(lex("sleep 10 && x=3.14 y=0xFF"), [["number:10", "number:3.14", "number:0xFF"]])
        XCTAssertEqual(lex("foo2 bar_9"), [[]], "digits inside words are not numbers")
    }

    // MARK: - Header directives

    func testHeaderDirectivesGetTheirOwnColour() {
        XCTAssertEqual(lex("# @name: Daily Standup"), [["comment:# ", "directive:@name", "comment:: Daily Standup"]])
        XCTAssertEqual(lex("#@arg mode: a|b"), [["comment:#", "directive:@arg", "comment: mode: a|b"]])
        XCTAssertEqual(lex("# @raycast.title Foo"), [["comment:# ", "directive:@raycast.title", "comment: Foo"]])
        XCTAssertEqual(lex("# just a comment @name"), [["comment:# just a comment @name"]])
        XCTAssertEqual(lex("echo # @name"), [["keyword:echo", "comment:# @name"]], "only a comment on its own line is a directive")
    }

    // MARK: - Other languages

    func testPython() {
        XCTAssertEqual(lex("def f(x):  # c\n    return 'a' + \"b\" + 3", .python),
                       [["keyword:def", "comment:# c"], ["keyword:return", "string:'a'", "string:\"b\"", "number:3"]])
        XCTAssertEqual(lex("s = \"\"\"doc\nmore\n\"\"\"\nx = 1", .python),
                       [["string:\"\"\"doc"], ["string:more"], ["string:\"\"\""], ["number:1"]])
        XCTAssertEqual(lex("x = 'unterminated\ny = 2", .python)[1], ["number:2"], "a single-line string ends at the line")
    }

    func testJavaScript() {
        XCTAssertEqual(lex("const a = `x\ny` // c", .javascript), [["keyword:const", "string:`x"], ["string:y`", "comment:// c"]])
        XCTAssertEqual(lex("/* a\nb */ let x", .javascript), [["comment:/* a"], ["comment:b */", "keyword:let"]])
    }

    func testSwiftNestedBlockCommentsAndMultilineStrings() {
        XCTAssertEqual(lex("/* a /* b */ still\nend */ let x", .swift), [["comment:/* a /* b */ still"], ["comment:end */", "keyword:let"]])
        XCTAssertEqual(lex("let s = \"\"\"\nhi \"quoted\"\n\"\"\"\nvar y", .swift)[3], ["keyword:var"])
    }

    func testRubyAndPerlSigils() {
        XCTAssertEqual(lex("@a = $b # c", .ruby), [["variable:@a", "variable:$b", "comment:# c"]])
        XCTAssertEqual(lex("my $x = @list; # c", .perl), [["keyword:my", "variable:$x", "variable:@list", "comment:# c"]])
        XCTAssertEqual(lex("print $#array", .perl), [["keyword:print", "variable:$#"]])
    }

    func testAppleScript() {
        XCTAssertEqual(lex("tell application \"Finder\" -- c\n(* a\nb *) end tell", .appleScript),
                       [["keyword:tell", "string:\"Finder\"", "comment:-- c"], ["comment:(* a"], ["comment:b *)", "keyword:end", "keyword:tell"]])
    }

    func testAFileWithNoLanguageHasNoColours() {
        let document = HighlightedDocument(text: "if # nothing", language: nil)
        XCTAssertEqual(document.tokens(inLine: 0), [])
        XCTAssertEqual(document.text, "if # nothing")
    }

    func testOffsetsAreUTF16SoEmojiDoNotShiftColours() {
        let line = "echo \u{1F600} # \u{00E9}"
        let document = HighlightedDocument(text: line, language: .zsh)
        let comment = document.tokens(inLine: 0).last
        XCTAssertEqual(comment?.start, ("echo \u{1F600} " as NSString).length, "an emoji is two UTF-16 units")
        XCTAssertEqual(comment?.end, (line as NSString).length)
    }

    func testEmptyAndOddInputNeverCrash() {
        for text in ["", "\n", "\n\n\n", "'", "\"", "<<", "<<EOF", "$", "${", "#", "@", "\\", "(*", "/*", "\u{0000}", "a\r\nb"] {
            for language in SyntaxChecker.Language.allCases {
                _ = HighlightedDocument(text: text, language: language)
            }
        }
    }
}

final class HighlightedDocumentEditTests: XCTestCase {
    func testEditingALineReportsWhatChanged() {
        var document = HighlightedDocument(text: "echo a\necho b\necho c", language: .zsh)
        XCTAssertEqual(document.replaceLines(1..<2, with: ["echo 'x"]), 1..<3, "an unclosed quote recolours everything below it")
        XCTAssertEqual(document.tokens(inLine: 2).first?.kind, .string)
        XCTAssertEqual(document.replaceLines(1..<2, with: ["echo b"]), 1..<3, "and closing it puts them back")
        XCTAssertEqual(document.tokens(inLine: 2).first?.kind, .keyword)
    }

    func testAnEditThatChangesNothingBelowStopsAtOnce() {
        var document = HighlightedDocument(text: "echo a\necho b\necho c", language: .zsh)
        XCTAssertEqual(document.replaceLines(0..<1, with: ["echo z"]), 0..<1)
    }

    func testInsertingAndDeletingLines() {
        var document = HighlightedDocument(text: "a\nb\nc", language: .zsh)
        document.replaceLines(1..<1, with: ["if", "then"])
        XCTAssertEqual(document.lines, ["a", "if", "then", "b", "c"])
        document.replaceLines(1..<3, with: [])
        XCTAssertEqual(document.lines, ["a", "b", "c"], "no new lines removes the old ones")
        document.replaceLines(0..<3, with: [])
        XCTAssertEqual(document.lines, [""], "a document always keeps one line")
        XCTAssertEqual(document, HighlightedDocument(text: document.text, language: .zsh))
    }

    /// The property that matters: however you edit, the colours equal those of lexing the whole text from scratch.
    func testRandomEditsAlwaysMatchAFullRelex() {
        var generator = SeededGenerator(seed: 42)
        let pieces = [
            "echo hi", "if true; then", "fi", "'", "\"", "cat <<EOF", "EOF", "# @name: x", "# note", "x=$HOME", "/*", "*/", "(*", "*)",
            "\"\"\"", "`", "<<-T", "\tT", "$(( 1 << n ))", "", "  ", "word", "$", "${a", "}",
        ]
        for language in [SyntaxChecker.Language.zsh, .python, .javascript, .swift, .ruby, .appleScript] {
            let opening = (0..<30).map { _ in pieces.randomElement(using: &generator) ?? "" }.joined(separator: "\n")
            var document = HighlightedDocument(text: opening, language: language)
            for step in 0..<400 {
                let count = document.lineCount
                let start = Int.random(in: 0..<count, using: &generator)
                let end = min(count, start + Int.random(in: 0...3, using: &generator))
                let replacement = (0..<Int.random(in: 0...3, using: &generator)).map { _ in pieces.randomElement(using: &generator) ?? "" }
                document.replaceLines(start..<end, with: replacement)
                let fresh = HighlightedDocument(text: document.text, language: language)
                XCTAssertEqual(document.lexed, fresh.lexed, "\(language) step \(step): replaced \(start)..<\(end) with \(replacement)")
                if document.lexed != fresh.lexed { return }
            }
        }
    }

    func testAnEditInsideAWordAtTheCharacterLevel() {
        var generator = SeededGenerator(seed: 7)
        let alphabet = Array("ab '\"#$@<\nEOF-*/(){}\\ \t")
        var document = HighlightedDocument(text: "echo 'a'\ncat <<EOF\nx\nEOF\n# c", language: .zsh)
        for step in 0..<500 {
            var characters = Array(document.text)
            let at = Int.random(in: 0...characters.count, using: &generator)
            if Bool.random(using: &generator), at < characters.count {
                characters.remove(at: at)
            } else {
                characters.insert(alphabet.randomElement(using: &generator) ?? "a", at: at)
            }
            let edited = String(characters)
            let oldLines = document.lines, newLines = edited.components(separatedBy: "\n")
            var lead = 0
            while lead < min(oldLines.count, newLines.count), oldLines[lead] == newLines[lead] { lead += 1 }
            var trail = 0
            let shared = min(oldLines.count, newLines.count) - lead
            while trail < shared, oldLines[oldLines.count - 1 - trail] == newLines[newLines.count - 1 - trail] { trail += 1 }
            document.replaceLines(lead..<(oldLines.count - trail), with: Array(newLines[lead..<(newLines.count - trail)]))
            XCTAssertEqual(document.text, edited)
            XCTAssertEqual(document.lexed, HighlightedDocument(text: edited, language: .zsh).lexed, "step \(step)")
            if document.lexed != HighlightedDocument(text: edited, language: .zsh).lexed { return }
        }
    }

    // MARK: - Speed

    func testALongFileColoursQuicklyAndEditsAreCheap() {
        let block = """
        #!/bin/zsh
        # @name: Big
        for f in *.txt; do
          echo "processing $f" # note
          cat <<EOF
        body $f
        EOF
        done
        if [[ $x -gt 10 ]]; then echo 'big'; fi

        """
        let text = String(repeating: block, count: 1100)
        XCTAssertGreaterThan(text.split(separator: "\n").count, 9000)

        var document = HighlightedDocument(text: "", language: .zsh)
        measure {
            document = HighlightedDocument(text: text, language: .zsh)
        }
        XCTAssertGreaterThan(document.lineCount, 9000)

        let started = Date()
        for index in stride(from: 100, to: 9000, by: 90) { document.replaceLines(index..<(index + 1), with: ["echo edited \(index) # c"]) }
        XCTAssertLessThan(Date().timeIntervalSince(started), 1.0, "100 single-line edits in a 9,900-line file")
    }

    func testOneFullColouringOfTenThousandLinesStaysUnderABudget() {
        let text = String(repeating: "echo \"a $b\" # c\nif true; then ls -la; fi\n", count: 5000)
        let started = Date()
        _ = HighlightedDocument(text: text, language: .zsh)
        XCTAssertLessThan(Date().timeIntervalSince(started), 2.0)
    }
}

/// The same numbers every run, so a failing edit can be reproduced.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
