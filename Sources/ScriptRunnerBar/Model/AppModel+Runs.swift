import AppKit
import ScriptRunnerBarCore

extension AppModel {
    static let repeatChoices: [TimeInterval] = [10, 30, 60, 300]

    // MARK: - Terminal

    /// In the terminal app chosen in Settings, for sudo, htop, vim, fzf, ssh and other programs that need a real one.
    /// Not part of the run list, so it isn't counted, logged or scheduled.
    func runInTerminal(_ script: Script, typed: String? = nil) {
        if let problem = preflightProblem(for: script) {
            alert = AlertContent(title: "Can\u{2019}t run \(script.displayName)", message: problem)
            return
        }
        do {
            try script.prepareToRun()
            let arguments = try resolvedArguments(for: script, typed: typed ?? arguments(for: script))
            try SystemActions.launch(preferences.terminalApp, running: TerminalCommand.shellCommand(for: script, arguments: arguments))
        } catch {
            alert = AlertContent(couldnt: "open \(preferences.terminalApp.displayName)", error: error)
        }
    }

    // MARK: - Repeating

    /// nil runs once. Turning it on for a finished tab schedules the next run.
    func setRepeat(_ tab: OutputTab, every interval: TimeInterval?) {
        tab.repeatInterval = interval
        tab.nextRunAt = nil
        if interval != nil, tab.isFinished { scheduleRepeat(of: tab) }
    }

    /// `nextRunAt` doubles as the ticket: stopping, changing the interval or
    /// closing the tab clears it, and a stale wait then does nothing.
    private func scheduleRepeat(of tab: OutputTab) {
        guard let interval = tab.repeatInterval else { return }
        let due = Date().addingTimeInterval(interval)
        tab.nextRunAt = due
        Task { [weak self, weak tab] in
            try? await Task.sleep(for: .seconds(interval))
            guard let self, let tab, tab.nextRunAt == due else { return }
            repeatRun(in: tab)
        }
    }

    // MARK: - After a run

    func runFinished(in tab: OutputTab, script: Script, outcome: RunOutcome, duration: TimeInterval) {
        let windowInFront = isMainWindowOpen && NSApp.isActive
        if case .failure = outcome, !windowInFront { unseenFailure = tab.id }
        if shouldNotify(tab: tab, outcome: outcome, duration: duration, windowInFront: windowInFront) {
            notifier.notifyFinished(scriptName: script.displayName, outcome: outcome, tabID: tab.id)
        }
        if tab.isRepeating, outcome != .killed {
            scheduleRepeat(of: tab)
        } else if outcome == .success {
            scheduleAutoClose(of: tab)
        }
    }

    /// A repeating tab notifies only when its result changes (it failed, or it
    /// recovered), never on every round.
    private func shouldNotify(tab: OutputTab, outcome: RunOutcome, duration: TimeInterval, windowInFront: Bool) -> Bool {
        if tab.isRepeating { return tab.runNumber > 1 && tab.previousOutcome != outcome }
        switch AppSettings.notificationRule {
        case .always: return true
        case .smart: return duration >= AppSettings.longRun || !windowInFront
        case .never: return false
        }
    }

    /// Closes a successful tab after the chosen time, unless you're looking at it.
    private func scheduleAutoClose(of tab: OutputTab) {
        let minutes = AppSettings.autoCloseMinutes
        guard minutes > 0 else { return }
        Task { [weak self, weak tab] in
            try? await Task.sleep(for: .seconds(Double(minutes) * 60))
            guard let self, let tab, tab.outcome == .success, !tab.isRepeating, !isPinned(tab), selectedTab?.id != tab.id else { return }
            close(tab)
        }
    }

    func showTab(id: OutputTab.ID) {
        if tabs.contains(where: { $0.id == id }) { selectedTabID = id }
        SystemActions.showMainWindow()
        unseenFailure = nil
    }

    var lastRunScript: Script? { history.recentScriptIDs.lazy.compactMap(script(id:)).first }

    // MARK: - Dropped files

    /// A file holding a curl command opens in the request editor; a script
    /// is copied into the scripts folder (never over an existing file).
    func importDroppedFiles(_ urls: [URL]) -> Bool {
        var handled = false
        for url in urls where url.isFileURL {
            if let command = Self.curlCommand(in: try? String(contentsOf: url, encoding: .utf8)) {
                var draft = RequestDraft(command: command)
                draft.name = url.deletingPathExtension().lastPathComponent
                openRequestEditor(draft)
                return true
            }
            guard Self.looksLikeScript(url) else { continue }
            let destination = scriptsDirectory.appendingPathComponent(url.lastPathComponent)
            do {
                guard !FileManager.default.fileExists(atPath: destination.path) else {
                    alert = AlertContent(title: "\u{201C}\(url.lastPathComponent)\u{201D} is already in your scripts folder",
                                         message: "Rename one of them, then drop it again.")
                    continue
                }
                try FileManager.default.copyItem(at: url, to: destination)
                handled = true
            } catch {
                alert = AlertContent(couldnt: "add \(url.lastPathComponent)", error: error)
            }
        }
        if handled {
            scriptTab = .mine
            refresh()
        }
        return handled
    }

    private static func looksLikeScript(_ url: URL) -> Bool {
        let extensions = Set(ScriptLanguage.allCases.map(\.primaryExtension) + ["zsh", "command", "mjs", "ts"])
        if extensions.contains(url.pathExtension.lowercased()) { return true }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 2)) == Data("#!".utf8)
    }

    // MARK: - Request environments

    var environments: [RequestEnvironment] {
        _ = environmentsRevision
        return environmentLibrary.environments
    }

    var activeEnvironment: RequestEnvironment? {
        _ = environmentsRevision
        return environmentLibrary.active
    }

    func editEnvironments() {
        scriptTab = .requests
        isEditingEnvironments = true
        if !isMainWindowOpen { SystemActions.showMainWindow() }
    }

    func activateEnvironment(_ id: RequestEnvironment.ID?) {
        environmentLibrary.activate(id)
    }

    func saveEnvironments(_ environments: [RequestEnvironment]) {
        environmentLibrary.replace(with: environments)
        isEditingEnvironments = false
    }

    func missingVariablesAlert(for script: Script, missing: [String]) -> AlertContent {
        let names = missing.map { "{{\($0)}}" }.joined(separator: ", ")
        let example = missing.map { Int($0) != nil ? "a value" : "\($0)=a value" }.joined(separator: " ")
        return AlertContent(
            title: "\u{201C}\(script.displayName)\u{201D} needs values for \(names)",
            message: "Type them in its Arguments field (for example \u{201C}\(example)\u{201D}), or choose an environment that defines them."
        )
    }
}
