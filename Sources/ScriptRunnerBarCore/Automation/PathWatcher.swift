import Foundation

/// Calls `onChange` once after a folder (or file) stops changing, however many changes there were.
/// A download that writes a thousand times is one event, a second after it finishes.
public final class PathWatcher: @unchecked Sendable {
    private let url: URL
    private let debounce: TimeInterval
    private let queue: DispatchQueue
    private let onChange: @Sendable () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?

    public init(url: URL, debounce: TimeInterval = 1.0, queue: DispatchQueue = .main, onChange: @escaping @Sendable () -> Void) {
        self.url = url
        self.debounce = debounce
        self.queue = queue
        self.onChange = onChange
    }

    deinit { stop() }

    /// False when the path doesn't exist, so a mistyped `@watch` can be reported instead of silently doing nothing.
    @discardableResult
    public func start() -> Bool {
        guard source == nil else { return true }
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return false }
        let watcher = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .extend, .delete, .rename, .link], queue: queue
        )
        watcher.setEventHandler { [weak self] in self?.changed() }
        watcher.setCancelHandler { close(descriptor) }
        source = watcher
        watcher.resume()
        return true
    }

    public func stop() {
        pending?.cancel()
        pending = nil
        source?.cancel()
        source = nil
    }

    private func changed() {
        pending?.cancel()
        let item = DispatchWorkItem { [onChange] in onChange() }
        pending = item
        queue.asyncAfter(deadline: .now() + debounce, execute: item)
    }
}
