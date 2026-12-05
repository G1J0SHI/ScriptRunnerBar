import AppIntents
import AppKit
import ScriptRunnerBarCore

/// "Run Script" for Shortcuts and Spotlight. It opens a `scriptrunnerbar://` link, so the usual
/// ask-first rules apply, and a script that asks for confirmation always does.
struct RunScriptIntent: AppIntent {
    static let title: LocalizedStringResource = "Run Script"
    static let description = IntentDescription(
        "Runs one of your ScriptRunnerBar scripts. ScriptRunnerBar asks before running it unless you have allowed it."
    )
    static let openAppWhenRun = true

    @Parameter(title: "Script", description: "The script\u{2019}s name or file name.")
    var script: String

    @Parameter(title: "Arguments", description: "Passed to the script, like on the command line.")
    var arguments: String?

    @MainActor
    func perform() async throws -> some IntentResult {
        var link = ScriptLink(action: .run, target: script)
        link.arguments = arguments?.isEmpty == false ? arguments : nil
        NSWorkspace.shared.open(link.url)
        return .result()
    }
}

struct ScriptRunnerBarShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RunScriptIntent(),
            phrases: ["Run a script in \(.applicationName)"],
            shortTitle: "Run Script",
            systemImageName: "terminal"
        )
    }
}
