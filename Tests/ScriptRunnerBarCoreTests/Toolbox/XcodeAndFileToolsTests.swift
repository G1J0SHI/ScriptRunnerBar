@testable import ScriptRunnerBarCore
import XCTest

/// The Xcode and Files tools added on the way to 100, run for real against fixtures. Simulator tools only have their
/// arguments checked: changing someone's running simulator from a test isn't acceptable.
@MainActor
final class XcodeAndFileToolsTests: XCTestCase {
    private func shell(_ arguments: [String], in folder: URL? = nil) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = arguments
        if let folder { process.currentDirectoryURL = folder }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "\(arguments)")
    }

    private func requireSimctl() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["--find", "simctl"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 { throw XCTSkip("Xcode's simctl isn't installed") }
    }

    // MARK: - Xcode

    func testXcodeInfoNamesTheSelectedTools() throws {
        let run = try runBuiltIn("xcode-info.sh")
        if run.output.contains("No developer tools are selected") { throw XCTSkip("no developer tools") }
        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("Selected"), run.output)
        XCTAssertFalse(run.output.contains("-sdk"), "SDK names, not xcodebuild's columns:\n\(run.output)")
    }

    func testSimulatorsListsDevicesAndSaysWhenAFilterMatchesNothing() throws {
        try requireSimctl()
        let none = try runBuiltIn("simulators.py", ["zz-no-such-device"])
        XCTAssertEqual(none.outcome, .failure(exitCode: 1), none.output)
        XCTAssertTrue(none.output.contains("No simulators match"), none.output)
        let all = try runBuiltIn("simulators.py")
        if all.outcome == .success { XCTAssertTrue(all.output.contains("Devices"), all.output) }
    }

    func testTheSimulatorToolsRefuseUnknownChoicesBeforeTouchingAnything() throws {
        XCTAssertEqual(try runBuiltIn("simulator-status-bar.sh", ["shiny"]).outcome, .failure(exitCode: 64))
        XCTAssertEqual(try runBuiltIn("simulator-appearance.sh", ["purple"]).outcome, .failure(exitCode: 64))
        XCTAssertEqual(try runBuiltIn("simulator-appearance.sh", ["dark", "huge"]).outcome, .failure(exitCode: 64))
    }

    /// Shaped like a real report, the compiler-generated frame on top included.
    private func crashReport(app: String, at folder: URL, name: String, age: TimeInterval = 0) throws {
        let head = #"{"app_name":"\#(app)","app_version":"2.1.0","bug_type":"309","name":"\#(app)"}"#
        let body = #"""
        {"procName":"\#(app)","procPath":"/Applications/\#(app).app/Contents/MacOS/\#(app)","faultingThread":0,
         "exception":{"type":"EXC_BREAKPOINT","signal":"SIGTRAP"},
         "usedImages":[{"name":"\#(app)","path":"/Applications/\#(app).app/Contents/MacOS/\#(app)"},{"name":"libswiftCore.dylib","path":"/usr/lib/swift/libswiftCore.dylib"}],
         "threads":[{"frames":[
           {"imageIndex":0,"symbol":"Swift runtime failure: Range requires lowerBound <= upperBound"},
           {"imageIndex":0,"symbol":"closure #1 in static MinimapModel.blocks(for:columns:)","sourceFile":"Minimap.swift","sourceLine":20},
           {"imageIndex":1,"symbol":"Collection.map"}]}]}
        """#
        let url = folder.appendingPathComponent(name)
        try (head + "\n" + body).write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: url.path)
    }

    func testCrashReportsGiveTheReasonAndTheLineInTheAppsOwnCode() throws {
        let fixture = try ScriptFixture()
        try crashReport(app: "Demo", at: fixture.directory, name: "Demo-1.ips")
        try crashReport(app: "Demo", at: fixture.directory, name: "Demo-2.ips")
        try crashReport(app: "Other", at: fixture.directory, name: "Other-1.ips")
        try crashReport(app: "Ancient", at: fixture.directory, name: "Ancient-1.ips", age: 30 * 86400)
        try fixture.makeFile("notes.txt", contents: "not a report", executable: false)

        let run = try runBuiltIn("crash-reports.py", ["", "7", fixture.directory.path])

        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("Range requires lowerBound <= upperBound"), "the runtime failure is the reason:\n\(run.output)")
        XCTAssertTrue(run.output.contains("MinimapModel.blocks(for:columns:)  Minimap.swift:20"), "the app's own frame, not the runtime's:\n\(run.output)")
        XCTAssertTrue(run.output.contains("2 crashes"), run.output)
        XCTAssertFalse(run.output.contains("Ancient"), "older than the window:\n\(run.output)")
    }

    func testCrashReportsFilterByAppAndSayWhenThereAreNone() throws {
        let fixture = try ScriptFixture()
        try crashReport(app: "Demo", at: fixture.directory, name: "Demo-1.ips")
        try crashReport(app: "Other", at: fixture.directory, name: "Other-1.ips")
        let only = try runBuiltIn("crash-reports.py", ["oth", "7", fixture.directory.path])
        XCTAssertTrue(only.output.contains("Other"), only.output)
        XCTAssertFalse(only.output.contains("Demo"), only.output)
        let none = try runBuiltIn("crash-reports.py", ["nothing-like-it", "7", fixture.directory.path])
        XCTAssertEqual(none.outcome, .success)
        XCTAssertTrue(none.output.contains("No crashes"), none.output)
        XCTAssertEqual(try runBuiltIn("crash-reports.py", ["", "0", fixture.directory.path]).outcome, .failure(exitCode: 64))
    }

    // MARK: - Files

    func testDuplicatesAreFoundByContentAndDependenciesAreSkipped() throws {
        let fixture = try ScriptFixture()
        let contents = String(repeating: "same bytes ", count: 300)
        try fixture.makeFile("a.txt", contents: contents, executable: false)
        try fixture.makeFile("sub/copy-of-a.txt", contents: contents, executable: false)
        try fixture.makeFile("node_modules/pkg/a.txt", contents: contents, executable: false)
        try fixture.makeFile("different.txt", contents: String(repeating: "other bytes", count: 300), executable: false)

        let run = try runBuiltIn("find-duplicates.py", [fixture.directory.path])

        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("× 2"), "two copies, the node_modules one not counted:\n\(run.output)")
        XCTAssertTrue(run.output.contains("sub/copy-of-a.txt"), run.output)
        XCTAssertFalse(run.output.contains("different.txt"), run.output)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.directory.appendingPathComponent("sub/copy-of-a.txt").path), "nothing deleted")
        let none = try runBuiltIn("find-duplicates.py", [fixture.directory.appendingPathComponent("sub").path])
        XCTAssertTrue(none.output.contains("No duplicates"), none.output)
    }

    func testFileInfoShowsTheChecksumQuarantineAndSignature() throws {
        let fixture = try ScriptFixture()
        let file = try fixture.makeFile("download.txt", contents: "hello world\n", executable: false)
        try shell(["xattr", "-w", "com.apple.quarantine", "0083;65a1b2c3;Safari;", file.path])

        let run = try runBuiltIn("file-info.sh", [file.path])

        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("a948904f2f0f479b8f8197694b30184b0d2ed1c1cd2a1ec0fb85d299a192a447"), run.output)
        XCTAssertTrue(run.output.contains("Quarantined by Safari on 2024-01-1"), run.output)
        let binary = try runBuiltIn("file-info.sh", ["/bin/ls"])
        XCTAssertTrue(binary.output.contains("Signed by"), binary.output)
        XCTAssertFalse(binary.output.contains("not set"), binary.output)
        XCTAssertEqual(try runBuiltIn("file-info.sh", ["/no/such/file"]).outcome, .failure(exitCode: 1))
    }

    func testRecentChangesListOnlyWhatChangedInTheWindow() throws {
        let fixture = try ScriptFixture()
        try fixture.makeFile("fresh.txt", contents: "new", executable: false)
        let old = try fixture.makeFile("old.txt", contents: "old", executable: false)
        try fixture.makeFile(".git/HEAD", contents: "ref", executable: false)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-86400)], ofItemAtPath: old.path)

        let run = try runBuiltIn("recent-changes.sh", [fixture.directory.path, "30m"])

        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("fresh.txt"), run.output)
        XCTAssertFalse(run.output.contains("old.txt"), run.output)
        XCTAssertFalse(run.output.contains("HEAD"), ".git is skipped:\n\(run.output)")
        XCTAssertTrue(run.output.contains("1 file changed"), run.output)
        XCTAssertEqual(try runBuiltIn("recent-changes.sh", [fixture.directory.path, "17:30"]).outcome, .failure(exitCode: 64))
    }

    private func makeArchive(_ name: String, in fixture: ScriptFixture, entries: [String: String]) throws -> URL {
        let url = fixture.directory.appendingPathComponent(name)
        let script = "import sys, json, zipfile\nwith zipfile.ZipFile(sys.argv[1], 'w') as z:\n"
            + "    for name, text in json.loads(sys.argv[2]).items(): z.writestr(name, text)\n"
        let json = try String(decoding: JSONSerialization.data(withJSONObject: entries), as: UTF8.self)
        try shell(["python3", "-c", script, url.path, json])
        return url
    }

    func testArchivePeekReadsAnIPAsBundleWithoutUnpacking() throws {
        let fixture = try ScriptFixture()
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
        <key>CFBundleIdentifier</key><string>com.example.demo</string>
        <key>CFBundleShortVersionString</key><string>1.2</string></dict></plist>
        """
        let ipa = try makeArchive("Demo.ipa", in: fixture, entries: ["Payload/Demo.app/Info.plist": plist, "Payload/Demo.app/Demo": "binary"])

        let run = try runBuiltIn("archive-peek.py", [ipa.path])

        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("com.example.demo"), run.output)
        XCTAssertTrue(run.output.contains("2 files"), run.output)
        XCTAssertTrue(run.output.contains("Every path stays inside"), run.output)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.directory.appendingPathComponent("Payload").path), "nothing unpacked")
    }

    func testArchivePeekFailsOnAPathThatEscapesTheFolder() throws {
        let fixture = try ScriptFixture()
        let evil = try makeArchive("evil.zip", in: fixture, entries: ["ok.txt": "fine", "../../etc/evil.txt": "bad"])
        let run = try runBuiltIn("archive-peek.py", [evil.path])
        XCTAssertEqual(run.outcome, .failure(exitCode: 1), run.output)
        XCTAssertTrue(run.output.contains("Escapes the folder: ../../etc/evil.txt"), run.output)
        let tarball = fixture.directory.appendingPathComponent("plain.tgz")
        try fixture.makeFile("src/main.swift", contents: "print(1)", executable: false)
        try shell(["tar", "-czf", tarball.path, "src"], in: fixture.directory)
        XCTAssertEqual(try runBuiltIn("archive-peek.py", [tarball.path]).outcome, .success)
        XCTAssertEqual(try runBuiltIn("archive-peek.py", [fixture.directory.appendingPathComponent("src/main.swift").path]).outcome, .failure(exitCode: 1))
    }

    func testTheTreeFoldsDependenciesAndStopsAtTheDepth() throws {
        let fixture = try ScriptFixture()
        try fixture.makeFile("Sources/App/main.swift", contents: "", executable: false)
        try fixture.makeFile("Sources/App/Deep/inner.swift", contents: "", executable: false)
        try fixture.makeFile("node_modules/left-pad/index.js", contents: "", executable: false)
        try fixture.makeFile("README.md", contents: "", executable: false)

        let run = try runBuiltIn("folder-tree.py", [fixture.directory.path, "2"])

        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("├── node_modules/ … folded"), run.output)
        XCTAssertFalse(run.output.contains("left-pad"), run.output)
        XCTAssertTrue(run.output.contains("│   └── App/"), run.output)
        XCTAssertFalse(run.output.contains("main.swift"), "deeper than 2 levels:\n\(run.output)")
        XCTAssertTrue(run.output.contains("└── README.md"), "files after folders:\n\(run.output)")
        XCTAssertTrue(run.output.contains("deeper levels not shown"), run.output)
        XCTAssertEqual(try runBuiltIn("folder-tree.py", [fixture.directory.path, "0"]).outcome, .failure(exitCode: 64))
    }
}
