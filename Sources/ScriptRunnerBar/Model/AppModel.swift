import AppKit
import Foundation
import ScriptRunnerBarCore

/// Owns all UI state and is the only entry point for actions. Runs live in
/// `RunCoordinator`; this mirrors which scripts are running.
@Observable
@MainActor
final class AppModel {
    @ObservationIgnored let preferences: PreferenceStore
    @ObservationIgnored let notifier = RunNotifier()
    @ObservationIgnored private let runs = RunCoordinator()
    @ObservationIgnored private var folderWatcher: FolderWatcher?
    @ObservationIgnored private var hotKeys: [GlobalHotKey] = []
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
    var secretValues: [String: [String: String]] = [:]
    var repoChoices: [URL] = []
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
    private(set) var runLogs: [RunLog] = []

    var selection: Script.ID?
    var scriptTab = AppSettings.lastTab {
        didSet {
            guard scriptTab != oldValue else { return }
            AppSettings.lastTab = scriptTab
            reconcileSelection()
        }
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
    var isSearchingScripts = false
    var scriptForPastRuns: Script?
    var isShellOpen = false
    var automationProblems: [String] = []
    @ObservationIgnored var scheduler: Scheduler?
    @ObservationIgnored var pathWatchers: [PathWatcher] = []
    @ObservationIgnored var automationSignature = ""
    @ObservationIgnored var didFireLoginTriggers = false
    var chains: [Chain] = []
    var runningChain: String?
    @ObservationIgnored var finishHandlers: [Script.ID: (RunOutcome) -> Void] = [:]
    var searchSeed = ""
    var pendingLink: PendingLink?
    var linkPolicy: LinkPolicy {
        didSet { preferences.linkPolicy = linkPolicy }
    }
    var isBrowsingToolbox = false
    var isQuickRunOpen = false
    var inputToSend: ScriptInput?
    var pinnedTabID: OutputTab.ID?
    var isComparingOutput = false
    var requestDraft: RequestDraft?
    var isEditingEnvironments = false
    @ObservationIgnored let editors = EditorWindows()

    init(preferences: PreferenceStore = PreferenceStore()) {
        self.preferences = preferences
        scriptsDirectory = preferences.scriptsDirectory
        favorites = preferences.favorites
        history = preferences.runHistory
        linkPolicy = preferences.linkPolicy
        isGlobalHotKeyEnabled = preferences.isGlobalHotKeyEnabled
        shownBuiltIns = preferences.shownBuiltIns
        hasCompletedOnboarding = preferences.hasCompletedOnboarding
        requestLibrary = RequestLibrary(preferences: preferences)
        environmentLibrary = EnvironmentLibrary(preferences: preferences)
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
        reloadRunLogs()
        chains = (try? ChainLibrary().load()) ?? []
        hotKeys = [
            GlobalHotKey(.showWindow) { [weak self] in self?.summonWindow() },
            GlobalHotKey(.quickRun) { [weak self] in self?.summonQuickRun() },
        ]
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.fireWakeTriggers() }
        }
        rebuildAutomation()
        applyGlobalHotKey()
        watchScriptsFolder()
        reloadScripts()
        showOnboardingIfFirstLaunch()
    }

    // MARK: - Derived state

    var runningCount: Int { runningIDs.count }
    var hasRunningScripts: Bool { !runningIDs.isEmpty }
    var selectedTab: OutputTab? { tabs.first { $0.id == selectedTabID } ?? tabs.last }
    var selectedScript: Script? { selection.flatMap(script(id:)) }
    var isFiltering: Bool { !filter.trimmingCharacters(in: .whitespaces).isEmpty }
    var visibleScripts: [Script] {
        if scriptTab == .history { return [] }
        return isFiltering ? searchIndex.rank(filter, history: history) : scripts.filter { scriptTab.contains($0) }
    }

    var visibleRunLogs: [RunLog] {
        isFiltering ? runLogs.filter { $0.matches(filter, scriptName: historyName(of: $0)) } : runLogs
    }

    func historyName(of log: RunLog) -> String {
        script(id: log.scriptPath)?.displayName ?? URL(fileURLWithPath: log.scriptPath).lastPathComponent
    }

    func count(in tab: ScriptTab) -> Int {
        tab == .history ? visibleRunLogs.count : searchIndex.count(matching: filter, where: { tab.contains($0) })
    }

    var sections: [ScriptSection] {
        isFiltering
            ? ScriptSection.ranked(visibleScripts)
            : ScriptSection.sections(of: visibleScripts, favorites: favorites, recent: history.recentScriptIDs)
    }

    func script(id: Script.ID) -> Script? { scripts.first { $0.id == id } }
    func isRunning(_ script: Script) -> Bool { runningIDs.contains(script.id) }
    func isFavorite(_ script: Script) -> Bool { favorites.contains(script.id) }
    func arguments(for script: Script) -> String { arguments[script.id] ?? "" }
    func lastRun(of script: Script) -> RunRecord? { history.lastRecord(for: script.id) }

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
        scanGeneration += 1
        scripts = (discovered ?? ScriptDiscovery.discoverScripts(in: scriptsDirectory))
            + Toolbox.runnableScripts(showing: shownBuiltIns)
            + requestLibrary.scripts(variables: environmentLibrary.activeValues)
        for script in scripts where arguments[script.id] == nil {
            arguments[script.id] = preferences.arguments(for: script.id)
        }
        reconcileSelection()
        rebuildAutomation()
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
        if Self.runsInTerminal(pending.script, tab: pending.tab, piped: pending.piped) {
            runInTerminal(pending.script, typed: pending.arguments)
        } else {
            startRun(pending.script, arguments: pending.arguments, in: pending.tab, trace: pending.trace, piped: pending.piped)
        }
    }

    private static func runsInTerminal(_ script: Script, tab: OutputTab?, piped: PipedOutput?) -> Bool {
        script.wantsTerminal && tab == nil && piped == nil
    }

    /// Brings the window up for the confirmation if needed (a menu bar run, say).
    func requestRun(_ script: Script, arguments typed: String, in tab: OutputTab? = nil, trace: Bool = false, piped: PipedOutput? = nil) {
        let piped = piped ?? tab?.piped
        let tab = tab.flatMap { isPinned($0) ? nil : $0 }
        if Self.runsInTerminal(script, tab: tab, piped: piped), script.confirmationPrompt == nil {
            runInTerminal(script, typed: typed)
            return
        }
        var arguments = typed
        if !script.argumentSpecs.isEmpty {
            do {
                arguments = try resolvedArguments(for: script, typed: typed)
            } catch {
                alert = AlertContent(couldnt: "run \(script.displayName)", error: error)
                return
            }
        }
        // A request that doesn't parse opens in the editor, which says what's wrong.
        if script.isRequest, script.request?.curl == nil {
            editRequest(script)
            return
        }
        if let missing = script.requestInvocation(typed: arguments)?.missing, !missing.isEmpty {
            alert = missingVariablesAlert(for: script, missing: missing)
            return
        }
        if let problem = preflightProblem(for: script) {
            alert = AlertContent(title: "Can\u{2019}t run \(script.displayName)", message: problem)
            return
        }
        guard script.confirmationPrompt != nil else {
            startRun(script, arguments: arguments, in: tab, trace: trace, piped: piped)
            return
        }
        pendingRun = PendingRun(script: script, arguments: arguments, trace: trace, tab: tab, piped: piped)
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
    private func startRun(_ script: Script, arguments: String, in existing: OutputTab? = nil, trace: Bool = false, piped: PipedOutput? = nil) {
        let tab: OutputTab
        if let existing, tabs.contains(where: { $0 === existing }) {
            tab = existing
            tab.prepareForNextRun()
        } else {
            tab = OutputTab(script: script, arguments: arguments, piped: piped)
            tabs.append(tab)
            selectedTabID = tab.id
        }
        tab.typicalDuration = history.typicalDuration(for: script.id)
        if mayRemember(arguments: arguments, for: script) { argumentStore.remember(arguments, for: script) }
        notifier.askPermissionIfNeeded()

        do {
            tab.run = try runs.start(
                script,
                arguments: arguments,
                trace: trace,
                environment: preferences.userEnvironment,
                input: tab.piped?.text,
                onOutput: outputHandler(for: script, tab: tab),
                onFinish: { [weak self, weak tab] outcome, duration in
                    tab?.finish(outcome, duration: duration)
                    self?.recordRun(of: script, outcome: outcome, duration: duration)
                    if let tab { self?.saveLog(of: tab, script: script, outcome: outcome, duration: duration) }
                    if let tab { self?.runFinished(in: tab, script: script, outcome: outcome, duration: duration) }
                    self?.finishHandlers.removeValue(forKey: script.id)?(outcome)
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
              script.isExecutable, !isRunning(script), !isPinned(tab)
        else {
            tab.nextRunAt = nil
            return
        }
        startRun(script, arguments: tab.arguments, in: tab)
    }

    // MARK: - Favorites

    func toggleFavorite(_ script: Script) {
        if favorites.remove(script.id) == nil { favorites.insert(script.id) }
    }

    func toggleFavoriteForSelection() {
        if let script = selectedScript { toggleFavorite(script) } else { SystemActions.beep() }
    }

    // MARK: - Toolbox

    func showBuiltIns(_ shown: Set<ToolboxScript.ID>) {
        isBrowsingToolbox = false
        shownBuiltIns = shown.union(Toolbox.scripts.filter { isRunning($0) }.map(\.id))
        reloadScripts()
    }

    private func recordRun(of script: Script, outcome: RunOutcome, duration: TimeInterval) {
        history.record(RunRecord(scriptID: script.id, outcome: outcome, duration: duration))
    }

    /// Forgets the run records, and the input and output saved with them.
    func clearHistory() {
        history = RunHistory()
        runLogs = []
        Task.detached { RunLogStore.standard.forgetAll() }
    }

    func removeRun(_ log: RunLog) {
        runLogs.removeAll { $0.uniqueID == log.uniqueID }
        Task.detached { RunLogStore.standard.remove(log) }
    }

    func reloadRunLogs() {
        Task {
            runLogs = await Task.detached { RunLogStore.standard.recent(limit: RunHistory.limit) }.value
        }
    }

    private func syncRunState() {
        runningIDs = Set(runs.activeRuns.map(\.script.id))
    }

    /// Closing a tab stops its run: a hidden run could never be stopped.
    func close(_ tab: OutputTab) {
        if pinnedTabID == tab.id { pinnedTabID = nil }
        endRepeating(tab)
        tab.run?.stop()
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
        for hotKey in hotKeys { if isGlobalHotKeyEnabled { hotKey.register() } else { hotKey.unregister() } }
    }

    /// Quick Run from outside the app (the global shortcut, the menu bar), bringing the window forward first.
    func summonQuickRun() {
        SystemActions.showMainWindow()
        isQuickRunOpen = true
    }

    private func summonWindow() {
        SystemActions.showMainWindow()
        focusSearch()
    }
}
