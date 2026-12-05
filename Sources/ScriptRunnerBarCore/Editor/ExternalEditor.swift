import Foundation

/// The editor to hand a script to for the times the built-in one isn't enough.
public enum ExternalEditor: String, CaseIterable, Codable, Identifiable, Sendable {
    case system, vscode, cursor, zed, xcode

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: "Default app for scripts"
        case .vscode: "Visual Studio Code"
        case .cursor: "Cursor"
        case .zed: "Zed"
        case .xcode: "Xcode"
        }
    }

    public var bundleIdentifier: String? {
        switch self {
        case .system: nil
        case .vscode: "com.microsoft.VSCode"
        case .cursor: "com.todesktop.230313mzl4w4u92"
        case .zed: "dev.zed.Zed"
        case .xcode: "com.apple.dt.Xcode"
        }
    }

    /// The command line that opens `path`, at `line` when the editor can. A command-line tool is used when it
    /// is installed, since it jumps to the line; otherwise the app is asked to open the file.
    public func command(path: String, line: Int?, findTool: (String) -> String? = { ToolLookup.executable(named: $0) }) -> [String] {
        let location = line.map { "\(path):\($0)" } ?? path
        switch self {
        case .system:
            return ["/usr/bin/open", path]
        case .vscode:
            return findTool("code").map { [$0, "--goto", location] } ?? ["/usr/bin/open", "-b", bundleIdentifier ?? "", path]
        case .cursor:
            return findTool("cursor").map { [$0, "--goto", location] } ?? ["/usr/bin/open", "-b", bundleIdentifier ?? "", path]
        case .zed:
            return findTool("zed").map { [$0, location] } ?? ["/usr/bin/open", "-b", bundleIdentifier ?? "", path]
        case .xcode:
            guard let line, let tool = findTool("xed") else { return ["/usr/bin/open", "-b", bundleIdentifier ?? "", path] }
            return [tool, "--line", String(line), path]
        }
    }
}

/// What to do when a file changes on disk while it's open in the editor.
public enum ExternalChangePolicy {
    public enum Decision: Equatable, Sendable {
        case nothing
        case reload
        case conflict
    }

    public static func decide(diskModifiedAt: Date?, loadedAt: Date?, hasUnsavedEdits: Bool) -> Decision {
        guard let diskModifiedAt, let loadedAt, diskModifiedAt.timeIntervalSince(loadedAt) > 0.001 else { return .nothing }
        return hasUnsavedEdits ? .conflict : .reload
    }
}
