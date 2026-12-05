import Foundation

/// Finds git repositories under the folders you keep code in, for `# @arg project: repo`.
public enum RepoDiscovery {
    public static let defaultRootNames = [
        "Code", "Developer", "Projects", "src", "dev", "work", "repos", "workspace", "git", "GitHub", "Documents/GitHub",
    ]
    private static let skipped: Set<String> = ["node_modules", "Pods", "build", "DerivedData", "vendor", "venv"]

    public static func defaultRoots(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        defaultRootNames.map { home.appendingPathComponent($0, isDirectory: true) }
    }

    /// The folders someone chose in Settings, or the usual places when they chose none.
    public static func roots(for environment: UserEnvironment, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        let chosen = environment.expandedCodeFolders(home: home.path)
        return chosen.isEmpty ? defaultRoots(home: home) : chosen.map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// Folders holding a `.git` (a folder, or the file a worktree has). A repository is not searched inside.
    public static func repos(under roots: [URL], maxDepth: Int = 3, limit: Int = 500) -> [URL] {
        var found: [URL] = []
        var seen: Set<String> = []
        var queue: [(url: URL, depth: Int)] = roots.map { ($0, 0) }
        let fileManager = FileManager.default

        while !queue.isEmpty, found.count < limit {
            let (folder, depth) = queue.removeFirst()
            guard let children = try? fileManager.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
            ) else { continue }

            for child in children.sorted(by: { $0.path < $1.path }) {
                guard (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                      !skipped.contains(child.lastPathComponent)
                else { continue }
                let real = child.resolvingSymlinksInPath()
                if fileManager.fileExists(atPath: real.appendingPathComponent(".git").path) {
                    if seen.insert(real.path).inserted { found.append(child) }
                } else if depth + 1 < maxDepth {
                    queue.append((child, depth + 1))
                }
            }
        }
        return found.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }
}
