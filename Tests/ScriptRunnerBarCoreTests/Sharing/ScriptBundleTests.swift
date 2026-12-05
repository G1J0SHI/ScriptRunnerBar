@testable import ScriptRunnerBarCore
import XCTest

final class ScriptBundleTests: XCTestCase {
    private var root: URL!
    private var other: URL!

    override func setUpWithError() throws {
        let base = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("srb-bundle-\(UUID().uuidString)")
        root = base.appendingPathComponent("source")
        other = base.appendingPathComponent("target")
        for folder in [root, other].compactMap(\.self) { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root.deletingLastPathComponent())
    }

    @discardableResult
    private func write(_ path: String, _ text: String, in folder: URL? = nil, executable: Bool = false) throws -> URL {
        let url = (folder ?? root).appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: executable ? 0o755 : 0o644], ofItemAtPath: url.path)
        return url
    }

    private func mode(_ path: String, in folder: URL? = nil) throws -> Int {
        try (FileManager.default.attributesOfItem(atPath: (folder ?? other).appendingPathComponent(path).path)[.posixPermissions] as? Int) ?? 0
    }

    private func read(_ path: String, in folder: URL? = nil) -> String? {
        try? String(contentsOf: (folder ?? other).appendingPathComponent(path), encoding: .utf8)
    }

    private func bundle(_ files: [(String, String)]) -> ScriptBundle {
        ScriptBundle(files: files.map { ScriptBundle.File(path: $0.0, executable: false, text: $0.1, base64: nil) })
    }

    // MARK: - Round trip

    func testScriptsAndHelpersSurviveARoundTripWithTheirModes() throws {
        try write("Git/standup.sh", "#!/bin/zsh\necho standup\n", executable: true)
        try write(".lib.sh", "helper() { :; }\n")
        try write("notes.txt", "plain\n")
        let export = try ScriptBundle.export(from: root)
        XCTAssertEqual(export.bundle.files.map(\.path), [".lib.sh", "Git/standup.sh", "notes.txt"], "hidden helper files come too")

        let decoded = try ScriptBundle.decode(export.bundle.encoded())
        let report = try decoded.install(into: other)
        XCTAssertEqual(Set(report.added), [".lib.sh", "Git/standup.sh", "notes.txt"])
        XCTAssertEqual(read("Git/standup.sh"), "#!/bin/zsh\necho standup\n")
        XCTAssertEqual(try mode("Git/standup.sh"), 0o755)
        XCTAssertEqual(try mode("notes.txt"), 0o644)
    }

    func testBinaryFilesRoundTripToo() throws {
        let bytes = Data([0xFF, 0xFE, 0x00, 0x80, 0x01])
        try bytes.write(to: root.appendingPathComponent("blob.bin"))
        let export = try ScriptBundle.export(from: root)
        XCTAssertNotNil(export.bundle.files.first?.base64)
        try ScriptBundle.decode(export.bundle.encoded()).install(into: other)
        XCTAssertEqual(try Data(contentsOf: other.appendingPathComponent("blob.bin")), bytes)
    }

    func testTheFileIsReadableTextWithTheScriptsInIt() throws {
        try write("a.sh", "echo hello-world\n")
        let text = try String(decoding: ScriptBundle.export(from: root).bundle.encoded(), as: UTF8.self)
        XCTAssertTrue(text.contains("echo hello-world"))
        XCTAssertTrue(text.contains("scriptrunnerbar-bundle"))
    }

    func testOnlyTheChosenFoldersAreExported() throws {
        try write("Git/a.sh", "a")
        try write("Work/b.sh", "b")
        try write("top.sh", "t")
        XCTAssertEqual(try ScriptBundle.export(from: root, onlyUnder: ["Git"]).bundle.files.map(\.path), ["Git/a.sh"])
        XCTAssertEqual(try ScriptBundle.export(from: root, onlyUnder: ["Git", "Work"]).bundle.files.count, 2)
    }

    func testGitFoldersLinksAndHugeFilesAreLeftOut() throws {
        try write(".git/config", "x")
        try write("node_modules/pkg/index.js", "x")
        try write("keep.sh", "x")
        try Data(count: 1_100_000).write(to: root.appendingPathComponent("huge.bin"))
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link.sh"), withDestinationURL: root.appendingPathComponent("keep.sh"))
        try write(".DS_Store", "x")
        let export = try ScriptBundle.export(from: root)
        XCTAssertEqual(export.bundle.files.map(\.path), ["keep.sh"])
        XCTAssertTrue(export.skipped.contains { $0.contains("huge.bin") && $0.contains("1 MB") })
        XCTAssertTrue(export.skipped.contains { $0.contains("link.sh") })
    }

    // MARK: - Secrets

    func testHardCodedSecretsAreFlaggedByLineWithoutRevealingThem() throws {
        try write("deploy.sh", """
        #!/bin/zsh
        echo start
        API_TOKEN="abcd1234efgh5678ijkl"
        export GH=ghp_abcdefghijklmnopqrstuvwxyz0123456789
        echo done
        """)
        try write("key.sh", "-----BEGIN RSA PRIVATE KEY-----\n")
        try write("fine.sh", "token=$1\npassword_hint=\"short\"\n# api_key = \"$API_KEY\"\n")
        let warnings = try ScriptBundle.export(from: root).warnings
        XCTAssertEqual(warnings.map { "\($0.path):\($0.line)" }.sorted(), ["deploy.sh:3", "deploy.sh:4", "key.sh:1"])
    }

    func testReferencesToSecretsAreNotMistakenForSecrets() {
        let text = """
        # @secret API_TOKEN
        curl -H "Authorization: Bearer $API_TOKEN" https://example.com
        password=$(security find-generic-password -s x -w)
        token="${TOKEN:?need a token}"
        """
        XCTAssertEqual(ScriptBundle.secretLines(in: text), [])
    }

    // MARK: - Untrusted bundles

    func testPathsThatEscapeAreRefusedBeforeAnythingIsWritten() throws {
        let hostile = ["../escape.sh", "/etc/evil", "~/evil", "a/../../b", "a//b", "./x", "", "a\\b", "..", "Git/.."]
        for path in hostile {
            let data = try bundle([("fine.sh", "ok"), (path, "bad")]).encoded()
            XCTAssertThrowsError(try ScriptBundle.decode(data), path) { XCTAssertEqual($0 as? BundleError, .unsafePath(path)) }
        }
        XCTAssertNil(read("fine.sh"), "nothing was installed")
        XCTAssertThrowsError(try bundle([("../x", "y")]).install(into: other), "install checks again, in case a bundle was built by hand")
        XCTAssertFalse(FileManager.default.fileExists(atPath: other.deletingLastPathComponent().appendingPathComponent("x").path))
    }

    func testAFolderThatIsReallyALinkOutsideCannotBeWrittenThrough() throws {
        let outside = other.deletingLastPathComponent().appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: other.appendingPathComponent("Git"), withDestinationURL: outside)
        XCTAssertThrowsError(try bundle([("Git/evil.sh", "x")]).install(into: other)) { XCTAssertEqual($0 as? BundleError, .unsafePath("Git/evil.sh")) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: outside.appendingPathComponent("evil.sh").path))
    }

    func testOneBadPathAddsNothingEvenWhenGoodFilesComeFirst() throws {
        let outside = other.deletingLastPathComponent().appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: other.appendingPathComponent("Git"), withDestinationURL: outside)
        XCTAssertThrowsError(try bundle([("first.sh", "a"), ("second.sh", "b"), ("Git/evil.sh", "x")]).install(into: other))
        XCTAssertFalse(FileManager.default.fileExists(atPath: other.appendingPathComponent("first.sh").path), "all or nothing")
        XCTAssertFalse(FileManager.default.fileExists(atPath: other.appendingPathComponent("second.sh").path))
    }

    func testAFileThatIsALinkIsNeverFollowedOrReplaced() throws {
        let target = try write("precious.txt", "keep me", in: other.deletingLastPathComponent())
        try FileManager.default.createSymbolicLink(at: other.appendingPathComponent("a.sh"), withDestinationURL: target)
        let report = try bundle([("a.sh", "overwritten")]).install(into: other, conflicts: .overwrite)
        XCTAssertEqual(report.skipped, ["a.sh"])
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "keep me")
    }

    func testAModeCannotAskForMoreThanExecutable() throws {
        var file = ScriptBundle.File(path: "a.sh", executable: true, text: "x", base64: nil)
        file.executable = true
        try ScriptBundle(files: [file]).install(into: other)
        XCTAssertEqual(try mode("a.sh"), 0o755, "never setuid or group-writable")
    }

    func testNotABundleAndNewerVersionsAreSaidPlainly() throws {
        XCTAssertThrowsError(try ScriptBundle.decode(Data("hello".utf8))) { XCTAssertEqual($0 as? BundleError, .notABundle) }
        XCTAssertThrowsError(try ScriptBundle.decode(Data(#"{"format":"something-else","version":1,"files":[]}"#.utf8))) {
            XCTAssertEqual($0 as? BundleError, .notABundle)
        }
        var future = bundle([])
        future.version = 99
        XCTAssertThrowsError(try ScriptBundle.decode(future.encoded())) { XCTAssertEqual($0 as? BundleError, .newerVersion(99)) }
    }

    // MARK: - Installing

    func testYourFilesAreNotReplacedUnlessYouSay() throws {
        try write("a.sh", "mine", in: other)
        try write("same.sh", "same", in: other)
        let incoming = bundle([("a.sh", "theirs"), ("same.sh", "same"), ("new.sh", "new")])

        let first = try incoming.install(into: other)
        XCTAssertEqual(first, ScriptBundle.Report(added: ["new.sh"], replaced: [], unchanged: ["same.sh"], skipped: ["a.sh"]))
        XCTAssertEqual(read("a.sh"), "mine")

        let second = try incoming.install(into: other, conflicts: .overwrite)
        XCTAssertEqual(second.replaced, ["a.sh"])
        XCTAssertEqual(read("a.sh"), "theirs")
    }

    func testADryRunReportsAndChangesNothing() throws {
        try write("a.sh", "mine", in: other)
        let report = try bundle([("a.sh", "theirs"), ("new.sh", "n")]).install(into: other, conflicts: .overwrite, dryRun: true)
        XCTAssertEqual(report.added, ["new.sh"])
        XCTAssertEqual(report.replaced, ["a.sh"])
        XCTAssertEqual(read("a.sh"), "mine")
        XCTAssertNil(read("new.sh"))
    }

    func testImportingTwiceChangesNothingTheSecondTime() throws {
        let incoming = bundle([("a/b/c.sh", "x"), ("d.sh", "y")])
        XCTAssertEqual(try incoming.install(into: other).added.count, 2)
        let again = try incoming.install(into: other)
        XCTAssertEqual(again, ScriptBundle.Report(added: [], replaced: [], unchanged: ["a/b/c.sh", "d.sh"], skipped: []))
    }
}
