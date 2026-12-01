import Foundation

/// One live execution of a script. Output arrives on the main actor, in
/// order, and `onFinish` fires exactly once.
@MainActor
public final class ScriptRun {
    static let stopGracePeriod: TimeInterval = 2

    public let script: Script
    let startedAt = Date()

    var onOutput: (@MainActor ([StyledText]) -> Void)?
    var onFinish: (@MainActor (RunOutcome) -> Void)?

    private let process = Process()
    private let pipe = Pipe()
    private var reader: PipeReader?
    private var input: InputTerminal?
    private var inputEnded = false
    private var decoder = UTF8StreamDecoder()
    private var ansi = ANSIParser()
    private var didFinish = false
    private(set) var wasStopped = false

    init(script: Script, arguments: String) {
        self.script = script

        let command = ShellCommand.command(for: script, arguments: arguments)
        process.executableURL = URL(fileURLWithPath: ShellCommand.shellPath)
        process.arguments = ShellCommand.arguments(for: command)
        process.environment = ShellCommand.environment(from: ProcessInfo.processInfo.environment)
        process.currentDirectoryURL = script.workingDirectory
        // One pipe for both streams keeps output and errors in the order printed.
        process.standardOutput = pipe
        process.standardError = pipe
        if script.isUserFile, let terminal = InputTerminal() {
            process.standardInput = terminal.scriptSide
            input = terminal
        } else {
            process.standardInput = FileHandle.nullDevice
        }
    }

    public var acceptsInput: Bool { input != nil && !inputEnded && !didFinish }

    var hasHandlersInstalled: Bool {
        process.terminationHandler != nil || reader != nil
    }

    public func send(_ text: String) {
        guard acceptsInput else { return }
        input?.write(text)
    }

    public func endInput() {
        guard acceptsInput else { return }
        input?.sendEndOfFile()
        inputEnded = true
    }

    func start() throws {
        try script.prepareToRun()
        process.terminationHandler = { [weak self] process in
            let status = process.terminationStatus
            DispatchQueue.main.async { self?.processExited(status: status) }
        }
        do {
            try process.run()
        } catch {
            // The handler would never be called, and its closure would leak.
            process.terminationHandler = nil
            input?.close()
            input = nil
            throw error
        }
        // Output written before this waits in the pipe.
        reader = PipeReader(pipe.fileHandleForReading) { [weak self] data in self?.deliver(data) }
        input?.releaseScriptSide()
    }

    /// SIGTERM to the whole process group, SIGKILL after the grace period. Repeat calls
    /// do nothing, so closing a tab right after Stop can't cut a cleanup short.
    public func stop() {
        let group = process.processIdentifier
        guard process.isRunning, group > 0, !wasStopped else { return }
        wasStopped = true
        killpg(group, SIGTERM)
        // Also covers children that outlive the shell.
        Task {
            try? await Task.sleep(for: .seconds(Self.stopGracePeriod))
            killpg(group, SIGKILL)
        }
    }

    public func kill() {
        let group = process.processIdentifier
        guard group > 0, !didFinish else { return }
        wasStopped = true
        killpg(group, SIGKILL)
    }

    public var isStopping: Bool { wasStopped && !didFinish }

    var isGroupAlive: Bool {
        let group = process.processIdentifier
        return group > 0 && killpg(group, 0) == 0
    }

    private func processExited(status: Int32) {
        guard let reader else { return complete(status: status) }
        reader.finish { [weak self] in self?.complete(status: status) }
    }

    private func complete(status: Int32) {
        guard !didFinish else { return }
        didFinish = true
        reader = nil
        input?.close()
        input = nil

        emit(decoder.finish())

        let outcome: RunOutcome = if wasStopped {
            .killed
        } else if status == 0 {
            .success
        } else {
            .failure(exitCode: status)
        }
        onFinish?(outcome)
    }

    private func deliver(_ data: Data) {
        emit(decoder.decode(data))
    }

    private func emit(_ text: String) {
        let runs = ansi.parse(text)
        guard !runs.isEmpty else { return }
        onOutput?(runs)
    }
}
