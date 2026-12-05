@testable import ScriptRunnerBarCore
import XCTest

final class FileReferenceTests: XCTestCase {
    private func scan(_ text: String) -> [FileReference] { FileReferenceScanner.references(in: text) }

    private func only(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws -> FileReference {
        let found = scan(text)
        XCTAssertEqual(found.count, 1, "\(text) → \(found)", file: file, line: line)
        return try XCTUnwrap(found.first, file: file, line: line)
    }

    // MARK: - The formats real tools print

    func testPathLineColumn() throws {
        let swift = try only("/Users/me/App/Sources/Main.swift:42:7: error: cannot find 'x' in scope")
        XCTAssertEqual(swift.path, "/Users/me/App/Sources/Main.swift")
        XCTAssertEqual(swift.line, 42)
        XCTAssertEqual(swift.column, 7)
        let rust = try only(" --> src/main.rs:5:9")
        XCTAssertEqual([rust.path, "\(rust.line ?? 0)", "\(rust.column ?? 0)"], ["src/main.rs", "5", "9"])
    }

    func testAPathAndLineWithoutAColumn() throws {
        let reference = try only("./main.go:12 declared and not used")
        XCTAssertEqual(reference.path, "./main.go")
        XCTAssertEqual(reference.line, 12)
        XCTAssertNil(reference.column)
    }

    func testTypeScriptStyleParenthesisedPosition() throws {
        let reference = try only("src/app.ts(10,5): error TS2304: Cannot find name 'x'.")
        XCTAssertEqual(reference.path, "src/app.ts")
        XCTAssertEqual([reference.line, reference.column], [10, 5])
        XCTAssertEqual(try only("lib/util.ts(7): warning").line, 7)
    }

    func testPythonTracebackLinesNameThePathAndTheLineAfterIt() throws {
        let reference = try only(#"  File "/tmp/work/app.py", line 12, in <module>"#)
        XCTAssertEqual(reference.path, "/tmp/work/app.py")
        XCTAssertEqual(reference.line, 12)
        XCTAssertEqual(try only("  File '/tmp/x.py', line 3").line, 3)
    }

    func testNodeStackFramesInParentheses() throws {
        let reference = try only("    at run (/srv/app/server.js:10:5)")
        XCTAssertEqual(reference.path, "/srv/app/server.js")
        XCTAssertEqual([reference.line, reference.column], [10, 5])
    }

    func testAPathAloneHasNoLine() throws {
        let reference = try only("wrote ~/Downloads/report.csv")
        XCTAssertEqual(reference.path, "~/Downloads/report.csv")
        XCTAssertNil(reference.line)
    }

    func testABareFileNameNeedsALineToCount() throws {
        XCTAssertEqual(try only("main.swift:12:3: warning").path, "main.swift")
        XCTAssertTrue(scan("see README.md for details").isEmpty, "a bare name with no line is just a word")
    }

    // MARK: - What it must leave alone

    func testPunctuationAfterAPathIsNotPartOfIt() throws {
        XCTAssertEqual(try only("Saved to /tmp/out/result.txt.").path, "/tmp/out/result.txt")
        XCTAssertEqual(try only("(see src/app/main.swift)").path, "src/app/main.swift")
        XCTAssertEqual(try only("copied to /tmp/a.txt, then").path, "/tmp/a.txt")
    }

    func testThingsThatMerelyLookLikeFilesAreNotFilesWithLines() {
        for text in ["12:30:45", "192.168.1.1:8080", "localhost:3000", "version 1.2.3:4", "e.g.: yes", "ratio 3:2"] {
            XCTAssertTrue(scan(text).allSatisfy { $0.line == nil || !$0.path.contains(".") || $0.path.contains("/") }, "\(text) → \(scan(text))")
        }
        XCTAssertTrue(scan("12:30:45 and 3:2").isEmpty)
    }

    func testAURLIsNotSplitIntoAPathAndALine() {
        for reference in scan("https://example.com/docs/a.html:80") where reference.line != nil {
            XCTFail("a URL shouldn't give a line: \(reference)")
        }
    }

    func testAbsurdLineNumbersAreIgnored() throws {
        XCTAssertNil(try only("/tmp/a.txt:0").line)
        XCTAssertNil(try only("/tmp/a.txt:99999999999").line)
    }

    // MARK: - Positions, ranges, resolving

    func testTheRangeCoversThePathOnlySoALinkDoesNotUnderlineThePosition() throws {
        let text = "error at src/a.swift:42:7 here"
        let reference = try only(text)
        XCTAssertEqual((text as NSString).substring(with: reference.range), "src/a.swift")
    }

    func testScanningARangeLooksOnlyThere() {
        let text = "/tmp/a.txt:1\n/tmp/b.txt:2\n/tmp/c.txt:3\n"
        let second = NSRange(location: 13, length: 13)
        XCTAssertEqual(FileReferenceScanner.references(in: text, range: second).map(\.path), ["/tmp/b.txt"])
        XCTAssertEqual(scan(text).map(\.line), [1, 2, 3])
    }

    func testRelativePathsResolveAgainstTheGivenFolderAndTildeAgainstHome() throws {
        let folder = URL(fileURLWithPath: "/work/project")
        XCTAssertEqual(try only("src/a.swift:1").resolved(from: folder)?.path, "/work/project/src/a.swift")
        XCTAssertEqual(try only("./b.go:2").resolved(from: folder)?.path, "/work/project/b.go")
        XCTAssertEqual(try only("../c.rs:3").resolved(from: folder)?.path, "/work/c.rs")
        XCTAssertEqual(try only("/abs/d.py:4").resolved(from: folder)?.path, "/abs/d.py")
        XCTAssertEqual(try only("~/e.md:5").resolved(from: nil)?.path, ("~/e.md" as NSString).expandingTildeInPath)
        XCTAssertNil(try only("src/a.swift:1").resolved(from: nil), "nothing to resolve a relative path against")
    }

    func testALinkCarriesTheLineSoAClickCanOpenTheEditorThere() throws {
        let reference = try only("/tmp/a.swift:42:7")
        let link = reference.linkURL(for: URL(fileURLWithPath: "/tmp/a.swift"))
        XCTAssertTrue(link.isFileURL)
        XCTAssertEqual(link.path, "/tmp/a.swift")
        XCTAssertEqual(FileReference.line(inLink: link), 42)
        let plain = try only("/tmp/a.swift")
        XCTAssertEqual(plain.linkURL(for: URL(fileURLWithPath: "/tmp/a.swift")), URL(fileURLWithPath: "/tmp/a.swift"))
        XCTAssertNil(FileReference.line(inLink: URL(fileURLWithPath: "/tmp/a.swift")))
        XCTAssertNil(try FileReference.line(inLink: XCTUnwrap(URL(string: "https://example.com/#L5"))), "only file links count")
    }
}
