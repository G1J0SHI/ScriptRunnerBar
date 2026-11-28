@testable import ScriptRunnerBarCore
import XCTest

/// Runs built-ins the way the app does (catalog, cache, coordinator) and checks
/// what they print. Only scripts that leave the clipboard alone are run here, so
/// the suite never replaces what you copied.
@MainActor
final class BuiltInBehaviourTests: XCTestCase {
    private struct Run {
        let output: String
        let outcome: RunOutcome?
    }

    private func runBuiltIn(_ filename: String, _ arguments: String = "") throws -> Run {
        let cache = try ScriptFixture()
        let tool = try XCTUnwrap(Toolbox.scripts.first { $0.filename == filename }, "no built-in named \(filename)")
        let finished = expectation(description: "\(filename) finished")
        var output = ""
        var outcome: RunOutcome?

        // Kept alive until the run ends: a coordinator that goes away stops its run.
        let coordinator = RunCoordinator()
        try coordinator.start(
            Script(builtIn: tool, cachedIn: cache.directory),
            arguments: arguments,
            onOutput: { output += $0.plainText },
            onFinish: { result, _ in
                outcome = result
                finished.fulfill()
            }
        )
        wait(for: [finished], timeout: 30)

        if output.contains("xcode-select") { throw XCTSkip("python3 isn't installed") }
        return Run(output: output, outcome: outcome)
    }

    /// End to end: from the catalog, through the cache, to output.
    func testABuiltInRunsStraightFromTheApp() throws {
        let run = try runBuiltIn("timestamp.py", "1714564800")

        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("2024-05-01T12:00:00+00:00"), run.output)
    }

    /// Shell helpers are shared by pasting one snippet into several scripts, and `zsh -n`
    /// can't tell that a deleted helper is still called. Mac Health is local, read-only
    /// and uses most of the shared Mac helpers, so a missing one shows up as
    /// "command not found".
    func testMacHealthStillFindsEverySharedHelper() throws {
        let run = try runBuiltIn("mac-health.sh")

        // Mac Health exits 0 (fine), 1 (warning) or 2 (failing), depending on this Mac's state.
        let reportedAHealthLevel = [RunOutcome.success, .failure(exitCode: 1), .failure(exitCode: 2)].contains(run.outcome)
        XCTAssertTrue(reportedAHealthLevel, "it should finish with a health level, not crash:\n\(run.output)")
        XCTAssertFalse(run.output.contains("command not found"), "a shared helper no longer exists:\n\(run.output)")
    }

    func testColorConverterShowsEveryFormatAndTheContrast() throws {
        let run = try runBuiltIn("color-converter.py", "'#ff8800'")

        XCTAssertEqual(run.outcome, .success, run.output)
        for expected in ["#FF8800", "rgb(255, 136, 0)", "hsl(32, 100%, 50%)", "Color(red: 1.000, green: 0.533, blue: 0.000)", "8.77 : 1"] {
            XCTAssertTrue(run.output.contains(expected), "missing \(expected) in:\n\(run.output)")
        }
    }

    func testColorConverterReadsRGBAndHSLToo() throws {
        let fromRGB = try runBuiltIn("color-converter.py", "'rgb(255, 136, 0)'")
        let fromHSL = try runBuiltIn("color-converter.py", "'hsl(32, 100%, 50%)'")

        XCTAssertTrue(fromRGB.output.contains("#FF8800"), fromRGB.output)
        XCTAssertTrue(fromHSL.output.contains("#FF8800"), fromHSL.output)
    }

    func testColorConverterRejectsNonsenseWithTheUsageExitCode() throws {
        XCTAssertEqual(try runBuiltIn("color-converter.py", "nonsense").outcome, .failure(exitCode: 64))
    }

    func testRegexTesterReportsMatchesPositionsAndNamedGroups() throws {
        let run = try runBuiltIn("regex-test.py", "'(?P<year>\\d{4})-(\\d{2})' 'on 2024-05-01 and 2023-12-31'")

        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("2 matches"), run.output)
        XCTAssertTrue(run.output.contains("2024-05"), run.output)
        XCTAssertTrue(run.output.contains("year"), "named groups are labelled by name:\n\(run.output)")
    }

    func testRegexTesterTreatsNoMatchAsAnAnswerAndABadPatternAsAnError() throws {
        XCTAssertEqual(try runBuiltIn("regex-test.py", "zzz abc").outcome, .success, "no match is a normal result")
        XCTAssertEqual(try runBuiltIn("regex-test.py", "'(' abc").outcome, .failure(exitCode: 1), "an invalid regex is an error")
        XCTAssertEqual(try runBuiltIn("regex-test.py").outcome, .failure(exitCode: 64), "no pattern at all is a usage error")
    }

    func testConvertCaseShowsEveryStyle() throws {
        let run = try runBuiltIn("convert-case.py", "parseHTTPResponse")

        XCTAssertEqual(run.outcome, .success, run.output)
        for expected in ["parse_http_response", "parse-http-response", "PARSE_HTTP_RESPONSE", "ParseHttpResponse"] {
            XCTAssertTrue(run.output.contains(expected), "missing \(expected) in:\n\(run.output)")
        }
    }

    func testEncodeDecodeRefusesWhatItCannotReadInsteadOfPrintingGarbage() throws {
        XCTAssertEqual(try runBuiltIn("encode-decode.py", "decode @@@").outcome, .failure(exitCode: 1))
        XCTAssertEqual(try runBuiltIn("encode-decode.py").outcome, .failure(exitCode: 64), "encode or decode must be named")
    }
}
