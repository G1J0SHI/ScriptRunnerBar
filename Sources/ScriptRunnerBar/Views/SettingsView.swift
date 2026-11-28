import SwiftUI

/// The Settings window (Command-comma).
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var isChoosingFolder = false
    @AppStorage(AppSettings.fontSizeKey) private var fontSize = AppSettings.defaultFontSize
    @AppStorage(AppSettings.notificationRuleKey) private var notificationRule = AppSettings.NotificationRule.smart
    @AppStorage(AppSettings.autoCloseMinutesKey) private var autoCloseMinutes = 0

    var body: some View {
        Form {
            LabeledContent("Scripts folder") {
                HStack {
                    Text((model.scriptsDirectory.path as NSString).abbreviatingWithTildeInPath)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button("Choose\u{2026}") { isChoosingFolder = true }
                        .accessibilityLabel("Choose scripts folder")
                }
            }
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
            LabeledContent("Run history") {
                Button("Clear") { model.clearHistory() }
                    .disabled(model.history.records.isEmpty)
                    .accessibilityLabel("Clear run history")
            }

            Section("Output") {
                LabeledContent("Text size") {
                    Stepper("\(Int(fontSize)) pt", value: $fontSize, in: AppSettings.fontSizes, step: 1)
                        .accessibilityLabel("Output text size, \(Int(fontSize)) points")
                }
                Picker(selection: $notificationRule) {
                    ForEach(AppSettings.NotificationRule.allCases) { Text($0.title).tag($0) }
                } label: {
                    Text("Notify when a run finishes")
                    Text("Repeating runs notify only when they start failing or recover.")
                }
                Picker(selection: $autoCloseMinutes) {
                    ForEach(AppSettings.autoCloseChoices, id: \.self) { minutes in
                        Text(minutes == 0 ? "Never" : "After \(minutes) minutes").tag(minutes)
                    }
                } label: {
                    Text("Close successful tabs")
                    Text("Only tabs you aren\u{2019}t looking at. Failed runs stay open.")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .scriptsFolderPicker(isPresented: $isChoosingFolder, model: model)
        .appAlert(model)
    }
}
