import Foundation

public enum RunOutcome: Equatable, Codable, Sendable {
    case success
    case failure(exitCode: Int32)
    case killed

    public var statusDescription: String {
        switch self {
        case .success: "Succeeded"
        case .failure(let code): "Failed (exit \(code))"
        case .killed: "Stopped"
        }
    }

    public var hint: String? {
        guard case .failure(let code) = self else { return nil }
        return switch code {
        case 126: "The file isn't executable. Try: chmod +x <script>"
        case 127: "A command in the script wasn't found. Check it is installed and on your PATH."
        case 130: "Interrupted (Control-C)."
        case 137: "Killed (SIGKILL), often by the system running out of memory."
        case 143: "Terminated (SIGTERM)."
        case 2: "Misuse of a shell command, or a script's own usage error."
        default: nil
        }
    }

    public func summaryLine(duration: TimeInterval) -> String {
        let elapsed = RunDuration.string(from: duration)
        return switch self {
        case .success: "[ finished successfully in \(elapsed) ]"
        case .failure(let code): "[ exited with code \(code) after \(elapsed) ]"
        case .killed: "[ stopped after \(elapsed) ]"
        }
    }
}

public enum RunDuration {
    public static func string(from interval: TimeInterval) -> String {
        let interval = max(0, interval)
        // String(format:), not formatted(), which would change with the user's locale.
        // 9.95, not 10: "%.1f" would render 9.97 as "10.0s".
        if interval < 9.95 { return String(format: "%.1fs", interval) }

        let totalSeconds = Int(interval.rounded())
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60

        if hours > 0 { return String(format: "%dh %02dm", hours, minutes) }
        if minutes > 0 { return String(format: "%dm %02ds", minutes, seconds) }
        return "\(seconds)s"
    }
}
