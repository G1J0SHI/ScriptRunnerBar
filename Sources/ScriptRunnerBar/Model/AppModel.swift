import Foundation
import ScriptRunnerBarCore

/// Owns all UI state and is the only entry point for actions. Runs live in
/// `RunCoordinator`; this mirrors which scripts are running.
@MainActor @Observable
final class AppModel {
    @ObservationIgnored private let preferences: PreferenceStore
    @ObservationIgnored let notifier = RunNotifier()
    @ObservationIgnored private let runs = RunCoordinator()
    @ObservationIgnored private var folderWatcher: FolderWatcher?
    @ObservationIgnored private var hotKey: GlobalHotKey?
    @ObservationIgnored let requestLibrary: RequestLibrary
    @ObservationIgnored let environmentLibrary: EnvironmentLibrary
    let argumentStore: ArgumentStore

    private(set) var scriptsDirectory: URL
    private(set) var scripts: [Script] = []
    private(set) var runningIDs: Set<String> = []
    private(set) var arguments: [String: String] = [:]
    private(set) var tabs: [OutputTab] = []
    private(set) var launchAtLogin = LaunchAtLogin.isEnabled
    private(set) var favorites: Set<Script.ID> {
        didSet { preferences.favorites = favorites }
    }

    private(set) var history: RunHistory {
        didSet { preferences.runHistory = history }
    }

    private(set) var shownBuiltIns: Set<ToolboxScript.ID> {
        didSet { preferences.shownBuiltIns = shownBuiltIns }
    }

    private(set) var isGlobalHotKeyEnabled: Bool
    /// A counter, not a flag, so two requests in a row both register.
    private(set) var searchFocusRequest = 0
    /// Bumped when the environments change, for views that list them.
    private(set) var environmentsRevision = 0
    /// The tab of a run that failed while the window wasn't in front; the menu
    /// bar icon and menu say so until you look.
    var unseenFailure: OutputTab.ID?

    var selection: Script.ID?
    var scriptTab = ScriptTab.mine {
        didSet { if scriptTab != oldValue { reconcileSelection() } }
    }

    var selectedTabID: OutputTab.ID?
    var filter = "" {
        didSet { if filter != oldValue { reconcileSelection() } }
    }

    var alert: AlertContent?
    /// Set by the window; window commands are disabled while it's closed.
    var isMainWindowOpen = false
    var isChoosingFolder = false
    var isNamingScript = false
    var newScript = NewScriptDraft()
    var scriptPendingDeletion: Script?
    var pendingRun: PendingRun?
    var isBrowsingToolbox = false
    /// The request editor's contents while it's open.
    var requestDraft: RequestDraft?
    var isEditingEnvironments = false
    /// The script open in the editor, or nil.
    var scriptEditor: ScriptEditorDraft?

    init(preferences: PreferenceStore = PreferenceStore()) {
        self.preferences = preferences
        scriptsDirectory = preferences.scriptsDirectory
        favorites = preferences.favorites
        history = preferences.runHistory
        isGlobalHotKeyEnabled = preferences.isGlobalHotKeyEnabled
        shownBuiltIns = preferences.shownBuiltIns
        requestLibrary = RequestLibrary(preferences: preferences)
        environmentLibrary = EnvironmentLibrary(store: KeychainStore(), preferences: preferences)
        argumentStore = ArgumentStore(preferences: preferences)
    }

    func start() {
        runs.onRunStateChange = { [weak self] in self?.syncRunState() }
        requestLibrary.onChange = { [weak self] in self?.reloadScripts() }
        environmentLibrary.onChange = { [weak self] in
            self?.environmentsRevision += 1
            self?.reloadScripts()
        }
        notifier.onOpen = { [weak self] tabID in self?.showTab(id: tabID) }
        notifier.requestAuthorization()
        hotKey = GlobalHotKey { [weak self] in self?.summonWindow() }
        applyGlobalHotKey()
        watchScriptsFolder()
        reloadScripts()
    }

    // MARK: - Derived state

    var runningCount: Int { runningIDs.count }
    var hasRunningScripts: Bool { !runningIDs.isEmpty }
    var hasFinishedTabs: Bool { tabs.contains(where: \.isFinished) }
    var selectedTab: OutputTab? { tabs.first { $0.id == selectedTabID } ?? tabs.last }
    var selectedScript: Script? { selection.flatMap(script(id:)) }
    /// Filtering searches every tab.
    var isFiltering: Bool { !filter.trimmingCharacters(in: .whitespaces).isEmpty }
    /// While filtering: matches from every tab, best first.
    var visibleScripts: [Script] {
        isFiltering ? ScriptSearch.rank(scripts, query: filter, history: history) : scripts.filter(scriptTab.contains)
    }

    func count(in tab: ScriptTab) -> Int {
        scripts.filter { tab.contains($0) && $0.matches(filter: filter) }.count
    }

    var sections: [ScriptSection] {
        isFiltering ? ScriptSection.ranked(visibleScripts) : ScriptSection.sections(of: visibleScripts, favorites: favorites)
    }
    var favoriteScripts: [Script] { scripts.filter(isFavorite) }

    func script(id: Script.ID) -> Script? { scripts.first { $0.id == id } }
    func isRunning(_ script: Script) -> Bool { runningIDs.contains(script.id) }
    func isFavorite(_ script: Script) -> Bool { favorites.contains(script.id) }
    func arguments(for script: Script) -> String { arguments[script.id] ?? "" }
    func lastRun(of script: Script) -> RunRecord? { history.lastRecord(for: script.id) }

    /// Recently run scripts that still exist, newest first, minus favorites
    /// (which are listed above them).
    func recentScripts(limit: Int) -> [Script] {
        let recent = history.recentScriptIDs.compactMap(script(id:)).filter { !isFavorite($0) }
        return Array(recent.prefix(limit))
    }

    // MARK: - Scripts folder

    func setScriptsDirectory(_ url: URL) {
        preferences.scriptsDirectory = url
        scriptsDirectory = url
        watchScriptsFolder()
        reloadScripts()
    }

    func refresh() {
        reloadScripts()
    }

    private func watchScriptsFolder() {
        folderWatcher = FolderWatcher(url: scriptsDirectory) { [weak self] in self?.reloadIfChanged() }
    }

    /// The folder's scripts, the built-ins the user chose, then saved requests.
    private func reloadScripts(_ discovered: [Script]? = nil) {
        scripts = (discovered ?? ScriptDiscovery.discoverScripts(in: scriptsDirectory))
            + Toolbox.runnableScripts(showing: shownBuiltIns)
            + requestLibrary.scripts(variables: environmentLibrary.activeValues)
        for script in scripts where arguments[script.id] == nil {
            arguments[script.id] = preferences.arguments(for: script.id)
        }
        reconcileSelection()
    }

    /// FSEvents fires on any change; rebuild only when the scripts differ.
    private func reloadIfChanged() {
        let discovered = ScriptDiscovery.discoverScripts(in: scriptsDirectory)
        if discovered != scripts.filter(\.isUserFile) { reloadScripts(discovered) }
    }

    // MARK: - Filter and selection

    func focusSearch() {
        searchFocusRequest += 1
    }

    /// Keeps the selection on a visible row: while filtering that's the first
    /// match, so Return always has a target.
    private func reconcileSelection() {
        let visible = visibleScripts
        if let selection, visible.contains(where: { $0.id == selection }) { return }
        selection = isFiltering ? visible.first?.id : nil
    }

    func runSelected() {
        guard let script = selectedScript else {
            SystemActions.beep()
            return
        }
        toggleRun(script)
    }

    /// Saved on every keystroke, so arguments survive a refresh or relaunch.
    func setArguments(_ value: String, for script: Script) {
        arguments[script.id] = value
        preferences.setArguments(value, for: script.id)
    }

    // MARK: - Running

    /// Stops a running script, makes a non-executable one executable, otherwise
    /// starts it (after its `@confirm` question, if it has one).
    func toggleRun(_ script: Script) {
        if !script.isExecutable {
            makeExecutable(script)
        } else if let run = runs.activeRun(for: script) {
            run.stop()
        } else {
            requestRun(script, arguments: arguments(for: script))
        }
    }

    func stopAll() {
        runs.stopAll()
    }

    func confirm(_ pending: PendingRun) {
        pendingRun = nil
        startRun(pending.script, arguments: pending.arguments)
    }

    /// Repeats a tab's run with the arguments it used then.
    func canRunAgain(_ tab: OutputTab) -> Bool {
        guard let script = script(id: tab.scriptID) else { return false }
        return script.isExecutable && !isRunning(script)
    }

    func runAgain(_ tab: OutputTab) {
        guard canRunAgain(tab), let script = script(id: tab.scriptID) else {
            SystemActions.beep()
            return
        }
        requestRun(script, arguments: tab.arguments)
    }

    /// For sudo and full-screen programs, which need a real terminal.
    func runInTerminal(_ script: Script) {
        do {
            try script.prepareToRun()
            try SystemActions.runAppleScript(TerminalCommand.appleScript(for: script, arguments: arguments(for: script)))
        } catch {
            alert = AlertContent(couldnt: "open Terminal", error: error)
        }
    }

    /// The confirmation lives in the window, so bring it up if needed
    /// (say, for a run started from the menu bar).
    private func requestRun(_ script: Script, arguments: String) {
        // A request that doesn't parse opens in the editor, which says what's wrong.
        if script.isRequest, script.request?.curl == nil {
            editRequest(script)
            return
        }
        if let missing = script.requestInvocation(typed: arguments)?.missing, !missing.isEmpty {
            alert = missingVariablesAlert(for: script, missing: missing)
            return
        }
        guard script.confirmationPrompt != nil else {
            startRun(script, arguments: arguments)
            return
        }
        pendingRun = PendingRun(script: script, arguments: arguments)
        if !isMainWindowOpen { SystemActions.showMainWindow() }
    }

    private func makeExecutable(_ script: Script) {
        do {
            try script.makeExecutable()
            reloadIfChanged()
        } catch {
            alert = AlertContent(couldnt: "make \(script.filename) executable", error: error)
        }
    }

    /// A new tab per run, so output being compared is never overwritten; only
    /// a repeating tab runs again in place.
    private func startRun(_ script: Script, arguments: String, in repeatingTab: OutputTab? = nil) {
        let tab = repeatingTab ?? OutputTab(script: script, arguments: arguments)
        if repeatingTab == nil {
            tabs.append(tab)
            selectedTabID = tab.id
        }
        argumentStore.remember(arguments, for: script)

        do {
            tab.run = try runs.start(
                script,
                arguments: arguments,
                onOutput: { [weak tab] runs in tab?.append(runs) },
                onFinish: { [weak self, weak tab] outcome, duration in
                    tab?.finish(outcome, duration: duration)
                    self?.recordRun(of: script, outcome: outcome, duration: duration)
                    if let tab { self?.runFinished(in: tab, script: script, outcome: outcome, duration: duration) }
                }
            )
        } catch {
            tab.append("Failed to start: \(error.localizedDescription)\n")
            tab.finish(.failure(exitCode: -1), duration: 0)
            recordRun(of: script, outcome: .failure(exitCode: -1), duration: 0)
        }
    }

    /// The next run of a repeating tab, unless the script was deleted or is
    /// already running elsewhere.
    func repeatRun(in tab: OutputTab) {
        guard tabs.contains(where: { $0 === tab }), let script = script(id: tab.scriptID),
              script.isExecutable, !isRunning(script) else {
            tab.nextRunAt = nil
            return
        }
        tab.prepareForRepeat()
        startRun(script, arguments: tab.arguments, in: tab)
    }

    private func recordRun(of script: Script, outcome: RunOutcome, duration: TimeInterval) {
        history.record(RunRecord(scriptID: script.id, outcome: outcome, duration: duration))
    }

    func clearHistory() {
        history = RunHistory()
    }

    private func syncRunState() {
        runningIDs = Set(runs.activeRuns.map(\.script.id))
    }

    // MARK: - Output tabs

    func select(_ tab: OutputTab) {
        selectedTabID = tab.id
    }

    /// Also stops a repeating tab from repeating.
    func stop(_ tab: OutputTab) {
        tab.repeatInterval = nil
        tab.nextRunAt = nil
        tab.run?.stop()
    }

    /// Closing a tab stops its run: a hidden run could never be stopped.
    func close(_ tab: OutputTab) {
        stop(tab)
        let index = tabs.firstIndex { $0.id == tab.id }
        tabs.removeAll { $0.id == tab.id }
        if selectedTabID == tab.id {
            selectedTabID = index.flatMap { tabs.indices.contains($0) ? tabs[$0].id : tabs.last?.id }
        }
    }

    func closeSelectedTab() {
        if let tab = selectedTab { close(tab) }
    }

    func closeFinishedTabs() {
        tabs.filter(\.isFinished).forEach(close)
    }

    func selectNextTab() { cycleTab(by: 1) }
    func selectPreviousTab() { cycleTab(by: -1) }

    private func cycleTab(by step: Int) {
        guard tabs.count > 1, let current = selectedTab,
              let index = tabs.firstIndex(where: { $0.id == current.id }) else { return }
        selectedTabID = tabs[(index + step + tabs.count) % tabs.count].id
    }

    func copySelectedTabOutput() {
        if let tab = selectedTab { SystemActions.copyToClipboard(tab.text) }
    }

    func clearSelectedTabOutput() {
        selectedTab?.clear()
    }

    var canRunSelectedTabAgain: Bool { selectedTab.map(canRunAgain) ?? false }

    func runSelectedTabAgain() {
        if let tab = selectedTab { runAgain(tab) }
    }

    func saveSelectedTabOutput() {
        guard let tab = selectedTab else { return }
        do {
            try SystemActions.save(tab.text, suggestedFilename: tab.suggestedFilename)
        } catch {
            alert = AlertContent(couldnt: "save the output", error: error)
        }
    }

    // MARK: - Favorites

    func toggleFavorite(_ script: Script) {
        if favorites.remove(script.id) == nil { favorites.insert(script.id) }
    }

    func toggleFavoriteForSelection() {
        if let script = selectedScript { toggleFavorite(script) } else { SystemActions.beep() }
    }

    // MARK: - Toolbox

    func browseToolbox() {
        isBrowsingToolbox = true
        if !isMainWindowOpen { SystemActions.showMainWindow() }
    }

    func isShown(_ tool: ToolboxScript) -> Bool { shownBuiltIns.contains(tool.id) }

    /// A running built-in stays listed, so it can still be stopped.
    func isRunning(_ tool: ToolboxScript) -> Bool { runningIDs.contains(tool.scriptID) }

    /// Ticked built-ins are listed; the rest aren't (running ones stay).
    func showBuiltIns(_ shown: Set<ToolboxScript.ID>) {
        isBrowsingToolbox = false
        shownBuiltIns = shown.union(Toolbox.scripts.filter { isRunning($0) }.map(\.id))
        reloadScripts()
    }

    func hide(_ script: Script) {
        guard let tool = script.builtIn, !isRunning(script) else { return }
        shownBuiltIns.remove(tool.id)
        reloadScripts()
    }

    func copyToScriptsFolder(_ script: Script) {
        guard let tool = script.builtIn else { return }
        do {
            let url = try Toolbox.copy(tool, to: scriptsDirectory)
            showNewScript(at: url)
        } catch {
            alert = AlertContent(couldnt: "copy \(tool.filename) to your scripts folder", error: error)
        }
    }

    // MARK: - Script files

    /// Keeps the language from last time: people tend to create several in a row.
    func promptForNewScript() {
        newScript.name = ""
        newScript.description = ""
        isNamingScript = true
    }

    var newScriptFileExists: Bool {
        guard let filename = newScript.filename else { return false }
        return FileManager.default.fileExists(atPath: scriptsDirectory.appendingPathComponent(filename).path)
    }

    var canCreateScript: Bool { newScript.filename != nil && !newScriptFileExists }

    func createScript() {
        guard canCreateScript else { return }
        isNamingScript = false
        do {
            let url = try ScriptCreator.createScript(
                named: newScript.name,
                description: newScript.description,
                language: newScript.language,
                in: scriptsDirectory
            )
            showNewScript(at: url)
        } catch {
            alert = AlertContent(couldnt: "create the script", error: error)
        }
    }

    func canDelete(_ script: Script) -> Bool { !script.isBuiltIn && !isRunning(script) }

    func requestDelete(_ script: Script) {
        if canDelete(script) { scriptPendingDeletion = script }
    }

    func confirmDelete(_ script: Script) {
        scriptPendingDeletion = nil
        do {
            if let request = script.request {
                forget(script)
                requestLibrary.remove(id: request.id)
                return
            }
            try script.moveToTrash()
            forget(script)
            reloadScripts()
        } catch {
            alert = AlertContent(couldnt: "move \(script.filename) to the Trash", error: error)
        }
    }

    func revealScriptsFolder() { SystemActions.open(scriptsDirectory) }

    /// Drops what a deleted script left behind: arguments, star and history.
    private func forget(_ script: Script) {
        setArguments("", for: script)
        favorites.remove(script.id)
        history.forget(scriptID: script.id)
        argumentStore.forget(script)
    }

    /// Your scripts open for editing, built-ins read-only, requests in their own editor; all inside the app.
    func edit(_ script: Script) {
        if script.isRequest { return editRequest(script) }
        do {
            scriptEditor = ScriptEditorDraft(script: script, source: try script.loadSource())
            if !isMainWindowOpen { SystemActions.showMainWindow() }
        } catch {
            alert = AlertContent(couldnt: "open \(script.filename)", error: error)
        }
    }

    /// After Save and Run in the editor: runs the script as it is now on disk.
    func runAfterEditing(_ script: Script) {
        reloadScripts()
        if let current = self.script(id: script.id) { toggleRun(current) }
    }

    /// A script just created or copied: select it and open it in the editor.
    private func showNewScript(at url: URL) {
        reloadScripts()
        scriptTab = .mine
        selection = url.path
        if let script = script(id: url.path) { edit(script) }
    }

    func reveal(_ script: Script) { SystemActions.reveal(script.url) }
    func copyPath(of script: Script) { SystemActions.copyToClipboard(script.url.path) }

    // MARK: - Launch at login

    func toggleLaunchAtLogin() {
        do {
            try LaunchAtLogin.toggle()
        } catch {
            alert = AlertContent(
                title: "Couldn\u{2019}t change the login item",
                message: """
                \(error.localizedDescription)

                This usually means the app isn\u{2019}t in /Applications or ~/Applications yet. \
                You can also set it in System Settings \u{203A} General \u{203A} Login Items.
                """,
                offersLoginItems: true
            )
        }
        launchAtLogin = LaunchAtLogin.isEnabled
    }

    // MARK: - Global shortcut

    func setGlobalHotKeyEnabled(_ enabled: Bool) {
        isGlobalHotKeyEnabled = enabled
        preferences.isGlobalHotKeyEnabled = enabled
        applyGlobalHotKey()
    }

    private func applyGlobalHotKey() {
        if isGlobalHotKeyEnabled { hotKey?.register() } else { hotKey?.unregister() }
    }

    /// Straight to typing: the filter is focused, Return runs the first match.
    private func summonWindow() {
        SystemActions.showMainWindow()
        focusSearch()
    }
}
