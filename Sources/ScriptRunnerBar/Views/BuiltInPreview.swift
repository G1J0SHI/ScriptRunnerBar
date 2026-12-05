import ScriptRunnerBarCore
import SwiftUI

/// What a built-in asks for and what it can do, before it is added to the list.
struct BuiltInPreview: View {
    let tool: ToolboxScript

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                BuiltInIcon(category: tool.category, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tool.name).font(.headline)
                    Text("\(tool.category.title) \u{00B7} \(tool.filename)").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }
            if let summary = tool.summary {
                Text(summary).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            section("Asks for") { arguments }
            section("What it does to your Mac") { effects }
        }
        .padding(16)
        .frame(width: 360, alignment: .leading)
    }

    @ViewBuilder private var arguments: some View {
        if tool.arguments.isEmpty {
            Text("Nothing. It runs as soon as you press Run.").foregroundStyle(.secondary)
        } else {
            ForEach(tool.arguments) { spec in
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(spec.name).fontWeight(.medium)
                        Text(spec.kindDescription + (spec.isRequired ? "" : ", optional")).foregroundStyle(.secondary)
                    }
                    if let detail = spec.description {
                        Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private var effects: some View {
        if tool.effects.isEmpty {
            Label("Nothing here changes your files or settings.", systemImage: "checkmark.shield").foregroundStyle(.secondary)
        } else {
            ForEach(tool.effects, id: \.self) { effect in
                Label(effect.title, systemImage: effect.symbol)
            }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
            content().font(.callout)
        }
    }
}
