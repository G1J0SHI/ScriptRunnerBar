import Foundation

/// A section of the list: consecutive scripts from one folder or built-in
/// category. Favorites come first, then what you ran last, built-ins last.
public struct ScriptSection: Identifiable, Equatable, Sendable {
    public static let favoritesTitle = "Favorites"
    public static let recentTitle = "Recent"
    public static let restTitle = "Scripts"
    public static let minimumScriptsForRecent = 8
    public static let recentLimit = 5

    public let title: String?
    public let scripts: [Script]
    public let isFavorites: Bool
    public let isRecent: Bool
    public let isRest: Bool
    public let toolboxCategory: ToolboxCategory?

    init(title: String?, scripts: [Script], isFavorites: Bool = false, isRecent: Bool = false, isRest: Bool = false, toolboxCategory: ToolboxCategory? = nil) {
        self.title = title
        self.scripts = scripts
        self.isFavorites = isFavorites
        self.isRecent = isRecent
        self.isRest = isRest
        self.toolboxCategory = toolboxCategory
    }

    public var id: String {
        if isFavorites { return "\u{0}favorites" }
        if isRecent { return "\u{0}recent" }
        if isRest { return "\u{0}rest" }
        if let toolboxCategory { return "\u{0}builtin/\(toolboxCategory.rawValue)" }
        return title ?? ""
    }

    public static func ranked(_ scripts: [Script]) -> [ScriptSection] {
        scripts.isEmpty ? [] : [ScriptSection(title: nil, scripts: scripts)]
    }

    /// Favorites and recent scripts are shortcuts: each is listed again in its own folder. `recent` is newest first.
    public static func sections(of scripts: [Script], favorites: Set<Script.ID> = [], recent: [Script.ID] = []) -> [ScriptSection] {
        let pinned = scripts.filter { favorites.contains($0.id) }
        let recentScripts = scripts.count >= minimumScriptsForRecent
            ? recent.lazy.filter { !favorites.contains($0) }
            .compactMap { id in scripts.first { $0.id == id } }.prefix(recentLimit).map(\.self)
            : []
        var groups: [ScriptSection] = []

        for script in scripts {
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
        let recentSection = recentScripts.isEmpty
            ? []
            : [ScriptSection(title: recentTitle, scripts: recentScripts, isRecent: true)]
        var folders = groups.filter { $0.toolboxCategory == nil }
        if !favoritesSection.isEmpty || !recentSection.isEmpty, let index = folders.firstIndex(where: { $0.title == nil }) {
            folders[index] = ScriptSection(title: restTitle, scripts: folders[index].scripts, isRest: true)
        }
        return favoritesSection
            + recentSection
            + folders
            + groups.filter { $0.toolboxCategory != nil }
    }
}
