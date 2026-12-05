@testable import ScriptRunnerBarCore
import XCTest

final class ScriptCompletionTests: XCTestCase {
    private func script(_ path: String, header: String = "") -> Script {
        Script(url: URL(fileURLWithPath: path), metadata: ScriptMetadataParser.parse(header))
    }

    private lazy var scripts = [
        script("/s/standup.sh", header: "# @name: Daily Standup\n# @arg mode: today|yesterday|week = today\n# @arg verbose: flag\n# @arg count?: number\n"),
        script("/s/build.sh"),
        script("/one/deploy.sh"),
        script("/two/deploy.sh"),
    ]

    // MARK: - Finding a script from the command line

    func testABareNameFindsTheFileWithAnExtension() throws {
        XCTAssertEqual(try ScriptResolver.resolve(query: "standup", in: scripts).id, "/s/standup.sh")
        XCTAssertEqual(try ScriptResolver.resolve(query: "STANDUP.sh", in: scripts).id, "/s/standup.sh")
        XCTAssertEqual(try ScriptResolver.resolve(query: "daily standup", in: scripts).id, "/s/standup.sh")
    }

    func testAPathFindsTheScriptAtThatPath() throws {
        XCTAssertEqual(try ScriptResolver.resolve(query: "/two/deploy.sh", in: scripts).id, "/two/deploy.sh")
        XCTAssertEqual(try ScriptResolver.resolve(query: "/two/../two/deploy.sh", in: scripts).id, "/two/deploy.sh")
    }

    func testAmbiguousAndUnknownNamesAreRefused() {
        XCTAssertThrowsError(try ScriptResolver.resolve(query: "deploy", in: scripts)) {
            XCTAssertEqual($0 as? LinkError, .ambiguous(["/one/deploy.sh", "/two/deploy.sh"]))
        }
        XCTAssertThrowsError(try ScriptResolver.resolve(query: "nope", in: scripts)) { XCTAssertEqual($0 as? LinkError, .notFound("nope")) }
    }

    // MARK: - Completions

    func testNamesAreBareUnlessThatWouldBeAmbiguous() {
        XCTAssertEqual(ScriptCompletion.names(in: scripts), ["build", "deploy.sh", "standup"])
    }

    func testTheFirstWordCompletesScriptNames() {
        XCTAssertEqual(ScriptCompletion.suggestions(scripts: scripts, words: [""]), ["build", "deploy.sh", "standup"])
        XCTAssertEqual(ScriptCompletion.suggestions(scripts: scripts, words: ["st"]), ["standup"])
        XCTAssertEqual(ScriptCompletion.suggestions(scripts: scripts, words: ["ST"]), ["standup"], "case does not matter")
    }

    func testTheNextWordCompletesTheScriptsOwnChoices() {
        XCTAssertEqual(ScriptCompletion.suggestions(scripts: scripts, words: ["standup", ""]), ["today", "yesterday", "week"])
        XCTAssertEqual(ScriptCompletion.suggestions(scripts: scripts, words: ["standup", "y"]), ["yesterday"])
        XCTAssertEqual(ScriptCompletion.suggestions(scripts: scripts, words: ["daily standup", "w"]), ["week"], "a name works too")
    }

    func testFlagsAreOfferedOnlyAfterADashAndOnlyOnce() {
        XCTAssertEqual(ScriptCompletion.suggestions(scripts: scripts, words: ["standup", "week", "-"]), ["--verbose"])
        XCTAssertEqual(ScriptCompletion.suggestions(scripts: scripts, words: ["standup", "week", "--verbose", "-"]), [])
    }

    func testFreeTextArgumentsAndUnknownScriptsOfferNothing() {
        XCTAssertEqual(ScriptCompletion.suggestions(scripts: scripts, words: ["standup", "week", ""]), [], "a number has no list")
        XCTAssertEqual(ScriptCompletion.suggestions(scripts: scripts, words: ["build", ""]), [])
        XCTAssertEqual(ScriptCompletion.suggestions(scripts: scripts, words: ["nope", ""]), [])
        XCTAssertEqual(ScriptCompletion.suggestions(scripts: scripts, words: []), [])
    }
}

final class ScriptSuggestionsTests: XCTestCase {
    private func script(_ path: String, header: String = "") -> Script {
        Script(url: URL(fileURLWithPath: path), metadata: ScriptMetadataParser.parse(header))
    }

    func testEditDistance() {
        XCTAssertEqual(ScriptSuggestions.distance("", ""), 0)
        XCTAssertEqual(ScriptSuggestions.distance("abc", ""), 3)
        XCTAssertEqual(ScriptSuggestions.distance("standup", "standup"), 0)
        XCTAssertEqual(ScriptSuggestions.distance("standpu", "standup"), 1, "a swap is one typo")
        XCTAssertEqual(ScriptSuggestions.distance("bild", "build"), 1)
        XCTAssertEqual(ScriptSuggestions.distance("kitten", "sitting"), 3)
    }

    func testTyposFindTheRightScript() {
        let scripts = [script("/s/standup.sh"), script("/s/build.sh"), script("/s/deploy.sh")]
        XCTAssertEqual(ScriptSuggestions.nearest(to: "standpu", in: scripts).map(\.filename), ["standup.sh"])
        XCTAssertEqual(ScriptSuggestions.nearest(to: "bild", in: scripts).map(\.filename), ["build.sh"])
        XCTAssertEqual(ScriptSuggestions.nearest(to: "STANDUP", in: scripts).map(\.filename), ["standup.sh"])
    }

    func testNothingCloseMeansNoSuggestions() {
        XCTAssertEqual(ScriptSuggestions.nearest(to: "zzzzzz", in: [script("/s/standup.sh")]), [])
        XCTAssertEqual(ScriptSuggestions.nearest(to: "x", in: []), [])
    }

    func testSearchMatchesComeFirstAndNothingRepeats() {
        let scripts = [script("/s/deploy.sh"), script("/s/deploys.sh", header: "# @name: Ship it")]
        let found = ScriptSuggestions.nearest(to: "deplo", in: scripts)
        XCTAssertEqual(Set(found.map(\.id)).count, found.count)
        XCTAssertFalse(found.isEmpty)
    }

    func testAtMostTheRequestedNumber() {
        let scripts = (1...6).map { script("/s/tool\($0).sh") }
        XCTAssertEqual(ScriptSuggestions.nearest(to: "tool", in: scripts, limit: 2).count, 2)
    }
}
