@testable import ScriptRunnerBarCLI
import XCTest

final class CLIContextTests: XCTestCase {
    func testTheAppsOwnDomainIsReadAsStandardSoFoundationHasNothingToWarnAbout() {
        let key = "srb-test-\(UUID().uuidString)"
        let own = CLIContext.defaults(suite: "com.example.app", bundleIdentifier: "com.example.app")
        own.set("same data", forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }
        XCTAssertEqual(UserDefaults.standard.string(forKey: key), "same data", "it is the very same store")
    }

    func testAnotherSuiteStaysApartFromTheStandardOne() {
        let key = "srb-test-\(UUID().uuidString)"
        let suite = "srb-tests-\(UUID().uuidString)"
        let other = CLIContext.defaults(suite: suite, bundleIdentifier: "com.example.app")
        defer { other.removePersistentDomain(forName: suite) }
        other.set("kept apart", forKey: key)
        XCTAssertEqual(other.string(forKey: key), "kept apart")
        XCTAssertNil(UserDefaults.standard.string(forKey: key))
    }

    func testWithNoBundleAtAllTheNamedSuiteIsUsed() {
        let key = "srb-test-\(UUID().uuidString)"
        let suite = "srb-tests-\(UUID().uuidString)"
        let named = CLIContext.defaults(suite: suite, bundleIdentifier: nil)
        defer { named.removePersistentDomain(forName: suite) }
        named.set("in the suite", forKey: key)
        XCTAssertNil(UserDefaults.standard.string(forKey: key))
    }
}
