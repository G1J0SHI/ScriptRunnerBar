@testable import ScriptRunnerBarCore
import XCTest

final class SyntaxPaletteTests: XCTestCase {
    func testContrastMath() {
        XCTAssertEqual(RGB.contrast(RGB(0x000000), RGB(0xFFFFFF)), 21, accuracy: 0.001)
        XCTAssertEqual(RGB.contrast(RGB(0x777777), RGB(0x777777)), 1, accuracy: 0.001)
        XCTAssertEqual(RGB.contrast(RGB(0xFFFFFF), RGB(0x000000)), 21, accuracy: 0.001, "order does not matter")
    }

    func testEveryColourMeetsWCAGAAOnItsBackground() {
        for appearance in SyntaxPalette.Appearance.allCases {
            let background = SyntaxPalette.background(appearance)
            XCTAssertGreaterThanOrEqual(RGB.contrast(SyntaxPalette.plainText(appearance), background), 7, "plain text, \(appearance)")
            for kind in TokenKind.allCases {
                let ratio = RGB.contrast(SyntaxPalette.color(kind, appearance), background)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(kind) in \(appearance) is only \(String(format: "%.2f", ratio)):1")
            }
        }
    }

    func testHighContrastSetsMeetAAA() {
        for appearance in SyntaxPalette.Appearance.allCases where appearance.isHighContrast {
            for kind in TokenKind.allCases {
                let ratio = RGB.contrast(SyntaxPalette.color(kind, appearance), SyntaxPalette.background(appearance))
                XCTAssertGreaterThanOrEqual(ratio, 7, "\(kind) in \(appearance) is only \(String(format: "%.2f", ratio)):1")
            }
        }
    }

    func testColoursAreToldApartWithinAnAppearance() {
        for appearance in SyntaxPalette.Appearance.allCases {
            let colours = TokenKind.allCases.map { SyntaxPalette.color($0, appearance) }
            XCTAssertEqual(Set(colours.map { "\($0.red),\($0.green),\($0.blue)" }).count, colours.count, "\(appearance)")
        }
    }
}

final class EditOperationsTests: XCTestCase {
    private func indent(_ text: String, _ range: Range<Int>, unit: String = "  ") -> TextEdit {
        EditOperations.indent(text, selection: range, unit: unit)
    }

    private func outdent(_ text: String, _ range: Range<Int>, unit: String = "  ") -> TextEdit {
        EditOperations.outdent(text, selection: range, unit: unit)
    }

    // MARK: - Indent unit

    func testTheIndentUnitFollowsTheFile() {
        XCTAssertEqual(EditOperations.indentUnit(for: "a\n  b\n    c"), "  ")
        XCTAssertEqual(EditOperations.indentUnit(for: "a\n    b\n        c"), "    ")
        XCTAssertEqual(EditOperations.indentUnit(for: "a\n\tb\n\t\tc"), "\t")
        XCTAssertEqual(EditOperations.indentUnit(for: "no indentation"), "    ")
        XCTAssertEqual(EditOperations.indentUnit(for: "a\n  b\n\tc\n\td"), "\t", "a majority of tabs wins")
    }

    // MARK: - Tab and shift-tab

    func testTabAtACaretInsertsOneLevel() {
        XCTAssertEqual(indent("abc", 1..<1), TextEdit(text: "a  bc", selection: 3..<3))
    }

    func testTabOnASelectionIndentsEveryTouchedLine() {
        let edit = indent("one\ntwo\nthree", 1..<9)
        XCTAssertEqual(edit.text, "  one\n  two\n  three")
        XCTAssertEqual((edit.text as NSString).substring(with: NSRange(location: edit.selection.lowerBound, length: edit.selection.count)), "ne\n  two\n  t")
    }

    func testBlankLinesAreNotIndented() {
        XCTAssertEqual(indent("a\n\nb", 0..<4).text, "  a\n\n  b")
    }

    func testASelectionEndingAtALineStartDoesNotTouchThatLine() {
        XCTAssertEqual(indent("one\ntwo\nthree", 0..<8).text, "  one\n  two\nthree")
    }

    func testShiftTabRemovesOneLevelAndNeverMore() {
        XCTAssertEqual(outdent("    a\n  b\nc", 0..<10).text, "  a\nb\nc")
        XCTAssertEqual(outdent("c", 0..<0).text, "c", "nothing to remove")
        XCTAssertEqual(outdent(" a", 0..<2).text, "a", "less than a full level is removed")
    }

    func testShiftTabWithTabs() {
        XCTAssertEqual(outdent("\t\ta\n\tb", 0..<6, unit: "\t").text, "\ta\nb")
        XCTAssertEqual(outdent("    a", 0..<1, unit: "\t").text, "a", "spaces in a tab file still come off")
    }

    func testShiftTabOnACaretOutdentsItsLineAndKeepsTheCaretOnIt() {
        let edit = outdent("  one\n  two", 8..<8)
        XCTAssertEqual(edit.text, "  one\ntwo")
        XCTAssertEqual(edit.selection, 6..<6)
    }

    func testIndentAndOutdentAreInverses() {
        let text = "if x\n  then y\n\nelse z"
        let selection = 0..<text.utf16.count
        XCTAssertEqual(outdent(indent(text, selection).text, 0..<indent(text, selection).text.utf16.count).text, text)
    }

    // MARK: - Comments

    private func toggle(_ text: String, _ range: Range<Int>, marker: String = "#") -> TextEdit {
        EditOperations.toggleComment(text, selection: range, marker: marker)
    }

    func testCommentingAddsTheMarkerAtTheSharedIndent() {
        XCTAssertEqual(toggle("a\n  b", 0..<5).text, "# a\n#   b")
        XCTAssertEqual(toggle("  a\n    b", 0..<9).text, "  # a\n  #   b", "at the smallest indent")
    }

    func testUncommentingRemovesTheMarkerAndOneSpace() {
        XCTAssertEqual(toggle("# a\n#   b", 0..<9).text, "a\n  b")
        XCTAssertEqual(toggle("  #a", 0..<4).text, "  a")
    }

    func testMixedLinesGetCommentedNotUncommented() {
        XCTAssertEqual(toggle("# a\nb", 0..<5).text, "# # a\n# b")
    }

    func testBlankLinesAreLeftAloneAndDoNotBlockUncommenting() {
        XCTAssertEqual(toggle("# a\n\n# b", 0..<8).text, "a\n\nb")
        XCTAssertEqual(toggle("a\n\nb", 0..<4).text, "# a\n\n# b")
    }

    func testToggleTwiceIsTheIdentity() {
        for text in ["a", "  a\n  b", "a\n\n  b\nc", "\ta\n\tb"] {
            let range = 0..<text.utf16.count
            let once = toggle(text, range)
            XCTAssertEqual(toggle(once.text, 0..<once.text.utf16.count).text, text, text)
        }
    }

    func testOtherMarkers() {
        XCTAssertEqual(toggle("x", 0..<1, marker: "//").text, "// x")
        XCTAssertEqual(toggle("-- x", 0..<4, marker: "--").text, "x")
        XCTAssertEqual(EditOperations.commentMarker(for: .swift), "//")
        XCTAssertEqual(EditOperations.commentMarker(for: .appleScript), "--")
        XCTAssertEqual(EditOperations.commentMarker(for: .zsh), "#")
        XCTAssertEqual(EditOperations.commentMarker(for: nil), "#")
    }

    func testTheCaretLineIsTheOneToggled() {
        XCTAssertEqual(toggle("a\nb\nc", 2..<2).text, "a\n# b\nc")
    }

    // MARK: - Return

    func testReturnKeepsTheIndent() {
        XCTAssertEqual(EditOperations.newlineInsertion("    echo hi", caret: 11, unit: "  "), "\n    ")
        XCTAssertEqual(EditOperations.newlineInsertion("echo hi", caret: 7, unit: "  "), "\n")
    }

    func testReturnAfterAnOpenerIndentsOneMore() {
        for line in ["if x; then", "for a in b; do", "f() {", "call(", "arr=[", "else", "if x:"] {
            XCTAssertEqual(EditOperations.newlineInsertion(line, caret: line.utf16.count, unit: "  "), "\n  ", line)
        }
        XCTAssertEqual(EditOperations.newlineInsertion("  if x; then", caret: 12, unit: "  "), "\n    ")
    }

    func testReturnInACommentOrAfterAContinuationDoesNotIndentMore() {
        XCTAssertEqual(EditOperations.newlineInsertion("# if x; then", caret: 12, unit: "  "), "\n")
        XCTAssertEqual(EditOperations.newlineInsertion("// {", caret: 4, unit: "  "), "\n")
        XCTAssertEqual(EditOperations.newlineInsertion("cmd \\", caret: 5, unit: "  "), "\n")
    }

    func testReturnInTheMiddleOfALineUsesOnlyWhatIsBeforeTheCaret() {
        XCTAssertEqual(EditOperations.newlineInsertion("  a { b }", caret: 5, unit: "  "), "\n    ")
        XCTAssertEqual(EditOperations.newlineInsertion("  a { b }", caret: 8, unit: "  "), "\n  ")
    }

    func testReturnWithAMultiLineTextUsesTheCaretsLine() {
        XCTAssertEqual(EditOperations.newlineInsertion("one\n  two\nthree", caret: 9, unit: "  "), "\n  ")
        XCTAssertEqual(EditOperations.newlineInsertion("", caret: 0, unit: "  "), "\n")
        XCTAssertEqual(EditOperations.newlineInsertion("abc", caret: 99, unit: "  "), "\n", "a caret past the end is clamped")
    }

    // MARK: - Going to a line

    func testLineNumbersAndOffsets() {
        let text = "one\ntwo\n\nfour"
        XCTAssertEqual(EditOperations.lineNumber(at: 0, in: text), 1)
        XCTAssertEqual(EditOperations.lineNumber(at: 4, in: text), 2)
        XCTAssertEqual(EditOperations.lineNumber(at: 9, in: text), 4)
        XCTAssertEqual(EditOperations.lineNumber(at: 999, in: text), 4)
        XCTAssertEqual(EditOperations.offset(ofLine: 1, in: text), 0)
        XCTAssertEqual(EditOperations.offset(ofLine: 2, in: text), 4)
        XCTAssertEqual(EditOperations.offset(ofLine: 4, in: text), 9)
        XCTAssertEqual(EditOperations.offset(ofLine: 0, in: text), 0)
        XCTAssertEqual(EditOperations.offset(ofLine: 99, in: text), 9, "past the end goes to the last line")
        XCTAssertEqual(EditOperations.offset(ofLine: 5, in: "a\n"), 2)
    }

    func testEmojiCountAsTwoUnitsInOffsets() {
        let text = "\u{1F600}\nx"
        XCTAssertEqual(EditOperations.offset(ofLine: 2, in: text), 3)
        XCTAssertEqual(EditOperations.lineNumber(at: 3, in: text), 2)
        XCTAssertEqual(indent(text, 3..<3).text, "\u{1F600}\n  x")
    }
}

final class DirectiveCompletionTests: XCTestCase {
    func testAnAtOffersEverything() throws {
        let suggestion = try XCTUnwrap(DirectiveCompletion.suggestions(forLine: "# @", caret: 3))
        XCTAssertEqual(suggestion.replacing, 3..<3)
        XCTAssertEqual(suggestion.items.map(\.name), DirectiveCompletion.all.map(\.name))
        XCTAssertTrue(suggestion.items.map(\.name).contains("arg") && suggestion.items.map(\.name).contains("confirm"))
    }

    func testTypingNarrowsTheListAndSaysWhatToReplace() throws {
        let suggestion = try XCTUnwrap(DirectiveCompletion.suggestions(forLine: "# @de", caret: 5))
        XCTAssertEqual(suggestion.items.map(\.name), ["description"])
        XCTAssertEqual(suggestion.replacing, 3..<5, "the two letters after the @")
    }

    func testOtherCommentMarkersAndIndentWork() {
        XCTAssertNotNil(DirectiveCompletion.suggestions(forLine: "  // @na", caret: 8))
        XCTAssertNotNil(DirectiveCompletion.suggestions(forLine: "-- @n", caret: 5))
        XCTAssertNotNil(DirectiveCompletion.suggestions(forLine: "#@a", caret: 3))
    }

    func testNothingOutsideAHeaderComment() {
        XCTAssertNil(DirectiveCompletion.suggestions(forLine: "echo @", caret: 6))
        XCTAssertNil(DirectiveCompletion.suggestions(forLine: "# hello @na", caret: 11))
        XCTAssertNil(DirectiveCompletion.suggestions(forLine: "# @name: x", caret: 2), "the caret is before the @")
        XCTAssertNil(DirectiveCompletion.suggestions(forLine: "# @zzz", caret: 6), "nothing matches")
        XCTAssertNil(DirectiveCompletion.suggestions(forLine: "# @name", caret: 7), "an exact, complete directive needs no help")
        XCTAssertNil(DirectiveCompletion.suggestions(forLine: "# @", caret: 99))
    }

    func testEveryDirectiveHasAWorkingExample() {
        for directive in DirectiveCompletion.all {
            XCTAssertTrue(directive.example.hasPrefix("# @\(directive.name)"), directive.name)
            XCTAssertFalse(directive.summary.isEmpty)
        }
        XCTAssertEqual(Set(DirectiveCompletion.all.map(\.name)).count, DirectiveCompletion.all.count)
    }
}

final class LineDiffTests: XCTestCase {
    private func kinds(_ old: String, _ new: String) -> String {
        LineDiff.diff(old: old, new: new).map { line in
            switch line.kind {
            case .same: "=" + line.text
            case .added: "+" + line.text
            case .removed: "-" + line.text
            }
        }.joined(separator: " ")
    }

    func testIdenticalTextsHaveNoChanges() {
        XCTAssertFalse(LineDiff.hasChanges(LineDiff.diff(old: "a\nb", new: "a\nb")))
        XCTAssertEqual(LineDiff.unified(LineDiff.diff(old: "a", new: "a")), "")
    }

    func testAddedRemovedAndChangedLines() {
        XCTAssertEqual(kinds("a\nb\nc", "a\nc"), "=a -b =c")
        XCTAssertEqual(kinds("a\nc", "a\nb\nc"), "=a +b =c")
        XCTAssertEqual(kinds("a\nb\nc", "a\nB\nc"), "=a -b +B =c")
        XCTAssertEqual(kinds("", "a"), "- +a", "an empty text is one empty line")
    }

    func testLineNumbersFollowEachSide() {
        let lines = LineDiff.diff(old: "a\nb\nc", new: "a\nX\nY\nc")
        XCTAssertEqual(lines.map(\.oldNumber), [1, 2, nil, nil, 3])
        XCTAssertEqual(lines.map(\.newNumber), [1, nil, 2, 3, 4])
    }

    func testMovedBlocksAreFoundAsRemovedAndAdded() {
        XCTAssertEqual(kinds("a\nb\nc\nd", "c\nd\na\nb"), "-a -b =c =d +a +b")
    }

    func testRepeatedLinesMatchInOrder() {
        XCTAssertEqual(kinds("x\nx\nx", "x\nx"), "=x =x -x")
    }

    func testUnifiedOutputShowsContextAndSkipsTheRest() {
        let old = (1...20).map { "line \($0)" }.joined(separator: "\n")
        let new = old.replacingOccurrences(of: "line 10", with: "LINE TEN")
        let text = LineDiff.unified(LineDiff.diff(old: old, new: new), context: 2)
        XCTAssertEqual(text, "@@ line 8 @@\n line 8\n line 9\n-line 10\n+LINE TEN\n line 11\n line 12")
    }

    func testTheDiffAppliedToTheOldTextGivesTheNewText() {
        var generator = SeededGenerator(seed: 3)
        let pool = ["a", "b", "c", "", "d", "e e", "a"]
        for _ in 0..<200 {
            let old = (0..<Int.random(in: 0...12, using: &generator)).map { _ in pool.randomElement(using: &generator) ?? "" }.joined(separator: "\n")
            let new = (0..<Int.random(in: 0...12, using: &generator)).map { _ in pool.randomElement(using: &generator) ?? "" }.joined(separator: "\n")
            let lines = LineDiff.diff(old: old, new: new)
            XCTAssertEqual(lines.filter { $0.kind != .added }.map(\.text).joined(separator: "\n"), old)
            XCTAssertEqual(lines.filter { $0.kind != .removed }.map(\.text).joined(separator: "\n"), new)
        }
    }

    func testAHugeChangeFallsBackInsteadOfBlowingUp() {
        let old = (0..<3000).map { "old \($0)" }.joined(separator: "\n")
        let new = (0..<3000).map { "new \($0)" }.joined(separator: "\n")
        let started = Date()
        let lines = LineDiff.diff(old: old, new: new)
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
        XCTAssertEqual(lines.count, 6000)
    }

    func testALargeFileWithASmallEditIsFast() {
        let old = (0..<10000).map { "line \($0)" }.joined(separator: "\n")
        let new = old.replacingOccurrences(of: "line 5000", with: "changed")
        let started = Date()
        let lines = LineDiff.diff(old: old, new: new)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1)
        XCTAssertEqual(lines.filter { $0.kind != .same }.count, 2)
    }
}

final class VersionStoreTests: XCTestCase {
    private var root: URL!
    private var clock = Date(timeIntervalSince1970: 1_000_000)

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("srb-versions-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
    }

    private func store(maxVersions: Int = 50, maxBytes: Int = 1_000_000) -> VersionStore {
        VersionStore(root: root, maxVersions: maxVersions, maxBytes: maxBytes, now: { [unowned self] in
            clock.addTimeInterval(1)
            return clock
        })
    }

    func testRecordingKeepsVersionsNewestFirst() throws {
        let store = store()
        try store.record("one", for: "/s/a.sh")
        try store.record("two", for: "/s/a.sh")
        let versions = store.versions(for: "/s/a.sh")
        XCTAssertEqual(try versions.map(store.contents(of:)), ["two", "one"])
        XCTAssertGreaterThan(versions[0].date, versions[1].date)
        XCTAssertEqual(versions[0].byteCount, 3)
    }

    func testSavingTheSameTextAgainAddsNothing() throws {
        let store = store()
        XCTAssertNotNil(try store.record("same", for: "/s/a.sh"))
        XCTAssertNil(try store.record("same", for: "/s/a.sh"))
        XCTAssertEqual(store.versions(for: "/s/a.sh").count, 1)
        XCTAssertNotNil(try store.record("different", for: "/s/a.sh"))
        XCTAssertNotNil(try store.record("same", for: "/s/a.sh"), "going back to an old text is a new version")
        XCTAssertEqual(store.versions(for: "/s/a.sh").count, 3)
    }

    func testEachScriptHasItsOwnHistory() throws {
        let store = store()
        try store.record("a", for: "/s/a.sh")
        try store.record("b", for: "/s/b.sh")
        XCTAssertEqual(try store.versions(for: "/s/a.sh").map(store.contents(of:)), ["a"])
        XCTAssertEqual(try store.versions(for: "/s/b.sh").map(store.contents(of:)), ["b"])
        XCTAssertEqual(store.versions(for: "/s/none.sh"), [])
    }

    func testOnlyTheNewestVersionsAreKept() throws {
        let store = store(maxVersions: 3)
        for index in 1...6 { try store.record("v\(index)", for: "/s/a.sh") }
        XCTAssertEqual(try store.versions(for: "/s/a.sh").map(store.contents(of:)), ["v6", "v5", "v4"])
    }

    func testTheByteBudgetDropsTheOldestButAlwaysKeepsTheNewest() throws {
        let store = store(maxBytes: 25)
        for index in 1...5 { try store.record(String(repeating: "\(index)", count: 10), for: "/s/a.sh") }
        let kept = try store.versions(for: "/s/a.sh").map(store.contents(of:))
        XCTAssertEqual(kept, [String(repeating: "5", count: 10), String(repeating: "4", count: 10)])
        try store.record(String(repeating: "x", count: 100), for: "/s/big.sh")
        try store.record(String(repeating: "y", count: 100), for: "/s/big.sh")
        XCTAssertEqual(try store.versions(for: "/s/big.sh").map(store.contents(of:)), [String(repeating: "y", count: 100)], "even one over budget is kept")
    }

    func testTwoSavesInTheSameMillisecondBothSurviveInOrder() throws {
        let frozen = Date(timeIntervalSince1970: 5000)
        let store = VersionStore(root: root, now: { frozen })
        try store.record("first", for: "/s/a.sh")
        try store.record("second", for: "/s/a.sh")
        XCTAssertEqual(try store.versions(for: "/s/a.sh").map(store.contents(of:)), ["second", "first"])
    }

    func testRestoringReadsBackExactText() throws {
        let store = store()
        let tricky = "#!/bin/zsh\n\u{1F600} \u{00E9} \"quotes\" 'x'\n\ttab\n\n"
        try store.record(tricky, for: "/s/a.sh")
        XCTAssertEqual(try store.contents(of: XCTUnwrap(store.versions(for: "/s/a.sh").first)), tricky)
    }

    func testForgettingRemovesTheHistory() throws {
        let store = store()
        try store.record("a", for: "/s/a.sh")
        store.forget("/s/a.sh")
        XCTAssertEqual(store.versions(for: "/s/a.sh"), [])
    }

    func testStrayFilesInTheFolderAreIgnored() throws {
        let store = store()
        try store.record("a", for: "/s/a.sh")
        try Data("junk".utf8).write(to: store.folder(for: "/s/a.sh").appendingPathComponent("notes.txt"))
        try Data("junk".utf8).write(to: store.folder(for: "/s/a.sh").appendingPathComponent("abc.snap"))
        XCTAssertEqual(store.versions(for: "/s/a.sh").count, 1)
    }

    func testTheFolderNameNeverLeaksThePath() {
        let name = store().folder(for: "/Users/me/secret project/a.sh").lastPathComponent
        XCTAssertEqual(name.count, 20)
        XCTAssertFalse(name.contains("secret"))
    }
}
