@testable import ScriptRunnerBarCore
import XCTest

/// URL Parser, Number Base Converter, Gitignore Generator, Undo Last Commit, Git Worktrees and Switch Xcode, run for real.
@MainActor
final class EverydayDevToolsTests: XCTestCase {
    private func repository(in fixture: ScriptFixture) throws -> URL {
        let folder = fixture.directory.appendingPathComponent("repo", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try runGit(["init", "-q", "-b", "main"], in: folder)
        for name in ["one", "two"] {
            try Data(name.utf8).write(to: folder.appendingPathComponent("\(name).txt"))
            try runGit(["add", "."], in: folder)
            try runGit(["commit", "-q", "-m", "Add \(name)"], in: folder)
        }
        return folder
    }

    private func gitOutput(_ arguments: [String], in folder: URL) throws -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", folder.path] + arguments
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()
        return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Text

    func testAURLIsTakenApartWithItsQueryDecodedAndTrackingFlagged() throws {
        let run = try runBuiltIn("url-parse.py", ["https://api.x.dev:8443/v1/items%20all?q=swift%20ui&utm_source=mail&empty=#top"])
        XCTAssertEqual(run.outcome, .success, run.output)
        for expected in ["api.x.dev", "8443", "/v1/items all", "swift ui", "(empty)", "top", "1 tracking parameter"] {
            XCTAssertTrue(run.output.contains(expected), "\(expected) in:\n\(run.output)")
        }
        let piped = try runBuiltIn("url-parse.py", [], input: "example.com/path\n")
        XCTAssertTrue(piped.output.contains("(assumed)") && piped.output.contains("443 (the default)"), piped.output)
        XCTAssertEqual(try runBuiltIn("url-parse.py", ["https://x.dev:99999"]).outcome, .failure(exitCode: 64))
    }

    func testANumberIsShownInEveryBase() throws {
        let run = try runBuiltIn("number-base.py", ["0xff"])
        for expected in ["255", "0xFF", "0b1111_1111", "0o377", "fits in 8-bit unsigned", "U+00FF"] {
            XCTAssertTrue(run.output.contains(expected), "\(expected) in:\n\(run.output)")
        }
        XCTAssertTrue(try runBuiltIn("number-base.py", ["0755"]).output.contains("0x2F3"), "leading zeros stay decimal")
        XCTAssertTrue(try runBuiltIn("number-base.py", ["-1"]).output.contains("0xFF (two's complement)"))
        XCTAssertTrue(try runBuiltIn("number-base.py", ["beef"]).output.contains("read as hex"))
        XCTAssertEqual(try runBuiltIn("number-base.py", ["0xzz!"]).outcome, .failure(exitCode: 64))
    }

    // MARK: - Gitignore Generator

    func testGitignoreMergesStacksWithoutRepeatsAndLeavesTheClipboardAloneWhenPiped() throws {
        let run = try runBuiltIn("gitignore.py", ["python node"], input: "")
        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertTrue(run.output.contains("__pycache__/") && run.output.contains("node_modules/"), run.output)
        XCTAssertEqual(run.output.components(separatedBy: "dist/").count - 1, 1, "dist/ is in both, but listed once")
        XCTAssertEqual(try runBuiltIn("gitignore.py", ["cobol"], input: "").outcome, .failure(exitCode: 64))
        XCTAssertEqual(try runBuiltIn("gitignore.py", ["auto"], input: "").outcome, .failure(exitCode: 64))
    }

    func testGitignoreAddsOnlyWhatAProjectLacks() throws {
        let fixture = try ScriptFixture()
        let file = fixture.directory.appendingPathComponent(".gitignore")
        try Data(".DS_Store\nnode_modules/".utf8).write(to: file)
        try Data("{}".utf8).write(to: fixture.directory.appendingPathComponent("package.json"))

        let run = try runBuiltIn("gitignore.py", ["auto", fixture.directory.path])
        XCTAssertEqual(run.outcome, .success, run.output)
        let text = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(text.hasPrefix(".DS_Store\nnode_modules/\n\n# macos\n"), text)
        XCTAssertEqual(text.components(separatedBy: "node_modules/").count - 1, 1, text)
        XCTAssertTrue(text.contains("._*") && text.contains("dist/"), text)

        let again = try runBuiltIn("gitignore.py", ["macos node", fixture.directory.path])
        XCTAssertTrue(again.output.contains("already ignores everything"), again.output)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), text)
    }

    // MARK: - Git

    func testUndoLastCommitKeepsTheChangesStagedAndRefusesAPushedCommit() throws {
        let fixture = try ScriptFixture()
        let repo = try repository(in: fixture)
        try runGit(["update-ref", "refs/remotes/origin/main", "HEAD"], in: repo)
        let refused = try runBuiltIn("git-undo-commit.sh", [repo.path])
        XCTAssertEqual(refused.outcome, .failure(exitCode: 1))
        XCTAssertTrue(refused.output.contains("origin/main") && refused.output.contains("git revert HEAD"), refused.output)
        XCTAssertEqual(try gitOutput(["log", "-1", "--format=%s"], in: repo), "Add two")

        try runGit(["update-ref", "-d", "refs/remotes/origin/main"], in: repo)
        let run = try runBuiltIn("git-undo-commit.sh", [repo.path])
        XCTAssertEqual(run.outcome, .success, run.output)
        XCTAssertEqual(try gitOutput(["log", "-1", "--format=%s"], in: repo), "Add one")
        XCTAssertEqual(try gitOutput(["diff", "--cached", "--name-only"], in: repo), "two.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: repo.appendingPathComponent("two.txt").path))
    }

    func testUndoLastCommitRefusesTheFirstCommit() throws {
        let fixture = try ScriptFixture()
        try runGit(["init", "-q"], in: fixture.directory)
        try Data("x".utf8).write(to: fixture.directory.appendingPathComponent("x.txt"))
        try runGit(["add", "."], in: fixture.directory)
        try runGit(["commit", "-q", "-m", "First"], in: fixture.directory)
        let run = try runBuiltIn("git-undo-commit.sh", [fixture.directory.path])
        XCTAssertEqual(run.outcome, .failure(exitCode: 1))
        XCTAssertTrue(run.output.contains("first commit"), run.output)
    }

    func testWorktreesAreListedAndANewOneGoesBesideTheRepository() throws {
        let fixture = try ScriptFixture()
        let repo = try repository(in: fixture)
        let run = try runBuiltIn("git-worktrees.sh", [repo.path, "feature/login"])
        XCTAssertEqual(run.outcome, .success, run.output)
        let made = fixture.directory.appendingPathComponent("repo-feature-login")
        XCTAssertTrue(FileManager.default.fileExists(atPath: made.appendingPathComponent("two.txt").path), run.output)
        XCTAssertEqual(try gitOutput(["branch", "--show-current"], in: made), "feature/login")
        XCTAssertTrue(run.output.contains("feature/login") && run.output.contains("(main)") && run.output.contains("clean"), run.output)

        XCTAssertEqual(try runBuiltIn("git-worktrees.sh", [repo.path, "feature/login"]).outcome, .failure(exitCode: 1), "the folder exists")
        XCTAssertEqual(try runBuiltIn("git-worktrees.sh", [repo.path, "bad..name"]).outcome, .failure(exitCode: 64))
    }

    // MARK: - Xcode

    func testSwitchXcodeListsWhatIsInstalledAndNeverPromptsForANameThatMatchesNothing() throws {
        let list = try runBuiltIn("switch-xcode.sh")
        guard list.outcome == .success else { throw XCTSkip("no Xcode or command line tools here") }
        XCTAssertTrue(list.output.contains("selected"), list.output)
        let none = try runBuiltIn("switch-xcode.sh", ["no-such-xcode-zz"])
        XCTAssertEqual(none.outcome, .failure(exitCode: 1))
        XCTAssertTrue(none.output.contains("Nothing installed matches"), none.output)
    }
}
