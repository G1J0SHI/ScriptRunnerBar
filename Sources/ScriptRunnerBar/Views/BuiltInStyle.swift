import ScriptRunnerBarCore
import SwiftUI

/// How built-ins look everywhere, so they stand out from the user's scripts.
extension ToolboxCategory {
    static let tint = Color.indigo

    var symbol: String {
        switch self {
        case .git: "arrow.triangle.branch"
        case .dev: "hammer"
        case .xcode: "iphone"
        case .network: "network"
        case .text: "textformat"
        case .files: "photo.on.rectangle"
        case .system: "gearshape"
        case .productivity: "bolt"
        }
    }
}

extension ScriptSection {
    /// "Built-in · Git" for a Toolbox folder, the folder path otherwise.
    var displayTitle: String? {
        toolboxCategory.map { "Built-in \u{00B7} \($0.title)" } ?? title
    }
}

/// The row icon for a built-in: its category symbol on a tinted tile.
struct BuiltInIcon: View {
    let category: ToolboxCategory
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: category.symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(ToolboxCategory.tint)
            .frame(width: size, height: size)
            .background(ToolboxCategory.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: size * 0.25))
            .accessibilityLabel("Built-in \(category.title) script")
    }
}

/// A small capsule label: "Built-in", "Running"...
struct Badge: View {
    private let text: String
    private let tint: Color

    init(_ text: String, tint: Color = .secondary) {
        self.text = text
        self.tint = tint
    }

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(tint.opacity(0.15), in: Capsule())
    }
}
