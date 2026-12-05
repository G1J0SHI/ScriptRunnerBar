import Foundation
import ScriptRunnerBarCore

/// Named sequences of scripts (Build, Test, Lint). Each step runs in a tab like any other run, and the chain stops at
/// the first failure unless it was set to carry on. The same file is read by `srb chain`.
extension AppModel {
    func saveChains(_ updated: [Chain]) {
        do {
            try ChainLibrary().save(updated)
            chains = updated
        } catch {
            alert = AlertContent(couldnt: "save chains", error: error)
        }
    }

    func addChain(name: String, scriptNames: [String], continueOnFailure: Bool) throws {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { throw ChainError.unreadable("chain", "Give it a name.") }
        guard !scriptNames.isEmpty else { throw ChainError.unreadable(trimmed, "Name at least one script.") }
        for query in scriptNames { _ = try ScriptResolver.resolve(query: query, in: scripts) }
        var updated = chains.filter { $0.name.lowercased() != trimmed.lowercased() }
        updated.append(Chain(name: trimmed, steps: scriptNames.map { Chain.Step(script: $0) }, continueOnFailure: continueOnFailure))
        saveChains(updated)
    }

    func removeChain(_ chain: Chain) {
        saveChains(chains.filter { $0.name != chain.name })
    }

    func runChain(_ chain: Chain) {
        guard runningChain == nil else {
            alert = AlertContent(title: "A chain is already running", message: "Wait for \u{201C}\(runningChain ?? "")\u{201D} to finish.")
            return
        }
        runningChain = chain.name
        Task {
            let result = await ChainRunner.run(chain) { _, step in await runStep(step) }
            runningChain = nil
            notifier.notifyChain(name: chain.name, succeeded: result.succeeded, stoppedAt: result.stoppedAt.map { chain.steps[$0].script })
        }
    }

    /// One step: found, allowed to run unattended, started, and waited for.
    private func runStep(_ step: Chain.Step) async -> RunOutcome {
        let script: Script
        do {
            script = try ScriptResolver.resolve(query: step.script, in: scripts)
        } catch {
            alert = AlertContent(couldnt: "run \(step.script)", error: error)
            return .failure(exitCode: 127)
        }
        guard script.confirmationPrompt == nil, !isRunning(script) else {
            alert = AlertContent(
                title: "\(script.displayName) can\u{2019}t run in a chain",
                message: "It asks for confirmation, or is already running."
            )
            return .failure(exitCode: 127)
        }
        return await withCheckedContinuation { continuation in
            finishHandlers[script.id] = { continuation.resume(returning: $0) }
            requestRun(script, arguments: step.arguments.isEmpty ? arguments(for: script) : step.arguments)
            // It never started (a missing tool or secret, say; the alert says which): nothing will call back.
            if !isRunning(script), finishHandlers.removeValue(forKey: script.id) != nil {
                continuation.resume(returning: .failure(exitCode: 127))
            }
        }
    }
}
