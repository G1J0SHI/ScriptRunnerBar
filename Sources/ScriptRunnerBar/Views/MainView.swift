import ScriptRunnerBarCore
import SwiftUI

struct MainView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        @Bindable var model = model

        VSplitView {
            ScriptListView()
                .frame(minHeight: 140, idealHeight: 340)
            OutputPaneView()
                .frame(minHeight: 120, idealHeight: 220)
        }
        .frame(minWidth: 560, minHeight: 440)
        .navigationTitle(model.scriptsDirectory.lastPathComponent)
        .navigationSubtitle(model.scriptsDirectory.abbreviatedPath)
        .searchable(text: $model.filter, placement: .toolbar, prompt: "Filter")
        .searchFocused($isSearchFocused)
        .onSubmit(of: .search) { model.runSelected() }
        .background {
            Button("Clear Filter or Hide Window") {
                if model.filter.isEmpty { dismissWindow(id: WindowID.main) } else { model.filter = "" }
            }
            .keyboardShortcut(.cancelAction)
            .frame(width: 0, height: 0)
            .opacity(0)
            .accessibilityHidden(true)
        }
        .onAppear {
            isSearchFocused = true
            model.isMainWindowOpen = true
            model.unseenFailure = nil
        }
        .onDisappear { model.isMainWindowOpen = false }
        .toolbar { toolbarContent }
        .onChange(of: model.searchFocusRequest) { isSearchFocused = true }
        .scriptsFolderPicker(isPresented: $model.isChoosingFolder, model: model)
        .sheet(isPresented: $model.isShowingOnboarding, onDismiss: model.onboardingDismissed) { OnboardingSheet() }
        .sheet(isPresented: $model.isNamingScript) { NewScriptSheet() }
        .sheet(isPresented: $model.isBrowsingToolbox) { ToolboxSheet() }
        .sheet(isPresented: $model.isSearchingScripts) { ProjectSearchSheet() }
        .sheet(isPresented: $model.isQuickRunOpen) { QuickRunSheet() }
        .sheet(isPresented: $model.isComparingOutput) { ComparePinnedSheet() }
        .sheet(isPresented: $model.isShellOpen) { ShellSheet() }
        .sheet(item: $model.scriptForPastRuns) { PastRunsSheet(script: $0) }
        .sheet(item: $model.requestDraft) { RequestSheet(draft: $0) }
        .sheet(isPresented: $model.isEditingEnvironments) {
            EnvironmentsSheet(environments: model.environments, selection: model.activeEnvironment?.id)
        }
        .dropDestination(for: URL.self) { urls, _ -> Bool in model.importDroppedFiles(urls) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.unseenFailure = nil
        }
        .scriptConfirmations(model)
        .appAlert(model)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup {
            toolbarButton(.chooseFolder, symbol: "folder")
            toolbarButton(.refresh, symbol: "arrow.clockwise")
        }

        ToolbarSpacer(.fixed)

        ToolbarItemGroup {
            toolbarButton(.openToolbox, symbol: "wrench.and.screwdriver")
            toolbarButton(.newRequest, symbol: "paperplane")
            toolbarButton(.newScript, symbol: "plus")
        }

        ToolbarSpacer(.fixed)

        ToolbarItem {
            Menu {
                ActionButton(action: .revealFolder, model: model)
                Divider()
                ActionButton(action: .runAgain, model: model)
                ActionButton(action: .stopAll, model: model)
                Divider()
                ActionButton(action: .copyOutput, model: model)
                ActionButton(action: .saveOutput, model: model)
                ActionButton(action: .clearOutput, model: model)
                ActionButton(action: .closeTab, model: model)
                ActionButton(action: .closeFinishedTabs, model: model)
            } label: {
                Label("More", systemImage: "ellipsis")
            }
            .help("More Actions")
        }
    }

    private func toolbarButton(_ action: AppAction, symbol: String) -> some View {
        Button { action.perform(in: model) } label: {
            Label(action.title, systemImage: symbol)
        }
        .help(action.tooltip)
    }
}
