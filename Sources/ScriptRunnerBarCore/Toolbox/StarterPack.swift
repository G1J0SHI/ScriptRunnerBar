import Foundation

/// A handful of built-ins that go together, so a first run starts from "I write iOS apps" instead of a list of a hundred.
/// A pack only picks scripts; the picker adds or removes them like any other tick.
public struct StarterPack: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let summary: String
    public let symbol: String
    let filenames: [String]

    public var scriptIDs: Set<ToolboxScript.ID> {
        Set(Toolbox.scripts.filter { filenames.contains($0.filename) }.map(\.id))
    }

    public static let all: [StarterPack] = [
        StarterPack(
            id: "everyday", title: "Everyday", summary: "Timers, clipboard, passwords and a Mac that stays healthy", symbol: "sun.max",
            filenames: [
                "timer.sh", "work-log.sh", "clipboard-history.sh", "clipboard-clean.sh", "qr-code.sh", "world-clock.py",
                "password.sh", "uuid.sh", "timestamp.py", "screen-text.sh", "mac-health.sh", "keep-awake.sh",
            ]
        ),
        StarterPack(
            id: "ios", title: "iOS & Xcode", summary: "Simulators, screenshots, push tests, profiles and crash reports", symbol: "iphone",
            filenames: [
                "xcode-info.sh", "switch-xcode.sh", "simulators.py", "simulator-screenshot.sh", "simulator-status-bar.sh", "simulator-appearance.sh",
                "simulator-open-link.sh", "simulator-push.sh", "simulator-app-folder.sh", "provisioning-profiles.py", "crash-reports.py",
                "dev-caches.sh",
            ]
        ),
        StarterPack(
            id: "git", title: "Git & GitHub", summary: "Every repo at a glance: dashboard, standup, sync, pull requests and CI", symbol: "arrow.triangle.branch",
            filenames: [
                "git-dashboard.sh", "git-sync-all.sh", "git-recent-branches.sh", "git-stale-branches.sh", "git-open-remote.sh",
                "git-identity.sh", "git-standup.sh", "git-changelog.sh", "git-reflog.sh", "git-experts.sh", "git-large-files.sh",
                "gh-prs.sh", "gh-ci-status.sh", "git-undo-commit.sh", "git-worktrees.sh",
            ]
        ),
        StarterPack(
            id: "web", title: "Web & APIs", summary: "JSON, tokens, headers, certificates, ports and local servers", symbol: "network",
            filenames: [
                "format-json.py", "json-query.py", "decode-jwt.py", "encode-decode.py", "http-headers.sh", "http-timing.sh",
                "url-parse.py", "ssl-check.sh", "dns-lookup.sh", "localhost.sh", "serve-folder.sh", "kill-port.sh",
                "listening-ports.sh", "wait-until-up.sh", "regex-test.py", "json-to-types.py",
            ]
        ),
        StarterPack(
            id: "tidy", title: "Tidy & Troubleshoot", summary: "Find what eats disk, memory and bandwidth, and clear it out", symbol: "wrench.and.screwdriver",
            filenames: [
                "mac-health.sh", "top-processes.sh", "storage.sh", "big-files.sh", "dev-caches.sh", "find-node-modules.sh",
                "find-duplicates.py", "app-inventory.sh", "launch-agents.sh", "find-process.sh", "network-info.sh", "speed-test.sh",
            ]
        ),
    ]

    /// Every pack's scripts are in `shown`, so choosing the pack again would change nothing.
    public func isFullySelected(in shown: Set<ToolboxScript.ID>) -> Bool {
        scriptIDs.isSubset(of: shown)
    }
}
