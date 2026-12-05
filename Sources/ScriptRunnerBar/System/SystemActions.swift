import AppKit
import ScriptRunnerBarCore
import UniformTypeIdentifiers

/// The macOS services SwiftUI has no API for.
@MainActor
enum SystemActions {
    private static var iconCache: [String: NSImage] = [:]

    static func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    static func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func clipboardText() -> String? {
        NSPasteboard.general.string(forType: .string)
    }

    /// Finder's icon for the file, cached because lists redraw often.
    static func icon(for url: URL) -> NSImage {
        if let cached = iconCache[url.path] { return cached }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        iconCache[url.path] = icon
        return icon
    }

    static func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    /// Fires the app menu's Settings item (found by its Command-comma key), which
    /// SwiftUI's Settings scene provides; there is no public call to open it.
    static func showSettings() {
        NSApp.activate()
        let item = NSApp.mainMenu?.items.first?.submenu?.items.first { $0.keyEquivalent == "," }
        if let item, let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
    }

    /// Reopens the app as a Dock click does, which macOS always honours;
    /// `NSApp.activate()` is refused while another app is active.
    static func showMainWindow() {
        NSApp.windows.first { $0.identifier?.rawValue == WindowID.main }?.collectionBehavior.insert(.moveToActiveSpace)
        NSWorkspace.shared.open(Bundle.main.bundleURL)
    }

    static func beep() {
        NSSound.beep()
    }

    /// Asks where to save, then writes. Cancelling isn't an error.
    static func save(_ text: String, suggestedFilename: String) throws {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedFilename
        panel.allowedContentTypes = [.log, .plainText]
        panel.canCreateDirectories = true
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    struct AppleScriptError: LocalizedError {
        let errorDescription: String?
    }

    /// A question with a Cancel and one named action. Returns whether the action was chosen.
    static func confirm(title: String, message: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: button)
        NSApp.activate()
        return alert.runModal() == .alertSecondButtonReturn
    }

    static func chooseSaveURL(name: String) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        NSApp.activate()
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseFolder(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.message = message
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        NSApp.activate()
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseOpenURL(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.message = message
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        NSApp.activate()
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Terminals that are installed, so Settings only offers what will work. Terminal itself always is.
    static func installedTerminalApps() -> [TerminalApp] {
        TerminalApp.allCases.filter {
            $0 == .terminal || NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleIdentifier) != nil
        }
    }

    static func launch(_ terminal: TerminalApp, running command: String) throws {
        switch terminal.invocation(running: command) {
        case .appleScript(let source):
            try runAppleScript(source)
        case .open(let app, let arguments):
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            process.arguments = ["-na", app] + arguments
            try process.run()
        }
    }

    /// The first run asks permission to control the terminal (Info.plist explains why).
    static func runAppleScript(_ source: String) throws {
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            throw AppleScriptError(errorDescription: error[NSAppleScript.errorMessage] as? String ?? "AppleScript failed.")
        }
    }
}
