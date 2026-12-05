import Foundation

/// One live execution of a script. Output arrives on the main actor, in
/// order, and `onFinish` fires exactly once.
@MainActor
public final class ScriptRun {
    static let stopGracePeriod = ProcessGroup.stopGracePeriod

    public let script: Script
    let startedAt = Date()

    var onOutput: (@MainActor ([TerminalToken]) -> Void)?
    var onFinish: (@MainActor (RunOutcome) -> Void)?

    private let process: Process
    private let pipe = Pipe()
    private var reader: PipeReader?
    private var input: InputTerminal?
    private var pipedInput: PipedInput.Sender?
    private var inputEnded = false
    private var decoder = UTF8StreamDecoder()
    private var ansi = ANSIParser()
    private var didFinish = false
    private(set) var wasStopped = false
    private var wasInterrupted = false

    /// With `pipedText`, the script reads that on standard input (and gets `SRB_INPUT=stdin`) instead of typing.
    init(script: Script, arguments: String, trace: Bool = false, environment: UserEnvironment = UserEnvironment(), pipedText: String? = nil) {
        self.script = script
        let variables = environment.applying(to: ProcessInfo.processInfo.environment)
        process = ScriptLauncher.configuredProcess(for: script, arguments: arguments, trace: trace, environment: variables)
        // One pipe for both streams keeps output and errors in the order printed.
        process.standardOutput = pipe
        process.standardError = pipe
        if let pipedText {
            pipedInput = PipedInput.attach(pipedText, to: process)
        } else if script.isUserFile, let terminal = InputTerminal() {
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
            pipedInput?.cancel()
            throw error
        }
        pipedInput?.send()
        pipedInput = nil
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
        ProcessGroup.terminate(group)
    }

    /// SIGINT to the whole group, like Control-C in Terminal. Unlike `stop()`, a script may handle it and keep going.
    public func interrupt() {
        let group = process.processIdentifier
        guard process.isRunning, group > 0, !didFinish else { return }
        wasInterrupted = true
        killpg(group, SIGINT)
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

    // MARK: - Private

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

        let outcome: RunOutcome = if wasStopped || (wasInterrupted && status != 0) {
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
        let tokens = ansi.parseTokens(text)
        guard !tokens.isEmpty else { return }
        onOutput?(tokens)
    }
}
