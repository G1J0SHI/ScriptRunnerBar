@testable import ScriptRunnerBarCore
import XCTest

/// Built-ins run the way the app's form runs them: the command line comes from their own `@arg` lines.
/// Scripts that write to the clipboard are only run down their failure paths, so the suite never touches it.
@MainActor
final class FormArgumentTests: XCTestCase {
    private func fromForm(_ filename: String, _ values: [String: String]) throws -> FinishedRun {
        let tool = try XCTUnwrap(Toolbox.scripts.first { $0.filename == filename }, "no built-in named \(filename)")
        let line = try ArgumentCommandLine.build(for: tool.metadata.arguments, values: values)
        return try runBuiltIn(filename, rawArguments: line)
    }

    func testTheRegexFlagsComeFromTheFormsToggles() throws {
        let plain = try fromForm("regex-test.py", ["pattern": "abc", "text": "ABC abc"])
        let folded = try fromForm("regex-test.py", ["pattern": "abc", "text": "ABC abc", "ignore-case": "true"])
        XCTAssertEqual(folded.outcome, .success, folded.output)
        XCTAssertTrue(folded.output.contains("ignore case"), folded.output)
        XCTAssertFalse(plain.output.contains("ignore case"), plain.output)
        XCTAssertNotEqual(plain.output, folded.output, "the toggle changes what matches")
    }

    func testASkippedOptionalInTheMiddleStillLeavesTheTextInPlace() throws {
        let run = try fromForm("convert-case.py", ["text": "parseHTTPResponse"])
        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("parse_http_response"), run.output)
    }

    func testEncodeDecodeFromTheFormFailsCleanlyOnTextItCannotRead() throws {
        XCTAssertEqual(try fromForm("encode-decode.py", ["action": "decode", "text": "@@@"]).outcome, .failure(exitCode: 1))
    }

    func testKillPortTakesSeveralPortsInOneFieldWithCommas() throws {
        let first = try closedPort(), second = try closedPort()
        let run = try fromForm("kill-port.sh", ["ports": "\(first), \(second)"])
        XCTAssertFalse(run.output.contains("Which port"), "both ports were read:\n\(run.output)")
        XCTAssertTrue(run.output.contains("\(first)") && run.output.contains("\(second)"), run.output)
        XCTAssertTrue(run.output.contains("of 2 port(s) freed"), run.output)
        XCTAssertEqual(try fromForm("kill-port.sh", ["ports": "banana"]).outcome, .failure(exitCode: 64))
    }

    func testPasswordRefusesBadStylesAndLengthsBeforeCopyingAnything() throws {
        let tool = try XCTUnwrap(Toolbox.scripts.first { $0.filename == "password.sh" })
        XCTAssertThrowsError(try ArgumentCommandLine.build(for: tool.metadata.arguments, values: ["style": "bogus"]), "the form can't offer it")
        XCTAssertEqual(try runBuiltIn("password.sh", ["bogus"]).outcome, .failure(exitCode: 64), "typed in a terminal, the script still checks")
        XCTAssertEqual(try fromForm("password.sh", ["style": "characters", "length": "4"]).outcome, .failure(exitCode: 64))
        XCTAssertEqual(try fromForm("password.sh", ["style": "words", "length": "2"]).outcome, .failure(exitCode: 64))
    }

    func testQRCodeTakesTextFromTheForm() throws {
        let run = try fromForm("qr-code.sh", ["text": "https://example.com"])
        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("█") || run.output.contains("▀") || run.output.contains("▄"), "a code is drawn:\n\(run.output)")
    }

    func testBulkRenamePreviewsFirstAndTreatsAnEmptyReplacementAsRemoval() throws {
        let fixture = try ScriptFixture()
        try fixture.makeFile("IMG_1.jpg", contents: "a", executable: false)
        try fixture.makeFile("IMG_2.jpg", contents: "b", executable: false)
        let values = ["folder": fixture.directory.path, "pattern": "IMG_"]

        let preview = try fromForm("bulk-rename.py", values)
        XCTAssertEqual(preview.outcome, .success, preview.output)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.directory.appendingPathComponent("IMG_1.jpg").path), "a preview renames nothing")

        let applied = try fromForm("bulk-rename.py", values.merging(["apply": "true"]) { $1 })
        XCTAssertEqual(applied.outcome, .success, applied.output)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.directory.appendingPathComponent("1.jpg").path), applied.output)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.directory.appendingPathComponent("IMG_1.jpg").path))
    }

    func testServeFolderRefusesAMissingFolderEvenWithTheFormsDefaults() throws {
        XCTAssertEqual(try fromForm("serve-folder.sh", ["folder": "/no/such/folder"]).outcome, .failure(exitCode: 64))
    }

    // MARK: - Code folders: where your repos live is a setting, not an assumption

    private func makeRepo(named name: String, in folder: URL) throws {
        let repo = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        try runGit(["init", "-q", "."], in: repo)
    }

    func testAScriptThatScansForReposUsesTheCodeFoldersFromSettings() throws {
        let fixture = try ScriptFixture()
        let elsewhere = fixture.directory.appendingPathComponent("some odd place/with spaces")
        try makeRepo(named: "my-service", in: elsewhere)
        let environment = UserEnvironment(codeFolders: [elsewhere.path])

        let run = try runBuiltIn("git-dashboard.sh", rawArguments: "", environment: environment)

        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("my-service"), "a repo outside the usual folders was found:\n\(run.output)")
    }

    func testAnEmptyCodeFoldersSettingChangesNothingAboutTheEnvironment() {
        XCTAssertNil(UserEnvironment().applying(to: [:])[UserEnvironment.codeFoldersVariable])
        let set = UserEnvironment(codeFolders: [" ~/Work ", "", "/srv/code"]).applying(to: [:], home: "/Users/me")
        XCTAssertEqual(set[UserEnvironment.codeFoldersVariable], "/Users/me/Work:/srv/code")
    }

    func testPreferencesSavedBeforeCodeFoldersExistedStillLoad() throws {
        let old = Data(#"{"extraPath":["/opt/tools/bin"],"variables":{"A":"b"}}"#.utf8)
        let decoded = try JSONDecoder().decode(UserEnvironment.self, from: old)
        XCTAssertEqual(decoded, UserEnvironment(extraPath: ["/opt/tools/bin"], variables: ["A": "b"]))
        let again = try JSONDecoder().decode(UserEnvironment.self, from: JSONEncoder().encode(UserEnvironment(codeFolders: ["~/x"])))
        XCTAssertEqual(again.codeFolders, ["~/x"])
    }

    func testTheRepoPickerSearchesTheChosenFoldersOrElseTheUsualOnes() throws {
        let home = try ScriptFixture()
        try makeRepo(named: "app", in: home.directory.appendingPathComponent("Documents/GitHub"))
        try makeRepo(named: "tool", in: home.directory.appendingPathComponent("elsewhere"))

        let usual = RepoDiscovery.repos(under: RepoDiscovery.roots(for: UserEnvironment(), home: home.directory))
        XCTAssertEqual(usual.map(\.lastPathComponent), ["app"], "Documents/GitHub is one of the usual places; 'elsewhere' is not")
        let chosen = RepoDiscovery.repos(under: RepoDiscovery.roots(for: UserEnvironment(codeFolders: ["~/elsewhere"]), home: home.directory))
        XCTAssertEqual(chosen.map(\.lastPathComponent), ["tool"], "a chosen folder replaces the usual places")
    }

    func testClipboardHistoryCopyNeedsAnEntry() throws {
        XCTAssertEqual(try fromForm("clipboard-history.sh", ["action": "copy"]).outcome, .failure(exitCode: 64))
    }
}
