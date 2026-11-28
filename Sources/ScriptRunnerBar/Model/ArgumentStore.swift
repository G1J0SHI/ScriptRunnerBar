import ScriptRunnerBarCore
import SwiftUI

/// Recent and saved arguments for each script, kept across launches.
@MainActor @Observable
final class ArgumentStore {
    private(set) var memory: ArgumentMemory {
        didSet { preferences.argumentMemory = memory }
    }

    @ObservationIgnored private let preferences: PreferenceStore

    init(preferences: PreferenceStore) {
        self.preferences = preferences
        memory = preferences.argumentMemory
    }

    func recent(for script: Script) -> [String] { memory.recent(for: script.id) }
    func presets(for script: Script) -> [String] { memory.presets(for: script.id) }
    func remember(_ arguments: String, for script: Script) { memory.remember(arguments, for: script.id) }
    func savePreset(_ arguments: String, for script: Script) { memory.savePreset(arguments, for: script.id) }
    func removePreset(_ arguments: String, for script: Script) { memory.removePreset(arguments, for: script.id) }
    func clearRecent(for script: Script) { memory.clearRecent(for: script.id) }
    func forget(_ script: Script) { memory.forget(scriptID: script.id) }
}
