import Foundation

/// Reads on one serial queue and forwards chunks, then the end, via DispatchQueue.main.async to keep
/// their order. Never blocks: a process the script left running can hold the pipe open forever.
actor PipeReader {
    nonisolated private let queue = DispatchSerialQueue(label: "ScriptRunnerBar.PipeReader")
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let handle: FileHandle
    private let onData: @MainActor @Sendable (Data) -> Void
    private var source: DispatchSourceRead?
    private var buffer = [UInt8](repeating: 0, count: 64 * 1024)

    init(_ handle: FileHandle, onData: @escaping @MainActor @Sendable (Data) -> Void) {
        self.handle = handle
        self.onData = onData
        let source = DispatchSource.makeReadSource(fileDescriptor: handle.fileDescriptor, queue: queue)
        self.source = source
        source.setEventHandler { [weak self] in
            self?.assumeIsolated { reader in _ = reader.readChunk() }
        }
        source.activate()
    }

    deinit {
        source?.cancel()
    }

    /// After the script exits: drains what's already in the pipe with a non-blocking poll
    /// (it may never close), then calls `end` after the last chunk.
    nonisolated func finish(then end: @escaping @MainActor @Sendable () -> Void) {
        queue.async { [self] in
            assumeIsolated { reader in
                var descriptor = pollfd(fd: reader.handle.fileDescriptor, events: Int16(POLLIN), revents: 0)
                while reader.source != nil, poll(&descriptor, 1, 0) > 0, reader.readChunk() {}
                reader.stopReading()
                DispatchQueue.main.async { end() }
            }
        }
    }

    private func readChunk() -> Bool {
        let count = read(handle.fileDescriptor, &buffer, buffer.count)
        guard count > 0 else {
            if count == 0 { stopReading() } // every writer has closed the pipe
            return false
        }
        let data = Data(buffer[..<count])
        let onData = onData
        DispatchQueue.main.async { onData(data) }
        return true
    }

    private func stopReading() {
        source?.cancel()
        source = nil
    }
}
