@testable import ScriptRunnerBarCore
import XCTest

/// The Productivity, Network, Dev, System and Git tools added on the way to 100, run for real. Notifications and sounds
/// go to stand-in commands on the PATH, so a test run never beeps; nothing here switches dark mode or reads a browser.
@MainActor
final class DeskAndServiceToolsTests: XCTestCase {
    // MARK: - Helpers

    private func environment(_ variables: [String: String] = [:], extraPath: [String] = []) -> UserEnvironment {
        UserEnvironment(extraPath: extraPath, variables: variables)
    }

    /// `osascript` and `afplay` that only write down how they were called.
    private func stubs(in fixture: ScriptFixture) throws -> (folder: URL, calls: URL) {
        let calls = fixture.directory.appendingPathComponent("calls.txt")
        let body = "#!/bin/sh\necho \"$(basename \"$0\") $*\" >> '\(calls.path)'\ncat > /dev/null\n"
        let folder = fixture.directory.appendingPathComponent("stubs")
        try fixture.makeFile("stubs/osascript", contents: body)
        try fixture.makeFile("stubs/afplay", contents: body)
        return (folder, calls)
    }

    private func calls(_ file: URL) -> String { (try? String(contentsOf: file, encoding: .utf8)) ?? "" }

    private func run(_ executable: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "\(executable) \(arguments)")
    }

    // MARK: - Productivity

    func testTheTimerCountsDownThenNotifiesAndPlaysASound() throws {
        let fixture = try ScriptFixture()
        let (folder, log) = try stubs(in: fixture)
        let run = try runBuiltIn("timer.sh", ["2s", "Brew done"], environment: environment(extraPath: [folder.path]))
        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("Length      0:02"), run.output)
        XCTAssertTrue(run.output.contains("●  Brew done"), run.output)
        XCTAssertTrue(calls(log).contains("osascript - Brew done"), "the notification carries the label:\n\(calls(log))")
        XCTAssertTrue(calls(log).contains("afplay /System/Library/Sounds/Glass.aiff"), calls(log))
    }

    func testTheTimerRefusesWhatIsNotALengthOfTime() throws {
        XCTAssertEqual(try runBuiltIn("timer.sh", ["soon"]).outcome, .failure(exitCode: 1))
        XCTAssertEqual(try runBuiltIn("timer.sh", ["25h"]).outcome, .failure(exitCode: 64), "more than a day")
    }

    func testTheWorkLogAddsNotesUnderTodayAndReadsThemBack() throws {
        let fixture = try ScriptFixture()
        let log = fixture.directory.appendingPathComponent("notes/Work Log.md")
        XCTAssertEqual(try runBuiltIn("work-log.sh", ["", log.path]).outcome, .failure(exitCode: 1), "nothing to read yet")
        _ = try runBuiltIn("work-log.sh", ["Fixed the minimap crash", log.path])
        let second = try runBuiltIn("work-log.sh", ["Reviewed PR 42", log.path])

        XCTAssertEqual(second.outcome, .success, second.output)
        XCTAssertTrue(second.output.contains("Today"), second.output)
        XCTAssertTrue(second.output.contains("Fixed the minimap crash"), second.output)
        let text = try String(contentsOf: log, encoding: .utf8)
        let today = Date().formatted(.iso8601.year().month().day())
        XCTAssertEqual(text.components(separatedBy: "## \(today)").count, 2, "one heading per day:\n\(text)")
        XCTAssertTrue(text.contains("Reviewed PR 42"), text)
        XCTAssertTrue(text.hasPrefix("# Work Log"), text)
    }

    func testTextIsReadFromAnImageOnThisMac() throws {
        let fixture = try ScriptFixture()
        let image = fixture.directory.appendingPathComponent("shot.png")
        let draw = """
        ObjC.import('AppKit')
        function run(argv) {
          const text = $(argv[0]), font = $.NSDictionary.dictionaryWithObjectForKey($.NSFont.systemFontOfSize(48), $.NSFontAttributeName)
          const size = text.sizeWithAttributes(font), canvas = $.NSImage.alloc.initWithSize($.NSMakeSize(size.width + 40, size.height + 40))
          canvas.lockFocus; $.NSColor.whiteColor.set; $.NSRectFill($.NSMakeRect(0, 0, size.width + 40, size.height + 40))
          text.drawAtPointWithAttributes($.NSMakePoint(20, 20), font); canvas.unlockFocus
          const bitmap = $.NSBitmapImageRep.imageRepWithData(canvas.TIFFRepresentation)
          bitmap.representationUsingTypeProperties($.NSBitmapImageFileTypePNG, $()).writeToFileAtomically(argv[1], true)
        }
        """
        try run("/usr/bin/osascript", ["-l", "JavaScript", "-e", draw, "Error 404 at line 42", image.path])

        let result = try runBuiltIn("screen-text.sh", [image.path])

        XCTAssertEqual(result.outcome, .success, result.output)
        XCTAssertTrue(result.output.contains("Error 404 at line 42"), result.output)
        XCTAssertFalse(result.output.contains("Copied"), "an image's text is shown, not put on the clipboard")
        XCTAssertEqual(try runBuiltIn("screen-text.sh", ["/no/such.png"]).outcome, .failure(exitCode: 1))
    }

    func testBrowserLinkRefusesAnUnknownFormat() throws {
        XCTAssertEqual(try runBuiltIn("browser-link.sh", ["rtf"]).outcome, .failure(exitCode: 64))
    }

    // MARK: - Network

    func testWaitUntilUpSucceedsAtOnceForAnOpenPortWithoutNotifying() throws {
        let fixture = try ScriptFixture()
        let (folder, log) = try stubs(in: fixture)
        let port = try listeningPort()
        let run = try runBuiltIn("wait-until-up.sh", ["127.0.0.1:\(port)", "20s"], environment: environment(extraPath: [folder.path]))
        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("Up after 0s (port open)"), run.output)
        XCTAssertEqual(calls(log), "", "no notification when there was no wait")
    }

    func testWaitUntilUpGivesUpWithExitOneWhenTimeRunsOut() throws {
        let run = try runBuiltIn("wait-until-up.sh", ["127.0.0.1:\(closedPort())", "3s"])
        XCTAssertEqual(run.outcome, .failure(exitCode: 1), run.output)
        XCTAssertTrue(run.output.contains("Still down after 3s (last answer: closed)"), run.output)
        XCTAssertEqual(try runBuiltIn("wait-until-up.sh", ["not a target"]).outcome, .failure(exitCode: 64))
        XCTAssertEqual(try runBuiltIn("wait-until-up.sh", ["localhost:99999"]).outcome, .failure(exitCode: 64))
    }

    func testWaitUntilUpAndHTTPTimingAgainstARealServer() throws {
        let fixture = try ScriptFixture()
        try fixture.makeFile("index.html", contents: "<h1>up</h1>", executable: false)
        let port = try startHTTPServer(serving: fixture.directory)
        let url = "http://127.0.0.1:\(port)/"

        let waited = try runBuiltIn("wait-until-up.sh", [url, "20s"])
        XCTAssertEqual(waited.outcome, .success, waited.output)
        XCTAssertTrue(waited.output.contains("(HTTP 200)"), waited.output)

        let timed = try runBuiltIn("http-timing.sh", [url, "2"])
        XCTAssertEqual(timed.outcome, .success, timed.output)
        for part in ["Median of 2", "Name lookup", "Server", "Total", "200", "Each request:"] {
            XCTAssertTrue(timed.output.contains(part), "missing \(part):\n\(timed.output)")
        }
    }

    func testHTTPTimingRefusesBadInputAndSaysWhenNothingAnswers() throws {
        XCTAssertEqual(try runBuiltIn("http-timing.sh").outcome, .failure(exitCode: 64))
        XCTAssertEqual(try runBuiltIn("http-timing.sh", ["http://127.0.0.1/", "0"]).outcome, .failure(exitCode: 64))
        let down = try runBuiltIn("http-timing.sh", ["http://127.0.0.1:\(closedPort())/", "1"])
        XCTAssertEqual(down.outcome, .failure(exitCode: 1), down.output)
        XCTAssertTrue(down.output.contains("Couldn't reach"), down.output)
    }

    // MARK: - Dev

    func testProjectCommandsReadEveryKindOfTaskFile() throws {
        let fixture = try ScriptFixture()
        try fixture.makeFile("package.json", contents: #"{"scripts": {"dev": "vite", "test": "vitest run"}}"#, executable: false)
        try fixture.makeFile("pnpm-lock.yaml", contents: "", executable: false)
        try fixture.makeFile("Makefile", contents: ".PHONY: build\nbuild: ## Compile everything\n\tgo build\n%.o: %.c\n\tcc\nVAR := 1\n", executable: false)
        try fixture.makeFile("fastlane/Fastfile", contents: "platform :ios do\n  desc \"Ship to TestFlight\"\n  lane :beta do\n  end\nend\n", executable: false)
        try fixture.makeFile("justfile", contents: "# Run the server\nserve port='8080':\n    echo $port\n", executable: false)

        let run = try runBuiltIn("project-commands.py", [fixture.directory.path])

        XCTAssertEqual(run.outcome, .success, run.output)
        let commands = ["pnpm install", "pnpm dev", "vitest run", "make build", "Compile everything", "fastlane ios beta",
                        "Ship to TestFlight", "just serve", "Run the server"]
        for expected in commands {
            XCTAssertTrue(run.output.contains(expected), "missing \(expected):\n\(run.output)")
        }
        XCTAssertFalse(run.output.contains("make %.o"), run.output)
        XCTAssertFalse(run.output.contains("make VAR"), "a variable isn't a target:\n\(run.output)")
        XCTAssertFalse(run.output.contains("make .PHONY"), run.output)
        let empty = try ScriptFixture()
        XCTAssertEqual(try runBuiltIn("project-commands.py", [empty.directory.path]).outcome, .failure(exitCode: 1))
    }

    private let sampleJSON = """
    {"user_id": 42, "display_name": "Jeevan", "default": true,
     "address": {"city": "Pune", "zip_code": "411001"},
     "orders": [{"id": 1, "total": 10, "note": null}, {"id": 2, "total": 12.5, "coupon": "SAVE"}]}
    """

    func testJSONBecomesSwiftCodableWithOptionalsAndCodingKeys() throws {
        let fixture = try ScriptFixture()
        let file = try fixture.makeFile("sample.json", contents: sampleJSON, executable: false)
        let run = try runBuiltIn("json-to-types.py", ["swift", "User", file.path])
        XCTAssertEqual(run.outcome, .success, run.output)
        let swift = ["struct User: Codable {", "let userId: Int", #"case userId = "user_id""#, "let `default`: Bool",
                     "let orders: [Order]", "struct Order: Codable {", "let total: Double", "let note: String?",
                     "let coupon: String?", "struct Address: Codable {", "let zipCode: String"]
        for expected in swift {
            XCTAssertTrue(run.output.contains(expected), "missing \(expected):\n\(run.output)")
        }
        XCTAssertFalse(run.output.contains("Copied"), "read from a file, so the clipboard is left alone")
    }

    func testJSONBecomesTypeScriptAndATopLevelArrayGetsAnAlias() throws {
        let fixture = try ScriptFixture()
        let file = try fixture.makeFile("sample.json", contents: sampleJSON, executable: false)
        let script = try runBuiltIn("json-to-types.py", ["typescript", "User", file.path])
        for expected in ["export interface User {", "user_id: number;", "orders: Order[];", "coupon?: string;", "total: number;"] {
            XCTAssertTrue(script.output.contains(expected), "missing \(expected):\n\(script.output)")
        }
        let list = try fixture.makeFile("list.json", contents: #"[{"name": "a"}, {"name": "b"}]"#, executable: false)
        let alias = try runBuiltIn("json-to-types.py", ["swift", "Items", list.path])
        XCTAssertTrue(alias.output.contains("typealias Items = [Item]"), alias.output)
        XCTAssertTrue(alias.output.contains("struct Item: Codable {"), alias.output)
        let scalar = try fixture.makeFile("scalar.json", contents: "42", executable: false)
        XCTAssertEqual(try runBuiltIn("json-to-types.py", ["swift", "Root", scalar.path]).outcome, .failure(exitCode: 1))
        XCTAssertEqual(try runBuiltIn("json-to-types.py", ["kotlin", "Root", list.path]).outcome, .failure(exitCode: 64))
    }

    // MARK: - System

    func testWhatsUsingMyMacReportsCPUMemoryAndLoad() throws {
        let run = try runBuiltIn("top-processes.sh")
        XCTAssertEqual(run.outcome, .success, run.output)
        for part in ["CPU", "Memory", "Load", "%"] {
            XCTAssertTrue(run.output.contains(part), "missing \(part):\n\(run.output)")
        }
    }

    private func makeApp(_ name: String, in folder: URL, binary: (URL) throws -> Void) throws {
        let contents = folder.appendingPathComponent("\(name).app/Contents")
        try FileManager.default.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
        <key>CFBundleExecutable</key><string>\(name)</string><key>CFBundleShortVersionString</key><string>1.0</string></dict></plist>
        """
        try plist.write(to: contents.appendingPathComponent("Info.plist"), atomically: true, encoding: .utf8)
        try binary(contents.appendingPathComponent("MacOS/\(name)"))
    }

    func testAppInventorySortsAppsByArchitectureAndFlagsTheUnopened() throws {
        let fixture = try ScriptFixture()
        try makeApp("Intel", in: fixture.directory) { try self.run("/usr/bin/lipo", ["/bin/ls", "-thin", "x86_64", "-output", $0.path]) }
        try makeApp("Native", in: fixture.directory) { try self.run("/usr/bin/lipo", ["/bin/ls", "-thin", "arm64e", "-output", $0.path]) }
        try makeApp("Both", in: fixture.directory) { try FileManager.default.copyItem(atPath: "/bin/ls", toPath: $0.path) }

        let run = try runBuiltIn("app-inventory.sh", [fixture.directory.path])

        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("3 (0 from the App Store)"), run.output)
        XCTAssertTrue(run.output.contains("Not opened in six months"), "Spotlight dates new bundles as just used, so only the section is certain")
        var machine = utsname()
        uname(&machine)
        if withUnsafeBytes(of: machine.machine, { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }) == "arm64" {
            XCTAssertTrue(run.output.contains("●  Intel 1.0"), "the Intel-only app is flagged:\n\(run.output)")
            XCTAssertTrue(run.output.contains("1 Apple silicon only, 1 universal, 1 Intel only"), run.output)
        }
        XCTAssertEqual(try runBuiltIn("app-inventory.sh", ["/no/such/folder"]).outcome, .failure(exitCode: 1))
    }

    // MARK: - Git

    func testWhoKnowsThisCodeRanksAuthorsAndWarnsWhenOnePersonDominates() throws {
        let fixture = try ScriptFixture()
        try runGit(["init", "-q", "."], in: fixture.directory)
        func commit(_ file: String, as author: String, step: Int) throws {
            try fixture.makeFile(file, contents: "\(step)\n", executable: false)
            try runGit(["add", file], in: fixture.directory)
            try runGit(["-c", "user.name=\(author)", "-c", "user.email=\(author.lowercased())@example.com", "commit", "-q", "-m", "step \(step)"],
                       in: fixture.directory)
        }
        for step in 1 ... 4 { try commit("src/a.swift", as: "Alice", step: step) }
        try commit("src/a.swift", as: "Bob", step: 5)
        try commit("docs/b.md", as: "Bob", step: 6)

        let folder = try runBuiltIn("git-experts.sh", [fixture.directory.path, "src"])
        XCTAssertEqual(folder.outcome, .success, folder.output)
        let rows = folder.output.components(separatedBy: "\n")
        let alice = try XCTUnwrap(rows.firstIndex { $0.contains("Alice") && $0.contains("80 %") }, folder.output)
        let bob = try XCTUnwrap(rows.firstIndex { $0.contains("Bob") && $0.contains("20 %") }, folder.output)
        XCTAssertLessThan(alice, bob, "most commits first")
        XCTAssertTrue(folder.output.contains("Alice wrote 80 %"), folder.output)
        XCTAssertTrue(folder.output.contains("src/a.swift"), "the hotspot list:\n\(folder.output)")

        let file = try runBuiltIn("git-experts.sh", [fixture.directory.path, "docs/b.md"])
        XCTAssertTrue(file.output.contains("Only one person has worked on this"), file.output)
        XCTAssertEqual(try runBuiltIn("git-experts.sh", [fixture.directory.path, "nope"]).outcome, .failure(exitCode: 1))
    }
}
