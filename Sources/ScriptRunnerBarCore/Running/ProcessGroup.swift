import Foundation

/// A script and everything it started share one process group, so stopping the group stops them all.
public enum ProcessGroup {
    public static let stopGracePeriod: TimeInterval = 2

    /// SIGTERM now, then SIGKILL for whatever is left after `grace`, so a script that ignores SIGTERM still ends.
    public static func terminate(_ group: pid_t, after grace: TimeInterval = stopGracePeriod) {
        guard group > 0 else { return }
        killpg(group, SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + grace) { killpg(group, SIGKILL) }
    }
}
