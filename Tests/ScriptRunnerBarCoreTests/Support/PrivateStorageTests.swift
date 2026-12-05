@testable import ScriptRunnerBarCore
import XCTest

final class PrivateStorageTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("srb-private-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
    }

    private func mode(_ url: URL) throws -> Int {
        try (FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int) ?? -1
    }

    func testNewFoldersAndFilesAreForYouAlone() throws {
        let folder = root.appendingPathComponent("a/b")
        try PrivateStorage.createDirectory(folder)
        let file = folder.appendingPathComponent("x.json")
        try PrivateStorage.write(Data("secret".utf8), to: file)
        XCTAssertEqual(try mode(folder), 0o700)
        XCTAssertEqual(try mode(file), 0o600)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "secret")
    }

    func testAFolderMadeLooselyByAnEarlierVersionIsTightened() throws {
        let folder = root.appendingPathComponent("old")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        try PrivateStorage.createDirectory(folder)
        XCTAssertEqual(try mode(folder), 0o700)
    }

    func testFoldersAroundItAreLeftAsTheyWere() throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
        try PrivateStorage.createDirectory(root.appendingPathComponent("inside"))
        XCTAssertEqual(try mode(root), 0o755)
    }

    func testSavedRunOutputIsKeptPrivate() throws {
        let store = RunLogStore(root: root.appendingPathComponent("Logs"))
        let log = try store.save(output: "token=abc", scriptPath: "/tmp/s.sh", outcome: .success, duration: 1)
        XCTAssertEqual(try mode(log.url), 0o600)
        XCTAssertEqual(try mode(log.url.deletingLastPathComponent()), 0o700)
    }

    func testSavedScriptHistoryIsKeptPrivate() throws {
        let store = VersionStore(root: root.appendingPathComponent("Versions"))
        let version = try XCTUnwrap(store.record("echo hi", for: "/tmp/s.sh"))
        XCTAssertEqual(try mode(version.url), 0o600)
        XCTAssertEqual(try mode(version.url.deletingLastPathComponent()), 0o700)
    }
}
