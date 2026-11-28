@testable import ScriptRunnerBarCore
import XCTest

/// Sends real requests to a real local server: quoting, curl's options and
/// exit codes are what can break, and a mock would check none of them.
@MainActor
final class RequestRunnerTests: XCTestCase {
    private var server: Process?
    private var site: ScriptFixture!
    private var port = 0

    override func setUp() async throws {
        try await super.setUp()
        guard FileManager.default.isExecutableFile(atPath: "/Library/Developer/CommandLineTools/usr/bin/python3")
            || FileManager.default.isExecutableFile(atPath: "/Applications/Xcode.app/Contents/Developer/usr/bin/python3")
        else { throw XCTSkip("python3 is needed for the test server") }

        site = try ScriptFixture()
        try site.makeFile("user.json", contents: #"{"name":"Octocat","id":1,"admin":false,"tags":["a","b"]}"#, executable: false)
        try startServer()
    }

    override func tearDown() async throws {
        server?.terminate()
        server?.waitUntilExit()
        try await super.tearDown()
    }

    /// Python's file server on a free port, which it reports on its first line.
    private func startServer() throws {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-u", "-c", """
        import functools, http.server, sys
        handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=sys.argv[1])
        handler.log_message = lambda *args: None
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
        print(server.server_address[1])
        server.serve_forever()
        """, site.directory.path]
        process.standardOutput = output
        try process.run()
        server = process

        let firstLine = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
        port = try XCTUnwrap(Int(firstLine.trimmingCharacters(in: .whitespacesAndNewlines)), "server said: \(firstLine)")
    }

    private func send(_ command: String, arguments: String = "") throws -> FinishedRun {
        let cache = try ScriptFixture()
        let request = SavedRequest(name: "Test request", command: command)
        return try runToCompletion(Script(request: request, cachedIn: cache.directory), arguments: arguments)
    }

    func testShowsTheStatusHeadersAndFormattedJSON() throws {
        let run = try send("curl -sS -o ignored.json -H 'Accept: application/json' http://127.0.0.1:\(port)/user.json")

        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("GET  http://127.0.0.1:\(port)/user.json"), run.output)
        XCTAssertTrue(run.output.contains("200 OK"), run.output)
        XCTAssertTrue(run.output.contains("Content-type: application/json"), "response headers are listed:\n\(run.output)")
        XCTAssertTrue(run.output.contains(#""name": "Octocat","#), "JSON is indented:\n\(run.output)")
        XCTAssertFalse(FileManager.default.fileExists(atPath: FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("ignored.json").path), "-o was dropped, so nothing was written")
    }

    func testAnHTTPErrorFailsTheRunWithAHint() throws {
        let run = try send("curl http://127.0.0.1:\(port)/missing")

        XCTAssertEqual(run.outcome, .failure(exitCode: 1), run.output)
        XCTAssertTrue(run.output.contains("404"), run.output)
        XCTAssertTrue(run.output.contains("Check the URL path"), run.output)
    }

    func testExtraArgumentsTypedInTheAppReachCurl() throws {
        let run = try send("curl http://127.0.0.1:\(port)/user.json", arguments: "-I")

        XCTAssertTrue(run.output.contains("HEAD  http://127.0.0.1"), run.output)
        XCTAssertTrue(run.output.contains("No body"), run.output)
    }

    func testAnUnreachableServerExplainsWhatToCheck() throws {
        server?.terminate()
        server?.waitUntilExit()

        let run = try send("curl http://127.0.0.1:\(port)/user.json")

        XCTAssertEqual(run.outcome, .failure(exitCode: 7), run.output)
        XCTAssertTrue(run.output.contains("Is the server running"), run.output)
    }
}
