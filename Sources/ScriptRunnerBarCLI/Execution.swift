import Foundation
import ScriptRunnerBarCore
import Synchronization

/// Runs a script from the command line with its input and output joined to the terminal, as if you had typed it.
enum Execution {
    struct Result {
        var exitCode: Int32
        var outcome: RunOutcome
        var duration: TimeInterval
        var standardOutput = ""
        var standardError = ""
        var timedOut = false
    }

    /// `capture` collects the output for `--json`; `forwardSignals: false` is for long-lived hosts like `srb mcp`.
    /// `timeout` stops a script that never finishes; a captured run gets no input unless `inheritInput`.
    static func run(
        _ process: Process, capture: Bool, forwardSignals shouldForward: Bool = true, timeout: TimeInterval? = nil, inheritInput: Bool = false
    ) throws -> Result {
        let output = Pipe(), errors = Pipe()
        if capture {
            process.standardOutput = output
            process.standardError = errors
            if !inheritInput { process.standardInput = FileHandle.nullDevice }
        }
        let started = Date()
        try process.run()
        let signals = shouldForward ? SignalForwarding(group: process.processIdentifier) : nil
        let hasTerminal = signals != nil && (!capture || inheritInput) && Foreground.give(to: process.processIdentifier)
        let timedOut = Mutex(false)
        if let timeout {
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                guard process.isRunning else { return }
                timedOut.withLock { $0 = true }
                ProcessGroup.terminate(process.processIdentifier)
            }
        }

        let readers = DispatchGroup()
        let collected = (stdout: Capture(), stderr: Capture())
        if capture {
            for (pipe, sink) in [(output, collected.stdout), (errors, collected.stderr)] {
                readers.enter()
                DispatchQueue.global().async {
                    sink.drain(pipe.fileHandleForReading)
                    readers.leave()
                }
            }
        }
        process.waitUntilExit()
        _ = readers.wait(timeout: .now() + Self.readerGrace)
        if hasTerminal { Foreground.takeBack() }
        signals?.stop()

        let code = exitCode(of: process)
        return Result(
            exitCode: code, outcome: outcome(of: process), duration: Date().timeIntervalSince(started),
            standardOutput: collected.stdout.text, standardError: collected.stderr.text, timedOut: timedOut.withLock { $0 }
        )
    }

    /// The shell's own convention: a script stopped by a signal exits as 128 plus the signal.
    static func exitCode(of process: Process) -> Int32 {
        process.terminationReason == .uncaughtSignal ? 128 + process.terminationStatus : process.terminationStatus
    }

    static func outcome(of process: Process) -> RunOutcome {
        if process.terminationReason == .uncaughtSignal { return .killed }
        return process.terminationStatus == 0 ? .success : .failure(exitCode: process.terminationStatus)
    }

    /// A signal sent to `srb` itself (a `kill`, a closed terminal window) goes on to the script and what it started.
    /// Put back afterwards, so Control-C between two steps of a chain stops `srb`, as it would a shell.
    private final class SignalForwarding {
        private static let forwarded = [SIGINT, SIGTERM, SIGHUP]
        private let sources: [DispatchSourceSignal]

        init(group: pid_t) {
            signal(SIGTTOU, SIG_IGN)
            sources = Self.forwarded.map { number in
                signal(number, SIG_IGN)
                let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
                source.setEventHandler { killpg(group, number) }
                source.resume()
                return source
            }
        }

        func stop() {
            sources.forEach { $0.cancel() }
            (Self.forwarded + [SIGTTOU]).forEach { signal($0, SIG_DFL) }
        }
    }

    /// What a shell does for a command you run: the script's group becomes the terminal's foreground group, so
    /// Control-C reaches it and it may read the keyboard. Without this it is stopped the moment it asks for input.
    private enum Foreground {
        static func give(to group: pid_t) -> Bool {
            guard isatty(STDIN_FILENO) == 1, tcgetpgrp(STDIN_FILENO) == getpgrp(), tcsetpgrp(STDIN_FILENO, group) == 0 else { return false }
            killpg(group, SIGCONT)
            return true
        }

        static func takeBack() {
            tcsetpgrp(STDIN_FILENO, getpgrp())
        }
    }

    /// A background process the script left running can hold the pipes open for ever, so this stops waiting for them.
    private static let readerGrace: TimeInterval = 1

    /// The first 10 MB of one stream. Anything past that is read and dropped, so the script never blocks on a full pipe.
    private final class Capture: Sendable {
        private struct State {
            var data = Data()
            var isTruncated = false
        }

        static let limit = 10_000_000
        private let state = Mutex(State())

        func drain(_ handle: FileHandle) {
            while case let chunk = handle.availableData, !chunk.isEmpty {
                state.withLock { state in
                    let room = Self.limit - state.data.count
                    state.data.append(chunk.prefix(max(0, room)))
                    if chunk.count > room { state.isTruncated = true }
                }
            }
        }

        var text: String {
            state.withLock { String(decoding: $0.data, as: UTF8.self) + ($0.isTruncated ? "\n[output cut off]" : "") }
        }
    }
}
