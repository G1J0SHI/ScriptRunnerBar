@testable import ScriptRunnerBarCore
import XCTest

final class ScriptSourceTests: XCTestCase {
    func testSavingKeepsTheScriptExecutable() throws {
        let fixture = try ScriptFixture()
        let script = try fixture.makeScript("run.sh", "#!/bin/zsh\necho one")
        let loaded = try script.loadSource()
        XCTAssertEqual(loaded.text, "#!/bin/zsh\necho one")

        try script.saveSource("#!/bin/zsh\necho two", loadedAt: loaded.modifiedAt)

        XCTAssertEqual(try script.loadSource().text, "#!/bin/zsh\necho two")
        let permissions = try FileManager.default.attributesOfItem(atPath: script.url.path)[.posixPermissions] as? Int
        XCTAssertEqual(permissions.map { $0 & 0o111 }, 0o111, "still executable after an atomic save")
    }

    func testRefusesToOverwriteEditsMadeElsewhereUnlessTold() throws {
        let fixture = try ScriptFixture()
        let script = try fixture.makeScript("run.sh", "#!/bin/zsh\necho one")
        let loaded = try script.loadSource()
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: script.url.path)

        XCTAssertThrowsError(try script.saveSource("mine", loadedAt: loaded.modifiedAt)) {
            XCTAssertEqual($0 as? Script.SourceError, .changedOnDisk)
        }
        XCTAssertEqual(try script.loadSource().text, "#!/bin/zsh\necho one", "nothing was written")
        XCTAssertNoThrow(try script.saveSource("mine", loadedAt: loaded.modifiedAt, overwritingChanges: true))
        XCTAssertEqual(try script.loadSource().text, "mine")
    }

    func testBuiltInsAreReadOnlyButReadable() throws {
        let tool = try XCTUnwrap(Toolbox.scripts.first)
        let script = Script(builtIn: tool, cachedIn: URL(fileURLWithPath: "/tmp/c"))
        XCTAssertFalse(script.canEditSource)
        XCTAssertEqual(try script.loadSource().text, tool.contents)
        XCTAssertThrowsError(try script.saveSource("x", loadedAt: nil)) {
            XCTAssertEqual($0 as? Script.SourceError, .readOnly)
        }
    }

    func testBinaryFilesAreNotShownAsText() throws {
        let fixture = try ScriptFixture()
        let script = try fixture.makeScript("blob.sh", "")
        try Data([0xFF, 0xFE, 0x00, 0x80]).write(to: script.url)
        XCTAssertThrowsError(try script.loadSource()) { XCTAssertEqual($0 as? Script.SourceError, .notText) }
    }
}
