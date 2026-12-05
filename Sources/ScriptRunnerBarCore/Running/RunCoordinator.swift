import Foundation

/// Owns every live run, so a run never dies with the view that launched it.
@MainActor
public final class RunCoordinator {
    enum StartError: Error, Equatable {
        case alreadyRunning
    }

    public private(set) var activeRuns: [ScriptRun] = []

    public var onRunStateChange: (@MainActor () -> Void)?

    public init() {}

    public func activeRun(for script: Script) -> ScriptRun? {
        activeRuns.first { $0.script.id == script.id }
    }

    /// `onFinish` sees the run already removed from `activeRuns`. With `input`, the script reads that text on standard
    /// input, as when another run's output is sent to it.
    @discardableResult
    public func start(
        _ script: Script,
        arguments: String,
        trace: Bool = false,
        environment: UserEnvironment = UserEnvironment(),
        input: String? = nil,
        onOutput: @escaping @MainActor ([TerminalToken]) -> Void,
        onFinish: @escaping @MainActor (RunOutcome, TimeInterval) -> Void
    ) throws -> ScriptRun {
        guard activeRun(for: script) == nil else { throw StartError.alreadyRunning }

        let run = ScriptRun(script: script, arguments: arguments, trace: trace, environment: environment, pipedText: input)
        let startedAt = run.startedAt
        run.onOutput = onOutput
        // Weak `run`: it owns this closure.
        run.onFinish = { [weak self, weak run] outcome in
            self?.activeRuns.removeAll { $0 === run }
            onFinish(outcome, Date().timeIntervalSince(startedAt))
            self?.onRunStateChange?()
        }

        try run.start()
        activeRuns.append(run)
        onRunStateChange?()
        return run
    }

    public func stopAll() {
        activeRuns.forEach { $0.stop() }
    }

    /// Blocks: the app exits before a delayed SIGKILL could fire, so scripts get up to
    /// `patience` to clean up, then whatever is left is killed now.
    public func stopAllBeforeQuit(patience: Duration = .seconds(1)) {
        stopAll()
        let deadline = ContinuousClock.now + patience
        while activeRuns.contains(where: \.isGroupAlive), ContinuousClock.now < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        activeRuns.forEach { $0.kill() }
    }
}
