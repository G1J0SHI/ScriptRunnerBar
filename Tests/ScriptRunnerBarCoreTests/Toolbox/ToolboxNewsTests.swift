@testable import ScriptRunnerBarCore
import XCTest

final class ToolboxNewsTests: XCTestCase {
    private func id(of name: String) throws -> String {
        try XCTUnwrap(Toolbox.scripts.first { $0.name == name }, "no built-in named \(name)").id
    }

    func testSomeoneWhoNeverLookedSeesEverythingAddedAfter210AsNew() throws {
        let new = Toolbox.newScripts(since: nil)
        let examples = ["Sort and Dedupe Lines", "Port Check", "PATH Inspector", "Git Reflog", "Date Calculator", "Explain Cron",
                        "Docker Status", "Recent Crash Reports", "Folder Tree", "Timer", "HTTP Timing", "JSON to Types",
                        "App Inventory", "Who Knows This Code"]
        for name in examples {
            XCTAssertTrue(try new.contains(id(of: name)), "\(name) arrived in 3.0")
        }
    }

    func testOlderBuiltInsAreNeverNew() throws {
        let new = Toolbox.newScripts(since: nil)
        for name in ["Git Dashboard", "Kill Port", "Format JSON", "Mac Health", "Generate UUID"] {
            XCTAssertFalse(try new.contains(id(of: name)), "\(name) predates 3.0")
        }
    }

    func testNothingIsNewOnceTheLatestReleaseHasBeenSeen() {
        XCTAssertTrue(Toolbox.newScripts(since: Toolbox.latestAdditionVersion).isEmpty)
        XCTAssertTrue(Toolbox.newScripts(since: "3.0.0").isEmpty)
    }

    func testVersionsCompareAsNumbersNotAsText() {
        XCTAssertTrue(Toolbox.newScripts(since: "10.0.0").isEmpty, "10 is later than 3, though \"10\" sorts before \"3\" as text")
        XCTAssertTrue(Toolbox.newScripts(since: "3.0.1").isEmpty)
        XCTAssertFalse(Toolbox.newScripts(since: "2.9.9").isEmpty)
        XCTAssertFalse(Toolbox.newScripts(since: "2.1.0").isEmpty)
    }

    func testEveryNewIDIsARealBuiltInAndTheCountIsWhatWeShipped() {
        let known = Set(Toolbox.scripts.map(\.id))
        let new = Toolbox.newScripts(since: nil)
        XCTAssertTrue(new.isSubset(of: known))
        XCTAssertEqual(new.count, 52, "everything 3.0 added, including the six that replaced weaker ones to stay at 100")
        XCTAssertEqual(Toolbox.scripts.count, 100)
    }
}
