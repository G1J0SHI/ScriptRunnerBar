import Foundation

/// A section of the list: consecutive scripts from one folder or built-in
/// category. Favorites come first, built-ins last.
public struct ScriptSection: Identifiable, Equatable, Sendable {
    public static let favoritesTitle = "Favorites"

    public let title: String?
    public let scripts: [Script]
    public let isFavorites: Bool
    public let toolboxCategory: ToolboxCategory?

    init(title: String?, scripts: [Script], isFavorites: Bool = false, toolboxCategory: ToolboxCategory? = nil) {
        self.title = title
        self.scripts = scripts
        self.isFavorites = isFavorites
        self.toolboxCategory = toolboxCategory
    }

    /// NUL-prefixed, so a folder named "Favorites" or "Git" can't collide.
    public var id: String {
        if isFavorites { return "\u{0}favorites" }
        if let toolboxCategory { return "\u{0}builtin/\(toolboxCategory.rawValue)" }
        return title ?? ""
    }

    /// Filter results: one section in rank order, so the best match is first.
    public static func ranked(_ scripts: [Script]) -> [ScriptSection] {
        scripts.isEmpty ? [] : [ScriptSection(title: nil, scripts: scripts)]
    }

    /// Favorites leave their own section, so each script appears once.
    public static func sections(of scripts: [Script], favorites: Set<Script.ID> = []) -> [ScriptSection] {
        let pinned = scripts.filter { favorites.contains($0.id) }
        var groups: [ScriptSection] = []

        for script in scripts where !favorites.contains(script.id) {
            let category = script.builtIn?.category
            if let last = groups.last, last.title == script.group, last.toolboxCategory == category {
                groups[groups.count - 1] = ScriptSection(
                    title: last.title, scripts: last.scripts + [script], toolboxCategory: category
                )
            } else {
                groups.append(ScriptSection(title: script.group, scripts: [script], toolboxCategory: category))
            }
        }

        let favoritesSection = pinned.isEmpty
            ? []
            : [ScriptSection(title: favoritesTitle, scripts: pinned, isFavorites: true)]
        return favoritesSection
            + groups.filter { $0.toolboxCategory == nil }
            + groups.filter { $0.toolboxCategory != nil }
    }
}
