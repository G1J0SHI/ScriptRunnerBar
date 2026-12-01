import ScriptRunnerBarCore
import SwiftUI

struct OnboardingSheet: View {
    @Environment(AppModel.self) private var model
    @State private var shownBuiltIns: Set<ToolboxScript.ID> = []
    @State private var isChoosingFolder = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Set up ScriptRunnerBar")
                .font(.title.bold())

            section("Scripts folder", detail: "Executable scripts in this folder, and its subfolders, are listed. It's created if it doesn't exist yet.") {
                folderRow
            }

            section("Built-in scripts", detail: "Tick the ones you want in your list. They run straight from the app.") {
                BuiltInPicker(shown: $shownBuiltIns, minListHeight: 160)
            }

            section("Startup") {
                VStack(alignment: .leading, spacing: 10) { StartupToggles() }
                    .toggleStyle(.checkbox)
            }

            HStack {
                Spacer()
                Button("Done") { model.dismissOnboarding() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: 600, height: 740)
        .scriptsFolderPicker(isPresented: $isChoosingFolder, model: model)
        .appAlert(model)
        .onAppear { shownBuiltIns = Set(Toolbox.scripts.filter(model.isShown).map(\.id)) }
        // However it closes, Done or Esc, the ticks aren't lost.
        .onDisappear { model.showBuiltIns(shownBuiltIns) }
    }

    private func section(_ title: String, detail: String? = nil, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            if let detail {
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
    }

    private var folderRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.fill")
                .font(.title2)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.scriptsDirectory.abbreviatedPath)
                    .font(.body.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(scriptCountDescription)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Choose\u{2026}") { isChoosingFolder = true }
                .buttonStyle(.glass)
                .accessibilityLabel("Choose scripts folder")
        }
        .padding(12)
        .glassEffect(.regular, in: .rect(cornerRadius: 14))
    }

    private var scriptCountDescription: String {
        let count = model.scripts.filter(\.isUserFile).count
        return count == 0 ? "No scripts here yet" : "\(count) \(count == 1 ? "script" : "scripts") found"
    }
}
