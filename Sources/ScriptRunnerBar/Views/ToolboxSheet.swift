import ScriptRunnerBarCore
import SwiftUI

/// Chooses which built-ins appear in the list. Only shows and hides; nothing
/// touches the scripts folder.
struct ToolboxSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var shown: Set<ToolboxScript.ID> = []
    @State private var query = ""

    private var everything: Set<ToolboxScript.ID> { Set(Toolbox.scripts.map(\.id)) }
    private var currentlyShown: Set<ToolboxScript.ID> { Set(Toolbox.scripts.filter(model.isShown).map(\.id)) }
    /// Running ones stay listed, whatever Show None says.
    private var locked: Set<ToolboxScript.ID> { Set(Toolbox.scripts.filter(model.isRunning).map(\.id)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            searchField

            List {
                ForEach(matchingCategories, id: \.category) { group in
                    Section {
                        ForEach(group.tools) { tool in
                            ToolboxRow(tool: tool, isLocked: locked.contains(tool.id), shown: $shown)
                        }
                    } header: {
                        categoryHeader(group.category, tools: group.tools)
                    }
                }
            }
            .listStyle(.inset)
            .frame(minHeight: 360)
            .overlay {
                if matchingCategories.isEmpty { ContentUnavailableView.search(text: query) }
            }

            footer
        }
        .padding(20)
        .frame(width: 580, height: 600)
        .onAppear { shown = currentlyShown }
    }

    /// Categories with at least one script matching the search, in catalog order.
    private var matchingCategories: [(category: ToolboxCategory, tools: [ToolboxScript])] {
        ToolboxCategory.allCases.compactMap { category in
            let tools = Toolbox.scripts(in: category).filter { $0.matches(query) }
            return tools.isEmpty ? nil : (category, tools)
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Search built-in scripts", text: $query)
                .textFieldStyle(.plain)
                .accessibilityLabel("Search built-in scripts")
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Clear search")
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
    }

    /// The category title with one button to show or hide all of its (visible) scripts.
    private func categoryHeader(_ category: ToolboxCategory, tools: [ToolboxScript]) -> some View {
        // Running scripts stay listed, so they neither count nor change.
        let changeable = Set(tools.map(\.id)).subtracting(locked)
        let allShown = changeable.isSubset(of: shown)
        return HStack {
            Label(category.title, systemImage: category.symbol)
                .foregroundStyle(ToolboxCategory.tint)
            Spacer()
            if !changeable.isEmpty {
                Button(allShown ? "Hide all" : "Show all") {
                    if allShown { shown.subtract(changeable) } else { shown.formUnion(changeable) }
                }
                .buttonStyle(.link)
                .font(.caption)
                .accessibilityLabel("\(allShown ? "Hide" : "Show") all \(category.title) scripts")
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Built-in Scripts")
                    .font(.headline)
                Text(
                    "These run straight from ScriptRunnerBar; nothing is added to your scripts folder. "
                        + "Untick any you don\u{2019}t want in the list, or search to find one."
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(shown == everything ? "Show None" : "Show All") {
                shown = shown == everything ? locked : everything
            }
        }
    }

    private var footer: some View {
        HStack {
            Text("\(shown.count) of \(everything.count) shown")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button("Done") { model.showBuiltIns(shown) }
                .keyboardShortcut(.defaultAction)
        }
    }
}

private struct ToolboxRow: View {
    let tool: ToolboxScript
    let isLocked: Bool
    @Binding var shown: Set<ToolboxScript.ID>

    var body: some View {
        Toggle(isOn: isOnBinding) {
            HStack(alignment: .top, spacing: 10) {
                BuiltInIcon(category: tool.category, size: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(tool.name).font(.system(size: 13, weight: .medium))
                        if isLocked { Badge("Running", tint: .accentColor) }
                    }
                    if let summary = tool.summary {
                        Text(summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .toggleStyle(.checkbox)
        .disabled(isLocked)
        .padding(.vertical, 2)
        .help(isLocked ? "Stop \(tool.name) before hiding it" : tool.filename)
    }

    private var isOnBinding: Binding<Bool> {
        Binding(
            get: { shown.contains(tool.id) },
            set: { isOn in
                if isOn { shown.insert(tool.id) } else { shown.remove(tool.id) }
            }
        )
    }
}
