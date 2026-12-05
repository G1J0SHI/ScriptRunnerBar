import Foundation

/// What a built-in can do besides print, so the picker can say so before you add it.
public enum ToolboxEffect: String, CaseIterable, Sendable {
    case clipboardRead, clipboardWrite, files, repositories, commits, settings, processes, server, admin, simulator, permission

    public var title: String {
        switch self {
        case .clipboardRead: "Reads your clipboard"
        case .clipboardWrite: "Puts a result on your clipboard"
        case .files: "Can create, rename or write files"
        case .repositories: "Fetches and fast-forwards repositories"
        case .commits: "Changes commits, branches or worktrees"
        case .settings: "Changes a setting"
        case .processes: "Can stop running programs"
        case .server: "Starts a server until you stop it"
        case .admin: "Asks for your administrator password"
        case .simulator: "Acts on the booted Simulator"
        case .permission: "May ask macOS for permission"
        }
    }
}

public extension ToolboxScript {
    var arguments: [ArgumentSpec] { metadata.arguments }

    var effects: [ToolboxEffect] {
        let found = ToolboxEffects.clipboardUse(of: self).union(ToolboxEffects.declared[filename] ?? [])
        return ToolboxEffect.allCases.filter(found.contains)
    }
}

/// The effects that can't be read off the script. A test searches every script for the commands that cause each of
/// them and fails if one isn't listed here, so this can't quietly fall behind.
enum ToolboxEffects {
    static let declared: [String: Set<ToolboxEffect>] = [
        // Files
        "bulk-rename.py": [.files], "resize-images.sh": [.files], "convert-images.sh": [.files], "work-log.sh": [.files],
        "qr-code.sh": [.files], "speed-test.sh": [.files], "simulator-screenshot.sh": [.files, .simulator],
        "clipboard-history.sh": [.files, .settings], "gitignore.py": [.files],
        // Repositories, programs, servers and passwords
        "git-sync-all.sh": [.repositories], "kill-port.sh": [.processes], "serve-folder.sh": [.server],
        "flush-dns.sh": [.admin, .settings], "switch-xcode.sh": [.admin, .settings],
        "git-undo-commit.sh": [.commits], "git-worktrees.sh": [.commits],
        // Settings
        "keep-awake.sh": [.settings],
        // The Simulator
        "simulator-status-bar.sh": [.simulator], "simulator-appearance.sh": [.simulator],
        "simulator-open-link.sh": [.simulator], "simulator-push.sh": [.simulator],
        // Other apps and the screen
        "browser-link.sh": [.permission], "screen-text.sh": [.permission],
    ]

    /// Python scripts get `copy()` and `paste()` from a shared snippet, so only a call counts, not the definition.
    /// Shell scripts call `pbcopy` themselves, and read through `paste_input` (piped text, or else `pbpaste`).
    static func clipboardUse(of tool: ToolboxScript) -> Set<ToolboxEffect> {
        let code = tool.contents.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
        let isPython = tool.filename.hasSuffix(".py")
        let writes = isPython ? pythonCall("copy") : try? NSRegularExpression(pattern: #"\bpbcopy\b"#)
        let reads = isPython ? pythonCall("paste") : try? NSRegularExpression(pattern: #"\b(pbpaste|paste_input)\b"#)
        var found: Set<ToolboxEffect> = []
        for line in code where !line.contains("def copy(") && !line.contains("def paste(") {
            let text = String(line), range = NSRange(text.startIndex..., in: text)
            if writes?.firstMatch(in: text, range: range) != nil { found.insert(.clipboardWrite) }
            if reads?.firstMatch(in: text, range: range) != nil { found.insert(.clipboardRead) }
        }
        return found
    }

    private static func pythonCall(_ name: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: #"(^|[^\w.])"# + name + #"\("#)
    }
}
