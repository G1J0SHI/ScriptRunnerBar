import ScriptRunnerBarCore
import SwiftUI

// MARK: - BuiltInPicker

struct BuiltInPicker: View {
    @Environment(AppModel.self) private var model
    @Binding var shown: Set<ToolboxScript.ID>
    var minListHeight: CGFloat = 300
    @State private var query = ""
    @State private var newIDs: Set<ToolboxScript.ID> = []

    private var everything: Set<ToolboxScript.ID> { Set(Toolbox.scripts.map(\.id)) }
    private var locked: Set<ToolboxScript.ID> { Set(Toolbox.scripts.filter(model.isRunning).map(\.id)) }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                searchField
                // While searching, it acts on the matches only: what you see is what changes.
                selectAllButton(
                    Set(matchingCategories.flatMap(\.tools).map(\.id)),
                    select: query.isEmpty ? "Select All" : "Select Matches",
                    clear: query.isEmpty ? "Select None" : "Clear Matches"
                )
            }

            if query.isEmpty { starterPacks }

            List {
                ForEach(matchingCategories, id: \.category) { group in
                    Section {
                        ForEach(group.tools) { tool in
                            ToolboxRow(tool: tool, isLocked: locked.contains(tool.id), isNew: newIDs.contains(tool.id), shown: $shown)
                        }
                    } header: {
                        categoryHeader(group.category, tools: group.tools)
                    }
                }
            }
            .listStyle(.inset)
            .frame(minHeight: minListHeight)
            .overlay {
                if matchingCategories.isEmpty { ContentUnavailableView.search(text: query) }
            }

            Text("\(shown.count) of \(everything.count) selected" + (newIDs.isEmpty ? "" : " \u{00B7} \(newIDs.count) new"))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .onAppear { newIDs = model.newBuiltIns }
    }

    // MARK: - Subviews

    private var starterPacks: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Text("Start with").font(.caption).foregroundStyle(.secondary)
                ForEach(StarterPack.all) { pack in packButton(pack) }
            }
        }
    }

    private func packButton(_ pack: StarterPack) -> some View {
        let selected = pack.isFullySelected(in: shown)
        let changeable = pack.scriptIDs.subtracting(locked)
        return Button {
            if selected { shown.subtract(changeable) } else { shown.formUnion(changeable) }
        } label: {
            Label(pack.title, systemImage: selected ? "checkmark" : pack.symbol)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .tint(selected ? Theme.secondary : nil)
        .help("\(pack.summary) (\(pack.scriptIDs.count) scripts). " + (selected ? "Click to take them out again." : "Click to add them."))
        .accessibilityLabel("\(selected ? "Remove" : "Add") the \(pack.title) pack, \(pack.scriptIDs.count) scripts")
    }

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
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .capsule)
    }

    private func categoryHeader(_ category: ToolboxCategory, tools: [ToolboxScript]) -> some View {
        HStack {
            Label(category.title, systemImage: category.symbol)
                .foregroundStyle(Theme.secondary)
            Spacer()
            selectAllButton(Set(tools.map(\.id)), select: "Select all", clear: "Clear all", in: category.title)
                .buttonStyle(.link)
                .font(.caption)
        }
    }

    /// Ticks all of `ids`, or clears them if they're all ticked already.
    private func selectAllButton(
        _ ids: Set<ToolboxScript.ID>, select: String, clear: String, in category: String? = nil
    ) -> some View {
        let changeable = ids.subtracting(locked)
        let allShown = changeable.isSubset(of: shown)
        return Button(allShown ? clear : select) {
            if allShown { shown.subtract(changeable) } else { shown.formUnion(changeable) }
        }
        .disabled(changeable.isEmpty)
        .accessibilityLabel(category.map { "\(allShown ? "Clear" : "Select") all \($0) scripts" } ?? (allShown ? clear : select))
    }
}

// MARK: - ToolboxRow

private struct ToolboxRow: View {
    let tool: ToolboxScript
    let isLocked: Bool
    let isNew: Bool
    @Binding var shown: Set<ToolboxScript.ID>
    @State private var showsPreview = false

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            toggle
            Button { showsPreview.toggle() } label: { Image(systemName: "info.circle") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("What \(tool.name) asks for and does")
                .accessibilityLabel("About \(tool.name)")
                .popover(isPresented: $showsPreview, arrowEdge: .trailing) { BuiltInPreview(tool: tool) }
        }
    }

    private var toggle: some View {
        Toggle(isOn: isOnBinding) {
            HStack(alignment: .top, spacing: 10) {
                BuiltInIcon(category: tool.category, size: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(tool.name).font(.body.weight(.medium))
                        if isLocked { Badge("Running", tint: Theme.sparkle) }
                        if isNew { Badge("New", tint: Theme.sparkle) }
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
        .help(isLocked ? "Stop \(tool.name) before removing it" : tool.filename)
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
