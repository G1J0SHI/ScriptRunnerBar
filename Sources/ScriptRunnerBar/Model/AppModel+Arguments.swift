import Foundation
import ScriptRunnerBarCore

/// Typed arguments (`# @arg`): the form reads its values out of the saved arguments line and writes them back,
/// so presets, recents and persistence keep working on the one line of text they always did.
extension AppModel {
    func formValues(for script: Script) -> [String: String] {
        ArgumentCommandLine.values(from: arguments(for: script), specs: script.argumentSpecs)
    }

    func setFormValue(_ value: String, for spec: ArgumentSpec, of script: Script) {
        var values = formValues(for: script)
        values[spec.name] = value
        setArguments(Self.line(for: script, values: values), for: script)
    }

    /// A secret stays in memory: the saved line holds an empty placeholder, and it is added back when the script runs.
    func setSecret(_ value: String, for spec: ArgumentSpec, of script: Script) {
        secretValues[script.id, default: [:]][spec.name] = value
        setFormValue("", for: spec, of: script)
    }

    func secret(for spec: ArgumentSpec, of script: Script) -> String {
        secretValues[script.id]?[spec.name] ?? ""
    }

    /// The command line a run uses: defaults filled in, secrets added, and anything missing or invalid refused with a message.
    func resolvedArguments(for script: Script, typed: String) throws -> String {
        let specs = script.argumentSpecs
        guard !specs.isEmpty else { return typed }
        var values = ArgumentCommandLine.values(from: typed, specs: specs)
        for spec in specs where spec.kind == .secret {
            if let secret = secretValues[script.id]?[spec.name], !secret.isEmpty { values[spec.name] = secret }
        }
        return try ArgumentCommandLine.build(for: specs, values: values)
    }

    /// Runs with a secret are not remembered, so it never reaches the saved recents.
    func mayRemember(arguments: String, for script: Script) -> Bool {
        !script.argumentSpecs.contains { $0.kind == .secret }
    }

    func loadRepoChoices() async {
        let roots = RepoDiscovery.roots(for: preferences.userEnvironment)
        let found = await Task.detached { RepoDiscovery.repos(under: roots) }.value
        if found != repoChoices { repoChoices = found }
    }

    private static func line(for script: Script, values: [String: String]) -> String {
        (try? ArgumentCommandLine.build(for: script.argumentSpecs, values: values, lenient: true)) ?? ""
    }
}
