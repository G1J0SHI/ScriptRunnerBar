@testable import ScriptRunnerBarCore
import XCTest

final class PreferenceStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!
    private var store: PreferenceStore!

    override func setUp() {
        super.setUp()
        // An isolated suite so tests never touch the real user's settings.
        suiteName = "srb-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        store = PreferenceStore(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testTheLastSeenBuiltInVersionStartsEmptyAndRoundTrips() {
        XCTAssertNil(store.seenBuiltInVersion)
        store.seenBuiltInVersion = "3.0.0"
        XCTAssertEqual(PreferenceStore(defaults: defaults).seenBuiltInVersion, "3.0.0")
        store.seenBuiltInVersion = nil
        XCTAssertNil(store.seenBuiltInVersion)
    }

    func testDefaultsToHomeScriptsFolder() {
        XCTAssertEqual(store.scriptsDirectory, PreferenceStore.defaultScriptsDirectory)
    }

    func testPersistsChosenDirectory() {
        let chosen = URL(fileURLWithPath: "/tmp/custom-scripts", isDirectory: true)
        store.scriptsDirectory = chosen

        let reloaded = PreferenceStore(defaults: defaults)
        XCTAssertEqual(reloaded.scriptsDirectory.path, chosen.path)
    }

    func testArgumentsDefaultToEmpty() {
        XCTAssertEqual(store.arguments(for: "/tmp/a.sh"), "")
    }

    func testPersistsArgumentsPerScriptPath() {
        store.setArguments("--verbose", for: "/tmp/a.sh")
        store.setArguments("--quiet", for: "/tmp/b.sh")

        let reloaded = PreferenceStore(defaults: defaults)
        XCTAssertEqual(reloaded.arguments(for: "/tmp/a.sh"), "--verbose")
        XCTAssertEqual(reloaded.arguments(for: "/tmp/b.sh"), "--quiet")
    }

    func testClearingArgumentsRemovesTheKeyEntirely() {
        store.setArguments("--verbose", for: "/tmp/a.sh")
        store.setArguments("", for: "/tmp/a.sh")

        XCTAssertEqual(store.arguments(for: "/tmp/a.sh"), "")
        XCTAssertNil(defaults.object(forKey: PreferenceStore.argumentsKey(for: "/tmp/a.sh")))
    }

    func testPersistsFavorites() {
        XCTAssertEqual(store.favorites, [])
        store.favorites = ["/tmp/a.sh", "/tmp/b.sh"]

        XCTAssertEqual(PreferenceStore(defaults: defaults).favorites, ["/tmp/a.sh", "/tmp/b.sh"])
    }

    func testPersistsRunHistory() {
        var history = RunHistory()
        history.record(RunRecord(scriptID: "/tmp/a.sh", outcome: .failure(exitCode: 3), duration: 2))
        store.runHistory = history

        XCTAssertEqual(PreferenceStore(defaults: defaults).runHistory, history)
    }

    func testCorruptRunHistoryStartsFresh() {
        defaults.set(Data("not json".utf8), forKey: "runHistory")
        XCTAssertEqual(store.runHistory, RunHistory())
    }

    func testNoBuiltInsAreShownUntilChosen() {
        XCTAssertEqual(store.shownBuiltIns, [], "nothing appears on its own")
    }

    func testPersistsChosenBuiltIns() {
        store.shownBuiltIns = ["Git/git-dashboard.sh"]

        XCTAssertEqual(PreferenceStore(defaults: defaults).shownBuiltIns, ["Git/git-dashboard.sh"])
    }

    func testChoosingNoBuiltInsSticks() {
        store.shownBuiltIns = ["Git/git-dashboard.sh"]
        store.shownBuiltIns = []

        XCTAssertEqual(PreferenceStore(defaults: defaults).shownBuiltIns, [])
    }

    func testOnboardingIsPendingUntilCompleted() {
        XCTAssertFalse(store.hasCompletedOnboarding)
        store.hasCompletedOnboarding = true
        XCTAssertTrue(PreferenceStore(defaults: defaults).hasCompletedOnboarding)
    }

    func testGlobalHotKeyIsOnUntilTurnedOff() {
        XCTAssertTrue(store.isGlobalHotKeyEnabled)
        store.isGlobalHotKeyEnabled = false
        XCTAssertFalse(PreferenceStore(defaults: defaults).isGlobalHotKeyEnabled)
    }
}
