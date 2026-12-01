import Foundation
import ScriptRunnerBarCore

/// Owns all UI state and is the only entry point for actions. Runs live in
/// `RunCoordinator`; this mirrors which scripts are running.
@Observable
@MainActor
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
    private(set) var scripts: [Script] = [] {
        didSet { searchIndex = ScriptSearch.Index(scripts) }
    }

    private var searchIndex = ScriptSearch.Index()
    @ObservationIgnored private var scanGeneration = 0
    @ObservationIgnored private var isScanning = false
    @ObservationIgnored private var needsRescan = false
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

    var hasCompletedOnboarding: Bool {
        didSet { preferences.hasCompletedOnboarding = hasCompletedOnboarding }
    }

    private(set) var isGlobalHotKeyEnabled: Bool
    private(set) var searchFocusRequest = 0
    private(set) var environmentsRevision = 0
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
    var isMainWindowOpen = false
    var isChoosingFolder = false
    var isNamingScript = false
    var isShowingOnboarding = false
    var newScript = NewScriptDraft()
    var scriptPendingDeletion: Script?
    var pendingRun: PendingRun?
    var isBrowsingToolbox = false
    var requestDraft: RequestDraft?
    var isEditingEnvironments = false
    var scriptEditor: ScriptEditorDraft?

    init(preferences: PreferenceStore = PreferenceStore()) {
        self.preferences = preferences
        scriptsDirectory = preferences.scriptsDirectory
        favorites = preferences.favorites
        history = preferences.runHistory
        isGlobalHotKeyEnabled = preferences.isGlobalHotKeyEnabled
        shownBuiltIns = preferences.shownBuiltIns
        hasCompletedOnboarding = preferences.hasCompletedOnboarding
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
        notifier.start()
        hotKey = GlobalHotKey { [weak self] in self?.summonWindow() }
        applyGlobalHotKey()
        watchScriptsFolder()
        reloadScripts()
        showOnboardingIfFirstLaunch()
    }

    // MARK: - Derived state

    var runningCount: Int { runningIDs.count }
    var hasRunningScripts: Bool { !runningIDs.isEmpty }
    var hasFinishedTabs: Bool { tabs.contains(where: \.isFinished) }
    var selectedTab: OutputTab? { tabs.first { $0.id == selectedTabID } ?? tabs.last }
    var selectedScript: Script? { selection.flatMap(script(id:)) }
    var isFiltering: Bool { !filter.trimmingCharacters(in: .whitespaces).isEmpty }
    var visibleScripts: [Script] {
        isFiltering ? searchIndex.rank(filter, history: history) : scripts.filter(scriptTab.contains)
    }

    func count(in tab: ScriptTab) -> Int {
        searchIndex.count(matching: filter, where: tab.contains)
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

    /// Recent scripts that still exist, newest first, minus favorites.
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

    func reloadScripts(_ discovered: [Script]? = nil) {
        scanGeneration += 1 // this is newer than any scan still running
        scripts = (discovered ?? ScriptDiscovery.discoverScripts(in: scriptsDirectory))
            + Toolbox.runnableScripts(showing: shownBuiltIns)
            + requestLibrary.scripts(variables: environmentLibrary.activeValues)
        for script in scripts where arguments[script.id] == nil {
            arguments[script.id] = preferences.arguments(for: script.id)
        }
        reconcileSelection()
    }

    /// Off the main thread, since it reads every script's header. Single-flight:
    /// a change during a scan queues one more scan instead of starting another.
    private func reloadIfChanged() {
        guard !isScanning else { return needsRescan = true }
        isScanning = true
        let generation = scanGeneration
        let directory = scriptsDirectory
        Task {
            let discovered = await Self.discoverScripts(in: directory)
            isScanning = false
            if generation == scanGeneration, directory == scriptsDirectory, discovered != scripts.filter(\.isUserFile) {
                reloadScripts(discovered)
            }
            // Changes during the scan get one more, so a busy folder can't starve the list.
            if needsRescan {
                needsRescan = false
                reloadIfChanged()
            }
        }
    }

    @concurrent private static func discoverScripts(in directory: URL) async -> [Script] {
        ScriptDiscovery.discoverScripts(in: directory)
    }

    // MARK: - Filter and selection

    func focusSearch() {
        searchFocusRequest += 1
    }

    /// While filtering the first match is selected, so Return always has a target.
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

    /// Stops it if running, makes it executable if not, otherwise starts it (after any `@confirm`).
    func toggleRun(_ script: Script) {
        if !script.isExecutable {
            makeExecutable(script)
        } else if let run = runs.activeRun(for: script) {
            pressStop(run)
        } else {
            requestRun(script, arguments: arguments(for: script))
        }
    }

    func stopAll() {
        runs.stopAll()
    }

    func stopAllBeforeQuit() {
        runs.stopAllBeforeQuit()
    }

    func confirm(_ pending: PendingRun) {
        pendingRun = nil
        startRun(pending.script, arguments: pending.arguments, in: pending.tab)
    }

    func canRunAgain(_ tab: OutputTab) -> Bool {
        guard let script = script(id: tab.scriptID) else { return false }
        return script.isExecutable && !isRunning(script)
    }

    func runAgain(_ tab: OutputTab) {
        guard canRunAgain(tab), let script = script(id: tab.scriptID) else {
            SystemActions.beep()
            return
        }
        requestRun(script, arguments: tab.arguments, in: tab)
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

    /// Brings the window up for the confirmation if needed (a menu bar run, say).
    private func requestRun(_ script: Script, arguments: String, in tab: OutputTab? = nil) {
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
            startRun(script, arguments: arguments, in: tab)
            return
        }
        pendingRun = PendingRun(script: script, arguments: arguments, tab: tab)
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

    /// Reruns in `existing` if it's still open, else opens a new tab. Only a new
    /// tab is selected, so a background repeat can't steal focus.
    private func startRun(_ script: Script, arguments: String, in existing: OutputTab? = nil) {
        let tab: OutputTab
        if let existing, tabs.contains(where: { $0 === existing }) {
            tab = existing
            tab.prepareForNextRun()
        } else {
            tab = OutputTab(script: script, arguments: arguments)
            tabs.append(tab)
            selectedTabID = tab.id
        }
        argumentStore.remember(arguments, for: script)
        notifier.askPermissionIfNeeded()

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

    func repeatRun(in tab: OutputTab) {
        guard tabs.contains(where: { $0 === tab }), let script = script(id: tab.scriptID),
              script.isExecutable, !isRunning(script)
        else {
            tab.nextRunAt = nil
            return
        }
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

    /// Closing a tab stops its run: a hidden run could never be stopped.
    func close(_ tab: OutputTab) {
        endRepeating(tab)
        tab.run?.stop() // never a kill, even right after Stop: the script may be cleaning up
        let index = tabs.firstIndex { $0.id == tab.id }
        tabs.removeAll { $0.id == tab.id }
        if selectedTabID == tab.id {
            selectedTabID = index.flatMap { tabs.indices.contains($0) ? tabs[$0].id : tabs.last?.id }
        }
    }

    func forget(_ script: Script) {
        setArguments("", for: script)
        favorites.remove(script.id)
        history.forget(scriptID: script.id)
        argumentStore.forget(script)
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

    /// Opens the copy in the editor: duplicating is usually the start of a variation.
    func duplicate(_ script: Script) {
        guard script.isUserFile else { return }
        do {
            try showNewScript(at: ScriptFile.duplicate(script.url))
        } catch {
            alert = AlertContent(couldnt: "duplicate \(script.url.lastPathComponent)", error: error)
        }
    }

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

    private func summonWindow() {
        SystemActions.showMainWindow()
        focusSearch()
    }
}
