import Foundation

/// One live execution of a script. Output arrives on the main actor, in
/// order, and `onFinish` fires exactly once.
@MainActor
public final class ScriptRun {
    public let script: Script
    let startedAt = Date()

    var onOutput: (@MainActor ([StyledText]) -> Void)?
    var onFinish: (@MainActor (RunOutcome) -> Void)?

    private let process = Process()
    private let pipe = Pipe()
    /// Your scripts can read what's typed under their output, as in Terminal.
    /// Built-ins and requests get /dev/null: they never ask, and one that
    /// reads stdin must not sit waiting for input nobody knows to type.
    private var input: InputTerminal?
    private var inputEnded = false
    private var decoder = UTF8StreamDecoder()
    private var ansi = ANSIParser()
    private var didFinish = false
    private var wasKilled = false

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

    /// True until the script ends or its input is ended.
    public var acceptsInput: Bool { input != nil && !inputEnded && !didFinish }

    /// Writes `text` to the script's standard input as typed; add the newline
    /// yourself. Ignored once the script has stopped reading.
    public func send(_ text: String) {
        guard acceptsInput else { return }
        input?.write(text)
    }

    /// End of input (what Control-D does in Terminal): `read` and `cat` stop waiting.
    public func endInput() {
        guard acceptsInput else { return }
        input?.sendEndOfFile()
        inputEnded = true
    }

    func start() throws {
        try script.prepareToRun()
        // DispatchQueue.main (serial) rather than a Task: chunk order must be kept.
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.deliver(data) }
            }
        }
        process.terminationHandler = { [weak self] process in
            let status = process.terminationStatus
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.complete(status: status) }
            }
        }
        try process.run()
        input?.releaseScriptSide()
    }

    /// The outcome still arrives through `onFinish`, as `.killed`.
    public func stop() {
        guard process.isRunning else { return }
        wasKilled = true
        process.terminate()
    }

    private func complete(status: Int32) {
        guard !didFinish else { return }
        didFinish = true
        input?.close()
        input = nil

        pipe.fileHandleForReading.readabilityHandler = nil
        // Drain what arrived after the last read, or a fast script loses its tail.
        if let remainder = try? pipe.fileHandleForReading.readToEnd() {
            deliver(remainder)
        }
        emit(decoder.finish())

        let outcome: RunOutcome = if wasKilled {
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
