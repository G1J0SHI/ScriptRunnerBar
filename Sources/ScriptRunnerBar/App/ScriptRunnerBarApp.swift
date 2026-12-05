import SwiftUI

enum WindowID {
    static let main = "main"
}

@main
struct ScriptRunnerBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        let model = appDelegate.model

        Window("ScriptRunnerBar", id: WindowID.main) {
            MainView().environment(model)
        }
        .defaultSize(width: 700, height: 600)
        .windowResizability(.contentMinSize)
        .commands { AppCommands(model: model) }

        Settings {
            SettingsView().environment(model)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var statusItem: StatusItemController?
    private lazy var services = ServicesProvider(model: model)

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
        statusItem = StatusItemController(model: model)
        NSApp.servicesProvider = services
        NSUpdateDynamicServices()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// `scriptrunnerbar://` links, from Raycast, Shortcuts, a browser or `srb`.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { model.handle(url) }
    }

    /// No script outlives the app.
    func applicationWillTerminate(_ notification: Notification) {
        model.stopAllBeforeQuit()
    }
}
