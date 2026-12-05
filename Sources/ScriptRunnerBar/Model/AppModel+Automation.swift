import AppKit
import Foundation
import ScriptRunnerBarCore

/// The settings-wide environment, saved run logs, and the schedules and watchers that start scripts by themselves.
extension AppModel {
    func preflightProblem(for script: Script) -> String? {
        Preflight.problem(for: script)
    }

    // MARK: - Assistants

    var assistantCommandPath: String {
        MCPSetup.commandPath(bundled: Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/srb").path)
    }

    func copyMCPConfig() {
        SystemActions.copyToClipboard(MCPSetup.configJSON(command: assistantCommandPath))
    }

    // MARK: - Output rules

    /// Applies `# @highlight` and `# @notify` as output arrives. Scripts without those lines take the plain path.
    func outputHandler(for script: Script, tab: OutputTab) -> @MainActor ([TerminalToken]) -> Void {
        let rules = script.outputRules
        guard !rules.isEmpty else { return { [weak tab] tokens in tab?.append(tokens) } }
        let watch = OutputWatch(OutputNotifier(rules: rules))
        let name = script.displayName, tabID = tab.id
        return { [weak self, weak tab] tokens in
            tab?.append(rules.highlighting(tokens))
            for text in watch.notifier.feed(tokens.plainText) { self?.notifier.notifyMatch(scriptName: name, text: text, tabID: tabID) }
        }
    }

    // MARK: - Run logs

    /// Input is kept with the output, unless the script takes a secret: then neither the arguments nor the text read on
    /// standard input are saved.
    func saveLog(of tab: OutputTab, script: Script, outcome: RunOutcome, duration: TimeInterval) {
        let output = tab.outputText, path = script.id
        let mayKeepInput = mayRemember(arguments: tab.arguments, for: script)
        let arguments = mayKeepInput ? tab.arguments.trimmingCharacters(in: .whitespaces) : RunLogStore.hiddenArguments
        let piped = mayKeepInput ? tab.piped : nil
        Task { [weak self] in
            await Task.detached {
                _ = try? RunLogStore.standard.save(
                    output: output, scriptPath: path, outcome: outcome, duration: duration,
                    arguments: arguments, input: piped?.text, inputSource: piped?.source
                )
            }.value
            self?.reloadRunLogs()
        }
    }

    // MARK: - Starting scripts by themselves

    func setAutomationEnabled(_ enabled: Bool) {
        preferences.isAutomationEnabled = enabled
        rebuildAutomation()
    }

    func isAutomationAllowed(_ script: Script) -> Bool { preferences.automationAllowed.contains(script.id) }

    func setAutomation(_ allowed: Bool, for script: Script) {
        var set = preferences.automationAllowed
        if allowed { set.insert(script.id) } else { set.remove(script.id) }
        preferences.automationAllowed = set
        rebuildAutomation()
    }

    var automatableScripts: [Script] {
        scripts.filter { $0.isUserFile && (!$0.scheduleSpecs.isEmpty || !$0.watchPaths.isEmpty) }
    }

    func nextAutomaticRun(of script: Script) -> Date? {
        scheduler?.upcoming.first { $0.scriptID == script.id }?.due
    }

    /// Nothing runs unless the switch in Settings is on and the script was allowed. Rebuilt only when what it
    /// depends on changes, since every refresh of the script list passes through here.
    func rebuildAutomation() {
        let allowed = preferences.automationAllowed
        let enabled = preferences.isAutomationEnabled
        let candidates = enabled ? automatableScripts.filter { allowed.contains($0.id) } : []
        let signature = ([enabled ? "on" : "off"] + candidates.flatMap { [$0.id] + $0.scheduleSpecs + $0.watchPaths }).joined(separator: "\u{1F}")
        guard signature != automationSignature else { return }
        automationSignature = signature

        scheduler?.stop()
        scheduler = nil
        pathWatchers.forEach { $0.stop() }
        pathWatchers = []
        automationProblems = []
        guard enabled else { return }

        var jobs: [Scheduler.Job] = []
        for script in candidates {
            if script.confirmationPrompt != nil {
                automationProblems.append("\(script.filename) asks for confirmation, so it can\u{2019}t run on its own.")
                continue
            }
            for spec in script.scheduleSpecs {
                do {
                    try jobs.append(Scheduler.Job(scriptID: script.id, schedule: Schedule.parse(spec)))
                } catch {
                    automationProblems.append("\(script.filename): \(error.localizedDescription)")
                }
            }
            for raw in script.watchPaths { watch(raw, for: script) }
        }

        let scheduler = Scheduler { [weak self] id in self?.runAutomatically(scriptID: id) }
        scheduler.setJobs(jobs)
        self.scheduler = scheduler
        if !didFireLoginTriggers {
            didFireLoginTriggers = true
            scheduler.fire(.login)
        }
    }

    func fireWakeTriggers() {
        scheduler?.fire(.wake)
        scheduler?.tick()
    }

    private func watch(_ raw: String, for script: Script) {
        let path = (raw as NSString).expandingTildeInPath
        let id = script.id
        let watcher = PathWatcher(url: URL(fileURLWithPath: path), debounce: 2) { [weak self] in
            MainActor.assumeIsolated { self?.runAutomatically(scriptID: id) }
        }
        if watcher.start() {
            pathWatchers.append(watcher)
        } else {
            automationProblems.append("\(script.filename): can\u{2019}t watch \(raw), which doesn\u{2019}t exist.")
        }
    }

    /// A run that is already going is left alone, so a script that changes its own watched folder can't pile up.
    private func runAutomatically(scriptID: String) {
        guard let script = scripts.first(where: { $0.id == scriptID }), script.isExecutable, !isRunning(script) else { return }
        requestRun(script, arguments: arguments(for: script))
    }
}

/// A run's notification state, shared by the output closure for the length of the run.
final class OutputWatch {
    var notifier: OutputNotifier
    init(_ notifier: OutputNotifier) { self.notifier = notifier }
}
