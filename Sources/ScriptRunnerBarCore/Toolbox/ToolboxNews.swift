import Foundation

/// Which built-ins are new to someone, so the picker can point them out. Each release lists what it added; the
/// preferences remember the newest release the person has already looked at.
public extension Toolbox {
    private static let additions: [(version: String, filenames: Set<String>)] = [
        ("3.0.0", [
            // Git
            "git-changelog.sh", "git-large-files.sh", "gh-prs.sh", "gh-ci-status.sh", "git-identity.sh", "git-reflog.sh",
            "git-experts.sh", "git-undo-commit.sh", "git-worktrees.sh",
            // Dev
            "todo-finder.sh", "loc-count.sh", "env-diff.sh", "outdated-deps.sh", "project-open.sh", "docker-status.sh",
            "path-inspect.sh", "env-inspect.sh", "project-commands.py", "json-to-types.py", "gitignore.py",
            // Xcode
            "xcode-info.sh", "simulators.py", "simulator-status-bar.sh", "simulator-appearance.sh", "crash-reports.py", "switch-xcode.sh",
            // Network
            "port-check.py", "wait-until-up.sh", "http-timing.sh",
            // Text
            "cron-explain.py", "sort-lines.py", "text-stats.py", "csv-markdown.py", "date-calc.py", "unit-convert.py",
            "url-parse.py", "number-base.py",
            // Files
            "file-diff.sh", "find-duplicates.py", "file-info.sh", "recent-changes.sh", "archive-peek.py",
            "folder-tree.py",
            // System
            "find-process.sh", "launch-agents.sh", "top-processes.sh", "app-inventory.sh",
            // Productivity
            "world-clock.py", "timer.sh", "work-log.sh", "screen-text.sh", "browser-link.sh",
        ]),
    ]

    static var latestAdditionVersion: String { additions.last?.version ?? AppVersion.current }

    /// The built-ins added after `lastSeen`. With no record, a person is taken to have seen 2.1.0 and what came before.
    static func newScripts(since lastSeen: String?) -> Set<ToolboxScript.ID> {
        let baseline = lastSeen ?? "2.1.0"
        let filenames = additions
            .filter { $0.version.compare(baseline, options: .numeric) == .orderedDescending }
            .reduce(into: Set<String>()) { $0.formUnion($1.filenames) }
        return Set(scripts.filter { filenames.contains($0.filename) }.map(\.id))
    }
}
