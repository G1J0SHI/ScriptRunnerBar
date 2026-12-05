import ScriptRunnerBarCore
import SwiftUI

/// How built-ins look everywhere, so they stand out from the user's scripts.
extension ToolboxCategory {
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
    var displayTitle: String? {
        toolboxCategory.map { "Built-in \u{00B7} \($0.title)" } ?? title
    }
}

struct BuiltInIcon: View {
    let category: ToolboxCategory
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: category.symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(Theme.secondary)
            .frame(width: size, height: size)
            .background(Theme.secondary.wash, in: RoundedRectangle(cornerRadius: size * 0.25))
            .accessibilityLabel("Built-in \(category.title) script")
    }
}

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
            .background(tint.wash, in: Capsule())
    }
}

extension ToolboxEffect {
    var symbol: String {
        switch self {
        case .clipboardRead: "doc.on.clipboard"
        case .clipboardWrite: "doc.on.doc"
        case .files: "doc.badge.plus"
        case .repositories: "arrow.triangle.pull"
        case .commits: "arrow.uturn.backward"
        case .settings: "switch.2"
        case .processes: "xmark.octagon"
        case .server: "server.rack"
        case .admin: "lock.shield"
        case .simulator: "iphone"
        case .permission: "hand.raised"
        }
    }
}

extension ArgumentSpec {
    var kindDescription: String {
        switch kind {
        case .text: "text"
        case .choice(let options): "one of " + options.joined(separator: ", ")
        case .number: "number"
        case .flag: "on or off"
        case .file: "file"
        case .folder: "folder"
        case .repo: "git repository"
        case .secret: "hidden text"
        }
    }
}
