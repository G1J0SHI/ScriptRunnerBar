@testable import ScriptRunnerBarCore
import XCTest

@MainActor
final class ShellSessionTests: XCTestCase {
    private var base: URL!

    override func setUp() async throws {
        base = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("srb-shell-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base.appendingPathComponent("work dir"), withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: base)
    }

    private var cache: URL { base.appendingPathComponent("cache") }
    private var folder: URL { base.appendingPathComponent("work dir") }

    func testACommandRunsInItsFolderAndShowsItsOutput() throws {
        let script = try ShellSession.script(running: "pwd; echo \"two  words\" | tr a-z A-Z", in: folder, cache: cache)
        let run = try runToCompletion(script)
        XCTAssertEqual(run.outcome, .success)
        let lines = run.output.split(separator: "\n").map(String.init)
        XCTAssertEqual(URL(fileURLWithPath: lines[0]).resolvingSymlinksInPath().path, folder.resolvingSymlinksInPath().path)
        XCTAssertEqual(lines[1], "TWO  WORDS")
    }

    func testTheExitCodeIsTheCommands() throws {
        let script = try ShellSession.script(running: "echo hi; exit 4", in: folder, cache: cache)
        XCTAssertEqual(try runToCompletion(script).outcome, .failure(exitCode: 4))
    }

    func testTheSameCommandInTheSameFolderIsTheSameScript() throws {
        let first = try ShellSession.script(running: "ls", in: folder, cache: cache)
        let again = try ShellSession.script(running: "  ls\n", in: folder, cache: cache)
        let other = try ShellSession.script(running: "ls -a", in: folder, cache: cache)
        XCTAssertEqual(first.id, again.id)
        XCTAssertNotEqual(first.id, other.id)
        XCTAssertNotEqual(first.id, try ShellSession.script(running: "ls", in: base, cache: cache).id, "another folder is another script")
    }

    func testTheNameIsOneLineAndShort() throws {
        let long = try ShellSession.script(running: "echo " + String(repeating: "x", count: 100) + "\necho second line", in: folder, cache: cache)
        XCTAssertFalse(long.displayName.contains("\n"))
        XCTAssertLessThanOrEqual(long.displayName.count, 50)
        XCTAssertTrue(long.displayName.hasPrefix("Shell: echo xxx"))
    }

    func testAMultiLineCommandRunsEveryLine() throws {
        let script = try ShellSession.script(running: "echo one\necho two", in: folder, cache: cache)
        XCTAssertEqual(try runToCompletion(script).output, "one\ntwo\n")
    }

    func testBadInputIsSaidInWords() {
        XCTAssertThrowsError(try ShellSession.script(running: "  \n ", in: folder, cache: cache)) {
            XCTAssertEqual($0 as? ShellSession.ShellError, .emptyCommand)
        }
        let missing = base.appendingPathComponent("nope")
        XCTAssertThrowsError(try ShellSession.script(running: "ls", in: missing, cache: cache)) {
            XCTAssertEqual($0 as? ShellSession.ShellError, .folderMissing(missing.path))
        }
    }

    func testHistoryIsNewestFirstWithoutRepeatsAndBounded() {
        var history: [String] = []
        for command in ["a", "b", "c", "a"] { history = ShellSession.adding(command, to: history) }
        XCTAssertEqual(history, ["a", "c", "b"])
        XCTAssertEqual(ShellSession.adding("  ", to: history), history)
        for index in 0..<80 { history = ShellSession.adding("cmd \(index)", to: history) }
        XCTAssertEqual(history.count, ShellSession.historyLimit)
        XCTAssertEqual(history.first, "cmd 79")
    }

    func testOldTransientFilesArePrunedButTheCurrentOneStays() throws {
        var last: Script?
        for index in 0..<60 { last = try ShellSession.script(running: "echo \(index)", in: folder, cache: cache) }
        let files = try FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil).filter { $0.pathExtension == "sh" }
        XCTAssertLessThanOrEqual(files.count, 50)
        XCTAssertTrue(files.contains { $0.lastPathComponent == last?.url.lastPathComponent }, "the newest is never pruned")
    }

    func testSavedBodyStartsInTheFolderAndStopsIfItIsGone() throws {
        let body = ShellSession.savedBody(for: " make build\n", in: folder)
        XCTAssertEqual(body, "cd '\(folder.path)' || exit 1\nmake build")
        let saved = try ScriptCreator.createScript(named: "Build It", language: XCTUnwrap(ScriptLanguage(name: "zsh")), in: base, body: body)
        let script = try XCTUnwrap(ScriptDiscovery.discoverScripts(in: base).first { $0.url == saved || $0.url.lastPathComponent == saved.lastPathComponent })
        XCTAssertEqual(script.displayName, "Build It")
    }
}
