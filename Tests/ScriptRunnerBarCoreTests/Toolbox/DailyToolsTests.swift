@testable import ScriptRunnerBarCore
import XCTest

/// The text, date, unit and port tools, run for real. Clipboard tools are only given files, so the suite never touches yours.
@MainActor
final class DailyToolsTests: XCTestCase {
    /// The value on a `kv` row such as `   Words       12`.
    private func value(_ label: String, in output: String) -> String? {
        output.components(separatedBy: "\n")
            .first { $0.trimmingCharacters(in: .whitespaces).hasPrefix(label + " ") }
            .map { String($0.trimmingCharacters(in: .whitespaces).dropFirst(label.count)).trimmingCharacters(in: .whitespaces) }
    }

    /// The lines of a result list, one per `·` entry.
    private func listed(_ output: String) -> [String] {
        output.components(separatedBy: "\n").filter { $0.hasPrefix("   ·  ") }.map { String($0.dropFirst(6)) }
    }

    private func input(_ contents: String, in fixture: ScriptFixture) throws -> String {
        try fixture.makeFile("input.txt", contents: contents, executable: false).path
    }

    // MARK: - Sort and Dedupe Lines

    func testSortingDropsDuplicatesButKeepsTheOrderItSawThem() throws {
        let fixture = try ScriptFixture()
        let run = try runBuiltIn("sort-lines.py", ["unique", input("banana\napple\nbanana\nCherry\n", in: fixture)])
        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertEqual(listed(run.output), ["banana", "apple", "Cherry"])
        XCTAssertEqual(value("Lines", in: run.output), "4 → 3")
        XCTAssertTrue(run.output.contains("1 duplicate line removed"), run.output)
        XCTAssertTrue(run.output.contains("The file was not changed"), run.output)
    }

    func testEachSortingMode() throws {
        let fixture = try ScriptFixture()
        let path = try input("b\nA\na\nB\n", in: fixture)
        XCTAssertEqual(try listed(runBuiltIn("sort-lines.py", ["sort-unique", path]).output), ["A", "a", "B", "b"], "case-insensitive, ties by case")
        XCTAssertEqual(try listed(runBuiltIn("sort-lines.py", ["reverse", path]).output), ["B", "a", "A", "b"])
        let numbered = try input("file10\nfile2\nfile1\n", in: fixture)
        XCTAssertEqual(try listed(runBuiltIn("sort-lines.py", ["natural", numbered]).output), ["file1", "file2", "file10"])
        XCTAssertEqual(try listed(runBuiltIn("sort-lines.py", ["sort", numbered]).output), ["file1", "file10", "file2"], "plain sorting is by letters")
    }

    func testSortingRefusesWhatItCannotUse() throws {
        let fixture = try ScriptFixture()
        XCTAssertEqual(try runBuiltIn("sort-lines.py", ["shuffle", input("a\n", in: fixture)]).outcome, .failure(exitCode: 64))
        XCTAssertEqual(try runBuiltIn("sort-lines.py", ["sort", input("  \n\n", in: fixture)]).outcome, .failure(exitCode: 1))
        let missing = try runBuiltIn("sort-lines.py", ["sort", "/no/such/file.txt"])
        XCTAssertEqual(missing.outcome, .failure(exitCode: 1))
        XCTAssertTrue(missing.output.contains("Not a file"), missing.output)
    }

    // MARK: - Text Stats

    func testTextStatsCountsWordsParagraphsAndSentences() throws {
        let fixture = try ScriptFixture()
        let run = try runBuiltIn("text-stats.py", [input("Hello world. This is a test!\n\nSecond paragraph here, with more words.\n", in: fixture)])
        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertEqual(value("Words", in: run.output), "12")
        XCTAssertEqual(value("Lines", in: run.output), "3")
        XCTAssertEqual(value("Paragraphs", in: run.output), "2")
        XCTAssertEqual(value("Sentences", in: run.output), "3")
    }

    func testTextStatsCountsBytesApartFromCharacters() throws {
        let fixture = try ScriptFixture()
        let run = try runBuiltIn("text-stats.py", [input("héllo wörld", in: fixture)])
        XCTAssertEqual(value("Characters", in: run.output), "11")
        XCTAssertEqual(value("Bytes", in: run.output), "13", "é and ö take two bytes each")
        XCTAssertEqual(try runBuiltIn("text-stats.py", [input("   \n", in: fixture)]).outcome, .failure(exitCode: 1))
    }

    // MARK: - CSV to Markdown Table

    func testCSVBecomesAnAlignedMarkdownTableWithPipesEscaped() throws {
        let fixture = try ScriptFixture()
        let run = try runBuiltIn("csv-markdown.py", ["auto", input("name,age\nAda,36\nGrace|H,45\n", in: fixture)])
        XCTAssertEqual(run.outcome, .success, run.output)
        for expected in ["| name     | age |", "| -------- | --- |", "| Ada      | 36  |", "| Grace\\|H | 45  |"] {
            XCTAssertTrue(run.output.contains(expected), "missing \(expected):\n\(run.output)")
        }
        XCTAssertEqual(value("Table", in: run.output), "2 rows × 2 columns")
    }

    func testTheSeparatorIsDetectedOrChosen() throws {
        let fixture = try ScriptFixture()
        let tabbed = try runBuiltIn("csv-markdown.py", ["auto", input("a\tb\n1\t2\n", in: fixture)])
        XCTAssertEqual(value("Separator", in: tabbed.output), "tab")
        XCTAssertTrue(tabbed.output.contains("| a   | b   |"), tabbed.output)
        let semicolons = try runBuiltIn("csv-markdown.py", ["semicolon", input("x;y\n1;2\n", in: fixture)])
        XCTAssertEqual(value("Separator", in: semicolons.output), "semicolon")
    }

    func testShortRowsArePaddedAndBadInputIsRefused() throws {
        let fixture = try ScriptFixture()
        let ragged = try runBuiltIn("csv-markdown.py", ["comma", input("a,b,c\n1,2\n", in: fixture)])
        XCTAssertTrue(ragged.output.contains("| 1   | 2   |     |"), ragged.output)
        XCTAssertEqual(try runBuiltIn("csv-markdown.py", ["colon", input("a\n", in: fixture)]).outcome, .failure(exitCode: 64))
        XCTAssertEqual(try runBuiltIn("csv-markdown.py", ["comma", input("\n", in: fixture)]).outcome, .failure(exitCode: 1))
    }

    // MARK: - Date Calculator

    func testAMonthOffsetClampsToTheEndOfAShorterMonth() throws {
        XCTAssertTrue(try runBuiltIn("date-calc.py", ["2026-01-31 +1m"]).output.contains("2026-02-28"))
        XCTAssertTrue(try runBuiltIn("date-calc.py", ["2024-01-31 +1m"]).output.contains("2024-02-29"), "leap year")
        XCTAssertTrue(try runBuiltIn("date-calc.py", ["2026-03-31 -1m"]).output.contains("2026-02-28"))
        XCTAssertTrue(try runBuiltIn("date-calc.py", ["2026-12-25 +1w"]).output.contains("2027-01-01"))
    }

    func testTheGapBetweenTwoDates() throws {
        let run = try runBuiltIn("date-calc.py", ["2026-01-01 2026-12-02"])
        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertEqual(value("Days", in: run.output), "335")
        XCTAssertEqual(value("Weeks", in: run.output), "47 weeks 6 days")
        XCTAssertEqual(value("Calendar", in: run.output), "11 months, 1 day")
        XCTAssertTrue(try XCTUnwrap(value("Working", in: run.output)).hasPrefix("239 weekdays"), run.output)

        let backwards = try runBuiltIn("date-calc.py", ["2026-12-02 2026-01-01"])
        XCTAssertEqual(value("Days", in: backwards.output), "335  (second date is earlier)")
    }

    func testASingleDateSaysWhatDayItIs() throws {
        let run = try runBuiltIn("date-calc.py", ["2026-12-25"])
        XCTAssertTrue(run.output.contains("Friday"), run.output)
        XCTAssertTrue(run.output.contains("day 359 of the year"), run.output)
        XCTAssertTrue(try runBuiltIn("date-calc.py", ["today"]).output.contains("today ·"))
        XCTAssertTrue(try runBuiltIn("date-calc.py", ["+0d"]).output.contains("today ·"))
    }

    func testDateCalculatorRefusesWhatItCannotReadWithoutPrintingTheTitleFirst() throws {
        let nonsense = try runBuiltIn("date-calc.py", ["banana"])
        XCTAssertEqual(nonsense.outcome, .failure(exitCode: 64))
        XCTAssertFalse(nonsense.output.contains("D A T E"), "the title belongs to a good result")
        XCTAssertEqual(try runBuiltIn("date-calc.py", ["2026-01-01 2026-02-01 2026-03-01"]).outcome, .failure(exitCode: 64))
        XCTAssertEqual(try runBuiltIn("date-calc.py", []).outcome, .failure(exitCode: 64))
        XCTAssertEqual(try runBuiltIn("date-calc.py", ["+9999999y"]).outcome, .failure(exitCode: 1), "past year 9999")
    }

    // MARK: - Unit Converter

    func testSizesShowDecimalAndBinaryUnits() throws {
        let gigabytes = try runBuiltIn("unit-convert.py", ["1.5GB"])
        XCTAssertEqual(gigabytes.outcome, .success, gigabytes.output)
        XCTAssertEqual(value("bytes", in: gigabytes.output), "1,500,000,000")
        XCTAssertEqual(value("MB", in: gigabytes.output), "1,500")
        XCTAssertEqual(value("GiB", in: gigabytes.output), "1.397")
        XCTAssertEqual(try value("bytes", in: runBuiltIn("unit-convert.py", ["512MiB"]).output), "536,870,912")
        XCTAssertEqual(try value("KiB", in: runBuiltIn("unit-convert.py", ["4096"]).output), "4", "no unit means bytes")
        XCTAssertEqual(try value("bytes", in: runBuiltIn("unit-convert.py", ["1,000 kb"]).output), "1,000,000")
    }

    func testDurationsAddUpAndReadBackAsAClock() throws {
        let run = try runBuiltIn("unit-convert.py", ["2h30m"])
        XCTAssertEqual(value("seconds", in: run.output), "9,000")
        XCTAssertEqual(value("clock", in: run.output), "2h 30m")
        XCTAssertEqual(try value("seconds", in: runBuiltIn("unit-convert.py", ["1500ms"]).output), "1.5")
        XCTAssertEqual(try value("clock", in: runBuiltIn("unit-convert.py", ["90m"]).output), "1h 30m")
        XCTAssertEqual(try value("clock", in: runBuiltIn("unit-convert.py", ["1w 1d"]).output), "1w 1d")
    }

    func testUnitConverterRefusesWhatItCannotRead() throws {
        for text in ["banana", "2x", "1.5.2GB", "5 apples"] {
            let run = try runBuiltIn("unit-convert.py", [text])
            XCTAssertEqual(run.outcome, .failure(exitCode: 64), text)
            XCTAssertFalse(run.output.contains("U N I T"), "no title before an error")
        }
        XCTAssertEqual(try runBuiltIn("unit-convert.py", []).outcome, .failure(exitCode: 64))
    }
}
