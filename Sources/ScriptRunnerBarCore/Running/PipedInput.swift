import Foundation

/// Text handed to a run on standard input, as when one script's output is sent to another.
/// The run also gets `SRB_INPUT=stdin`, so scripts never guess from stdin (under cron it can be an open pipe).
public enum PipedInput {
    public static let variable = "SRB_INPUT"
    public static let value = "stdin"

    /// Joins `text` to `process` as its input. Call before `run()`, then `send()` the result once it has started:
    /// a text bigger than the pipe's buffer would otherwise block until the script reads it.
    static func attach(_ text: String, to process: Process) -> Sender {
        let pipe = Pipe()
        process.standardInput = pipe
        var environment = process.environment ?? ProcessInfo.processInfo.environment
        environment[variable] = value
        process.environment = environment
        // A script that exits without reading its input would otherwise end the app with SIGPIPE.
        _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        return Sender(handle: pipe.fileHandleForWriting, data: Data(text.utf8))
    }

    struct Sender: Sendable {
        let handle: FileHandle
        let data: Data

        /// Writes in the background, then closes, which the script sees as the end of its input.
        func send() {
            DispatchQueue.global(qos: .userInitiated).async { [handle, data] in
                try? handle.write(contentsOf: data)
                try? handle.close()
            }
        }

        /// For a run that never started.
        func cancel() { try? handle.close() }
    }
}
