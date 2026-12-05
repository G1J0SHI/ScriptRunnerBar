@testable import ScriptRunnerBarCore
import XCTest

/// A real throwaway folder: executable bits, FSEvents and `Process` are what can
/// break, and a mock would verify none of it.
final class ScriptFixture {
    let directory: URL

    init() throws {
        directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("srb-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    @discardableResult
    func makeFile(_ name: String, contents: String = "#!/bin/zsh\necho hi", executable: Bool = true) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: executable ? 0o755 : 0o644], ofItemAtPath: url.path)
        return url
    }

    @discardableResult
    func makeScript(_ name: String, _ body: String) throws -> Script {
        try Script(url: makeFile(name, contents: body))
    }
}

extension [StyledText] {
    var plainText: String { map(\.text).joined() }
}

struct FinishedRun {
    let output: String
    let outcome: RunOutcome?
}

@MainActor
extension XCTestCase {
    /// Generous timeout: only a hung script should fail, not a busy laptop.
    func runToCompletion(
        _ script: Script, arguments: String = "", environment: UserEnvironment = UserEnvironment(), input: String? = nil,
        timeout: TimeInterval = 30
    ) throws -> FinishedRun {
        let finished = expectation(description: "\(script.displayName) finished")
        var output = ""
        var outcome: RunOutcome?

        let coordinator = RunCoordinator()
        try coordinator.start(
            script,
            arguments: arguments,
            environment: environment,
            input: input,
            onOutput: { output += $0.plainText },
            onFinish: { result, _ in
                outcome = result
                finished.fulfill()
            }
        )
        wait(for: [finished], timeout: timeout)
        return FinishedRun(output: output, outcome: outcome)
    }

    /// A built-in run the way the app runs it, from a private cache. `arguments` is the text after the command, as typed;
    /// `input` is text piped in, as Send Output To does.
    func runBuiltIn(
        _ filename: String, rawArguments arguments: String = "", environment: UserEnvironment = UserEnvironment(), input: String? = nil
    ) throws -> FinishedRun {
        let cache = try ScriptFixture()
        let tool = try XCTUnwrap(Toolbox.scripts.first { $0.filename == filename }, "no built-in named \(filename)")
        let run = try runToCompletion(Script(builtIn: tool, cachedIn: cache.directory), arguments: arguments, environment: environment, input: input)
        let missingTools = ["xcode-select: note:", "invalid active developer path", "No developer tools were found"]
        if missingTools.contains(where: run.output.contains) { throw XCTSkip("the developer tools aren't installed") }
        return run
    }

    /// The same, with each argument quoted for the shell.
    func runBuiltIn(
        _ filename: String, _ arguments: [String], environment: UserEnvironment = UserEnvironment(), input: String? = nil
    ) throws -> FinishedRun {
        try runBuiltIn(filename, rawArguments: arguments.map(ShellCommand.quote).joined(separator: " "), environment: environment, input: input)
    }

    /// Real git, with an identity and no signing, so a test repository never depends on the machine's settings.
    func runGit(_ arguments: [String], in folder: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-c", "user.email=t@example.com", "-c", "user.name=T", "-c", "commit.gpgsign=false"] + arguments
        process.currentDirectoryURL = folder
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 { throw XCTSkip("git \(arguments.joined(separator: " ")) failed") }
    }
}
