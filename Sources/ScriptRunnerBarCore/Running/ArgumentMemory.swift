import Foundation

/// Arguments each script was run with recently (newest first, capped), and
/// ones the user saved as presets, like "--env staging".
public struct ArgumentMemory: Codable, Equatable, Sendable {
    public static let recentLimit = 8

    private var recent: [String: [String]] = [:]
    private var presets: [String: [String]] = [:]

    public init() {}

    public func recent(for scriptID: String) -> [String] {
        let saved = Set(presets(for: scriptID))
        return (recent[scriptID] ?? []).filter { !saved.contains($0) }
    }

    public func presets(for scriptID: String) -> [String] { presets[scriptID] ?? [] }

    /// Blank arguments aren't worth remembering.
    public mutating func remember(_ arguments: String, for scriptID: String) {
        let trimmed = arguments.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let list = [trimmed] + (recent[scriptID] ?? []).filter { $0 != trimmed }
        recent[scriptID] = Array(list.prefix(Self.recentLimit))
    }

    public mutating func savePreset(_ arguments: String, for scriptID: String) {
        let trimmed = arguments.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !presets(for: scriptID).contains(trimmed) else { return }
        presets[scriptID, default: []].append(trimmed)
    }

    public mutating func removePreset(_ arguments: String, for scriptID: String) {
        presets[scriptID]?.removeAll { $0 == arguments }
        if presets[scriptID]?.isEmpty == true { presets[scriptID] = nil }
    }

    public mutating func clearRecent(for scriptID: String) { recent[scriptID] = nil }

    public mutating func forget(scriptID: String) {
        recent[scriptID] = nil
        presets[scriptID] = nil
    }
}
