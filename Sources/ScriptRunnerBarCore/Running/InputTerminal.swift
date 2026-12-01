import Darwin
import Foundation

/// Tools print prompts like `read -p` only when stdin is a terminal, so a pipe would hide them.
/// Output still goes through a pipe and there's no controlling terminal, so sudo is unchanged.
final class InputTerminal {
    let scriptSide: FileHandle
    private var writer: FileHandle?

    init?() {
        var writerFD: Int32 = 0
        var scriptFD: Int32 = 0
        guard openpty(&writerFD, &scriptFD, nil, nil, nil) == 0 else { return nil }
        var attributes = termios()
        if tcgetattr(scriptFD, &attributes) == 0 {
            attributes.c_lflag &= ~tcflag_t(ECHO | ECHONL)
            tcsetattr(scriptFD, TCSANOW, &attributes)
        }
        // Never block the app: a script that isn't reading just misses input
        // beyond the terminal's small buffer.
        _ = fcntl(writerFD, F_SETFL, fcntl(writerFD, F_GETFL) | O_NONBLOCK)
        scriptSide = FileHandle(fileDescriptor: scriptFD, closeOnDealloc: true)
        writer = FileHandle(fileDescriptor: writerFD, closeOnDealloc: true)
    }

    func write(_ text: String) {
        try? writer?.write(contentsOf: Data(text.utf8))
    }

    /// Control-D, as in Terminal: only at the start of a line does the reader see end of file.
    func sendEndOfFile() {
        write("\u{04}")
    }

    func releaseScriptSide() {
        try? scriptSide.close()
    }

    func close() {
        try? writer?.close()
        writer = nil
    }
}
