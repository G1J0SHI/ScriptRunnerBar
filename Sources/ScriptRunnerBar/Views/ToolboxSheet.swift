import ScriptRunnerBarCore
import SwiftUI

/// Chooses which built-ins appear in the list; none do until picked here.
/// Nothing touches the scripts folder.
struct ToolboxSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var shown: Set<ToolboxScript.ID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Built-in Scripts")
                    .font(.headline)
                Text(
                    "Tick the ones you want in your list. They run straight from ScriptRunnerBar; "
                        + "nothing is added to your scripts folder."
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            BuiltInPicker(shown: $shown)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Done") { model.showBuiltIns(shown) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 580, height: 600)
        .onAppear { shown = Set(Toolbox.scripts.filter(model.isShown).map(\.id)) }
        .onDisappear { model.markBuiltInsSeen() }
    }
}
