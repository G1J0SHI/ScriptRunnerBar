@testable import ScriptRunnerBarCore
import XCTest

final class AppVersionTests: XCTestCase {
    func testTheVersionConstantMatchesInfoPlist() throws {
        let plist = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Info.plist")
        let info = try XCTUnwrap(NSDictionary(contentsOf: plist), "Info.plist not found at \(plist.path)")
        XCTAssertEqual(AppVersion.current, info["CFBundleShortVersionString"] as? String)
    }
}
