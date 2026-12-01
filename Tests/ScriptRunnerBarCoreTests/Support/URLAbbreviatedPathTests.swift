@testable import ScriptRunnerBarCore
import XCTest

final class URLAbbreviatedPathTests: XCTestCase {
    func testTheHomeFolderReadsAsATilde() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        XCTAssertEqual(home.appendingPathComponent("Scripts").abbreviatedPath, "~/Scripts")
        XCTAssertEqual(home.abbreviatedPath, "~")
    }

    func testPathsOutsideHomeAreUnchanged() {
        XCTAssertEqual(URL(fileURLWithPath: "/tmp/a b.sh").abbreviatedPath, "/tmp/a b.sh")
    }
}
