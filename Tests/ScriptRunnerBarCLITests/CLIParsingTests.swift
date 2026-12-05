@testable import ScriptRunnerBarCLI
import XCTest

final class CLIParsingTests: XCTestCase {
    private let spec = CommandSpec(
        name: "demo",
        abstract: "Demo.",
        options: [
            .flag("json", help: "JSON."),
            .option("limit", short: "l", value: "count", help: "How many."),
        ],
        positionals: [
            PositionalSpec(name: "script", help: "Which."),
            PositionalSpec(name: "rest", help: "More.", isRequired: false, isVariadic: true),
        ]
    )

    private func parse(_ words: [String], spec: CommandSpec? = nil) throws -> ParsedInput {
        try ParsedInput.parse(words, for: spec ?? self.spec)
    }

    func testFlagsOptionsAndArgumentsAreMatchedToTheirNames() throws {
        let input = try parse(["--json", "--limit", "5", "build", "a", "b"])
        XCTAssertTrue(input.flag("json"))
        XCTAssertEqual(try input.number("limit") as Int?, 5)
        XCTAssertEqual(input.required("script"), "build")
        XCTAssertEqual(input.list("rest"), ["a", "b"])
    }

    func testAnOptionTakesItsValueEveryWayItCanBeWritten() throws {
        for words in [["--limit=7", "x"], ["-l7", "x"], ["-l", "7", "x"], ["-l=7", "x"]] {
            XCTAssertEqual(try parse(words).string("limit"), "7", "\(words)")
        }
    }

    func testTwoDashesEndOptionsSoAWordLikeAFlagIsAnArgument() throws {
        let input = try parse(["--", "--json", "-l"])
        XCTAssertFalse(input.flag("json"))
        XCTAssertEqual(input.required("script"), "--json")
        XCTAssertEqual(input.list("rest"), ["-l"])
    }

    func testAPassingOnCommandLeavesEverythingAfterItsFirstArgumentUntouched() throws {
        var passing = spec
        passing.passesEverythingAfterTheFirstArgument = true
        let input = try parse(["--json", "build", "--json", "-l", "--help", "--", "x"], spec: passing)
        XCTAssertTrue(input.flag("json"))
        XCTAssertNil(input.string("limit"))
        XCTAssertEqual(input.list("rest"), ["--json", "-l", "--help", "--", "x"])
    }

    func testMistakesAreUsageErrorsThatSaySoPlainly() {
        func message(_ words: [String]) -> String? {
            do { _ = try parse(words) } catch let error as UsageError { return error.message } catch { return "\(error)" }
            return nil
        }
        XCTAssertEqual(message(["--nope", "x"]), "Unknown option \u{2018}--nope\u{2019}.")
        XCTAssertEqual(message([]), "Missing expected argument \u{2018}<script>\u{2019}.")
        XCTAssertEqual(message(["x", "--limit"]), "Missing value for \u{2018}--limit\u{2019}.")
        XCTAssertEqual(message(["--json=1", "x"]), "The option \u{2018}--json\u{2019} doesn\u{2019}t take a value.")
    }

    func testANumberThatIsNotOneIsRefusedByName() throws {
        let input = try parse(["--limit", "many", "x"])
        XCTAssertThrowsError(try input.number("limit") as Int?) { error in
            XCTAssertEqual((error as? UsageError)?.message, "The value \u{2018}many\u{2019} is invalid for \u{2018}--limit\u{2019}.")
        }
    }

    func testTooManyArgumentsAreRefusedWhenNothingTakesTheRest() {
        var single = spec
        single.positionals = [PositionalSpec(name: "script", help: "Which.")]
        XCTAssertThrowsError(try parse(["a", "b"], spec: single)) { error in
            XCTAssertEqual((error as? UsageError)?.message, "Unexpected argument \u{2018}b\u{2019}.")
        }
    }

    func testHelpComesFromTheSameSpecThatParses() {
        let text = CommandHelp.text(spec, path: ["srb", "demo"])
        XCTAssertTrue(text.contains("USAGE: srb demo [--json] [--limit <count>] <script> [<rest> ...]"), text)
        XCTAssertTrue(text.contains("-l, --limit <count>"), text)
        XCTAssertTrue(text.contains("-h, --help"), text)
    }
}
