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
            Text("Show window with \(GlobalHotKey.displayString) from any app")
            Text("Opens straight into the filter: type a name, press Return to run it.")
        }
    }
}
