import ScriptRunnerBarCore

/// The ⌘P palette: run anything, including a built-in you haven't added, without opening the picker first.
extension AppModel {
    var favoriteScripts: [Script] { scripts.filter(isFavorite) }

    /// Recent scripts that still exist, newest first, minus favorites.
    func recentScripts(limit: Int) -> [Script] {
        let recent = history.recentScriptIDs.compactMap(script(id:)).filter { !isFavorite($0) }
        return Array(recent.prefix(limit))
    }

    func openQuickRun() {
        isQuickRunOpen = true
        if !isMainWindowOpen { SystemActions.showMainWindow() }
    }

    /// Another run's output, as text a script can read: once it has finished, and when it said something.
    func canSendOutput(of tab: OutputTab) -> Bool {
        tab.isFinished && !tab.outputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The ⌘P sheet again, choosing a script to send this output to.
    func beginSendingOutput(of tab: OutputTab) {
        guard canSendOutput(of: tab) else {
            SystemActions.beep()
            return
        }
        beginSending(.text(PipedOutput(text: tab.outputText, source: tab.scriptDisplayName)))
    }

    /// The ⌘P sheet, choosing the script to hand files or text to.
    func beginSending(_ input: ScriptInput) {
        inputToSend = input
        openQuickRun()
    }

    func send(_ input: ScriptInput, to script: Script) {
        isQuickRunOpen = false
        run(script, with: input)
    }

    /// Adds a built-in to the list if it isn't there (so Run Again, Past Runs and the rest work for it), then runs it.
    /// A script that still needs something typed is selected in the list instead, with its form in front of you.
    func quickRun(_ script: Script) {
        isQuickRunOpen = false
        if let tool = script.builtIn, !isShown(tool) { showBuiltIns(shownBuiltIns.union([tool.id])) }
        guard let target = self.script(id: script.id) else { return }
        showInList(target)
        if let running = tabs.last(where: { $0.scriptID == target.id && !$0.isFinished }) {
            select(running)
        } else if !needsInput(target) {
            toggleRun(target)
        }
    }

    /// Switches to the script's tab and selects it. The list scrolls to the selection.
    func showInList(_ script: Script) {
        filter = ""
        if let tab = ScriptTab.sources.first(where: { $0.contains(script) }) { scriptTab = tab }
        selection = script.id
    }

    private func needsInput(_ script: Script) -> Bool {
        let typed = formValues(for: script)
        return script.argumentSpecs.contains { spec in
            guard spec.isRequired else { return false }
            let value = spec.kind == .secret ? secretValues[script.id]?[spec.name] : typed[spec.name]
            return (value ?? "").isEmpty
        }
    }
}
