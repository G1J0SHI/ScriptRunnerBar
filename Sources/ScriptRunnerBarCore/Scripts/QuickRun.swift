import Foundation

/// What the quick-run palette searches: everything in the list, plus every built-in that isn't in it yet, so a
/// one-off tool needs no setup. Ranking is the list filter's, so "gst" still finds Git Standup.
public struct QuickRun: Sendable {
    public static let resultLimit = 30
    public static let emptyQueryLimit = 8

    private let index: ScriptSearch.Index
    private let byID: [Script.ID: Script]
    private let listed: Set<Script.ID>

    public init(listed scripts: [Script], cachedIn cache: URL = Toolbox.cacheDirectory) {
        let have = Set(scripts.map(\.id))
        let unlisted = Toolbox.scripts.map { Script(builtIn: $0, cachedIn: cache) }.filter { !have.contains($0.id) }
        let runnable = scripts.filter(\.isExecutable) + unlisted
        index = ScriptSearch.Index(runnable)
        byID = Dictionary(runnable.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        listed = have
    }

    /// False for a built-in that running would add to the list first.
    public func isListed(_ script: Script) -> Bool { listed.contains(script.id) }

    public func results(for query: String, history: RunHistory = RunHistory(), favorites: Set<Script.ID> = []) -> [Script] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return suggestions(history: history, favorites: favorites) }
        return Array(index.rank(query, history: history).prefix(Self.resultLimit))
    }

    private func suggestions(history: RunHistory, favorites: Set<Script.ID>) -> [Script] {
        let recent = history.recentScriptIDs.compactMap { byID[$0] }
        let recentIDs = Set(recent.map(\.id))
        let pinned = favorites.subtracting(recentIDs).compactMap { byID[$0] }
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        return Array((recent + pinned).prefix(Self.emptyQueryLimit))
    }
}
