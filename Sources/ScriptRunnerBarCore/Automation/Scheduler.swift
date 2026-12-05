import Foundation

/// Runs scripts when their schedules fall due. It owns no timer of its own in tests: `tick(at:)` does the work, so a
/// fake clock can step through days. The app calls `start()` for a real one, and `tick` again after the Mac wakes.
@MainActor
public final class Scheduler {
    public struct Job: Equatable, Sendable {
        public let scriptID: String
        public let schedule: Schedule

        public init(scriptID: String, schedule: Schedule) {
            self.scriptID = scriptID
            self.schedule = schedule
        }
    }

    private struct Entry {
        let job: Job
        var due: Date?
    }

    private var entries: [Entry] = []
    private var timer: Timer?
    private var lastRun: [String: Date] = [:]
    private let clock: () -> Date
    private let calendar: Calendar
    private let minimumGap: TimeInterval
    private let run: (String) -> Void

    /// `minimumGap` stops a script that triggers itself from running in a loop.
    public init(
        clock: @escaping () -> Date = Date.init, calendar: Calendar = .current, minimumGap: TimeInterval = 30, run: @escaping (String) -> Void
    ) {
        self.clock = clock
        self.calendar = calendar
        self.minimumGap = minimumGap
        self.run = run
    }

    /// Replaces every job. Each starts counting from now.
    public func setJobs(_ jobs: [Job]) {
        let now = clock()
        entries = jobs.map { Entry(job: $0, due: $0.schedule.nextRun(after: now, calendar: calendar)) }
        reschedule()
    }

    public var upcoming: [(scriptID: String, due: Date)] {
        entries.compactMap { entry in entry.due.map { (entry.job.scriptID, $0) } }.sorted { $0.due < $1.due }
    }

    /// Runs what is due at `now`. A Mac that slept through several runs of one job runs it once, not once per miss.
    public func tick(at now: Date? = nil) {
        let now = now ?? clock()
        for index in entries.indices {
            guard let due = entries[index].due, due <= now else { continue }
            entries[index].due = entries[index].job.schedule.nextRun(after: now, calendar: calendar)
            fire(entries[index].job.scriptID, at: now)
        }
        reschedule()
    }

    /// `login` and `wake` jobs.
    public func fire(_ event: Schedule.Event) {
        let now = clock()
        for entry in entries where entry.job.schedule.trigger == .event(event) { fire(entry.job.scriptID, at: now) }
    }

    public func start() { reschedule() }

    public func stop() {
        timer?.invalidate()
        timer = nil
        entries = []
    }

    private func fire(_ scriptID: String, at now: Date) {
        if let last = lastRun[scriptID], now.timeIntervalSince(last) < minimumGap { return }
        lastRun[scriptID] = now
        run(scriptID)
    }

    private func reschedule() {
        timer?.invalidate()
        timer = nil
        guard let next = entries.compactMap(\.due).min() else { return }
        let fireTimer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(fireTimer, forMode: .common)
        timer = fireTimer
    }
}
