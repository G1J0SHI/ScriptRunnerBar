@testable import ScriptRunnerBarCore
import XCTest

/// The ⌘P palette: finds anything you could run, listed or not, without making you set it up first.
final class QuickRunTests: XCTestCase {
    private func history(_ ids: [String]) -> RunHistory {
        RunHistory(records: ids.map { RunRecord(scriptID: $0, outcome: .success, duration: 1) })
    }

    private func builtIn(_ filename: String) throws -> ToolboxScript {
        try XCTUnwrap(Toolbox.scripts.first { $0.filename == filename })
    }

    func testItFindsBuiltInsThatAreNotInTheListYet() throws {
        let quick = QuickRun(listed: [])
        let found = quick.results(for: "format json")

        let hit = try XCTUnwrap(found.first, "nothing found")
        XCTAssertEqual(hit.builtIn?.filename, "format-json.py")
        XCTAssertFalse(quick.isListed(hit), "running it would add it to the list first")
    }

    func testABuiltInAlreadyListedIsNotOfferedTwice() throws {
        let tool = try builtIn("format-json.py")
        let listed = Toolbox.runnableScripts(showing: [tool.id])
        let quick = QuickRun(listed: listed)

        let matches = quick.results(for: "format-json").filter { $0.builtIn?.filename == "format-json.py" }
        XCTAssertEqual(matches.count, 1)
        XCTAssertTrue(try quick.isListed(XCTUnwrap(matches.first)))
    }

    func testInitialsFindScriptsTheWayTheListFilterDoes() {
        let found = QuickRun(listed: []).results(for: "gst")
        XCTAssertTrue(found.prefix(3).contains { $0.builtIn?.filename == "git-standup.sh" }, found.prefix(3).map(\.displayName).description)
    }

    func testYourOwnScriptsAreSearchedAndAScriptThatCannotRunIsNot() throws {
        let fixture = try ScriptFixture()
        let runnable = try Script(url: fixture.makeFile("deploy-staging.sh"))
        let notExecutable = try Script(url: fixture.makeFile("deploy-notes.sh", executable: false), isExecutable: false)
        let quick = QuickRun(listed: [runnable, notExecutable])

        let found = quick.results(for: "deploy")
        XCTAssertTrue(found.contains { $0.id == runnable.id })
        XCTAssertFalse(found.contains { $0.id == notExecutable.id }, "Return would only make it executable, not run it")
    }

    func testWithNothingTypedItShowsWhatYouRanLastThenFavorites() throws {
        let timer = try builtIn("timer.sh"), uuid = try builtIn("uuid.sh"), qr = try builtIn("qr-code.sh")
        let quick = QuickRun(listed: [])

        let shown = quick.results(
            for: "  ", history: history([uuid.scriptID, timer.scriptID, uuid.scriptID]), favorites: [qr.scriptID, timer.scriptID]
        )

        XCTAssertEqual(shown.map(\.id), [uuid.scriptID, timer.scriptID, qr.scriptID].map(\.self), "recent first, no repeats, favorites after")
    }

    func testWithNoHistoryAndNoFavoritesThereAreNoSuggestions() {
        XCTAssertEqual(QuickRun(listed: []).results(for: ""), [])
    }

    func testSuggestionsAndResultsAreCapped() {
        let many = Toolbox.scripts.prefix(20).map(\.scriptID)
        let quick = QuickRun(listed: [])
        XCTAssertEqual(quick.results(for: "", history: history(many)).count, QuickRun.emptyQueryLimit)
        XCTAssertLessThanOrEqual(quick.results(for: "e").count, QuickRun.resultLimit)
    }

    func testAScriptYouRanOftenOutranksAnEquallyGoodMatch() throws {
        let sorted = try builtIn("sort-lines.py")
        let plain = QuickRun(listed: []).results(for: "sort").map(\.id)
        let boosted = QuickRun(listed: []).results(for: "sort", history: history(Array(repeating: sorted.scriptID, count: 5))).map(\.id)
        XCTAssertEqual(boosted.first, sorted.scriptID)
        XCTAssertEqual(Set(plain), Set(boosted), "history reorders, it never hides")
    }
}
