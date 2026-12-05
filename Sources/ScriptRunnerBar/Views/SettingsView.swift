import ScriptRunnerBarCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var isChoosingFolder = false
    @State private var isConfirmingClearHistory = false
    @AppStorage(AppSettings.fontSizeKey) private var fontSize = AppSettings.defaultFontSize
    @AppStorage(AppSettings.notificationRuleKey) private var notificationRule = AppSettings.NotificationRule.smart
    @AppStorage(AppSettings.autoCloseMinutesKey) private var autoCloseMinutes = 0
    @AppStorage(AppSettings.externalEditorKey) private var externalEditor = ExternalEditor.system
    @AppStorage(AppSettings.showMinimapKey) private var showMinimap = true

    var body: some View {
        Form {
            LabeledContent("Scripts folder") {
                HStack {
                    Text(model.scriptsDirectory.abbreviatedPath)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button("Choose\u{2026}") { isChoosingFolder = true }
                        .accessibilityLabel("Choose scripts folder")
                }
            }
            StartupToggles()
            LabeledContent("Run history") {
                Button("Clear\u{2026}") { isConfirmingClearHistory = true }
                    .disabled(model.history.records.isEmpty && model.runLogs.isEmpty)
                    .accessibilityLabel("Clear run history")
            }
            .clearHistoryConfirmation(isPresented: $isConfirmingClearHistory, model: model)

            Section("Editing") {
                Toggle(isOn: $showMinimap) {
                    Text("Show minimap")
                    Text("A narrow overview of the whole script beside the editor. Click or drag it to scroll.")
                }
                Picker(selection: $externalEditor) {
                    ForEach(ExternalEditor.allCases) { Text($0.displayName).tag($0) }
                } label: {
                    Text("External editor")
                    Text("Used by \u{201C}Open in External Editor\u{201D} and when you \u{2318}-click a function from another file.")
                }
            }

            TerminalSettings()
            AutomationSettings()
            ChainsSettings()
            SharingSettings()
            AssistantsSettings()
            EnvironmentSettings()

            Section("Links") {
                @Bindable var model = model
                Picker(selection: $model.linkPolicy.mode) {
                    Text("Ask first").tag(LinkPolicy.Mode.ask)
                    Text("Only scripts I\u{2019}ve allowed").tag(LinkPolicy.Mode.allowedOnly)
                    Text("Off").tag(LinkPolicy.Mode.off)
                } label: {
                    Text("Run scripts from scriptrunnerbar:// links")
                    Text("For Raycast, Shortcuts and browsers. Showing and editing a script never needs permission.")
                }
                LabeledContent("Always allowed") {
                    Button("Forget All") { model.forgetAllowedLinks() }
                        .disabled(model.linkPolicy.allowed.isEmpty)
                    Text("\(model.linkPolicy.allowed.count)").foregroundStyle(.secondary)
                }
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
