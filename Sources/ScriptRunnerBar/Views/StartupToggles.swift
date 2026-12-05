import SwiftUI

struct StartupToggles: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Toggle("Launch at Login", isOn: Binding(
            get: { model.launchAtLogin },
            set: { _ in model.toggleLaunchAtLogin() }
        ))
        Toggle(isOn: Binding(
            get: { model.isGlobalHotKeyEnabled },
            set: { model.setGlobalHotKeyEnabled($0) }
        )) {
            Text("Global shortcuts: \(GlobalHotKey.Shortcut.showWindow.displayString) and \(GlobalHotKey.Shortcut.quickRun.displayString)")
            Text("From any app, \(GlobalHotKey.Shortcut.showWindow.displayString) opens the window in its filter and \(GlobalHotKey.Shortcut.quickRun.displayString) opens Quick Run.")
        }
    }
}
