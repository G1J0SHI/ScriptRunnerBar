import ScriptRunnerBarCore
import SwiftUI

struct ScriptEditorSheet: View {
    private enum AfterSaving { case stay, close, run }

    let script: Script
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.editorHost) private var host
    @AppStorage(AppSettings.fontSizeKey) private var fontSize = AppSettings.defaultFontSize
    @AppStorage(AppSettings.showMinimapKey) private var showMinimap = true

    @State private var text: String
    @State private var savedText: String
    @State private var loadedAt: Date?
    @State private var saveError: String?
    @State private var isAskingToOverwrite = false
    @State private var isAskingToDiscard = false
    @State private var pendingAfterSaving = AfterSaving.stay
    @State private var report: SyntaxReport?
    @State private var isChecking = false
    @State private var jumpToLine: Int?
    @State private var isShowingHistory = false
    @State private var isAskingForLine = false
    @State private var lineText = ""
    @State private var isEditingHeader = false
    @State private var diskChanged = false
    @State private var viewport = EditorViewport()
    @State private var runTab: OutputTab?
    @State private var runArguments = ""
    @State private var showsRunPanel = false

    init(draft: ScriptEditorDraft) {
        script = draft.script
        _text = State(initialValue: draft.source.text)
        _savedText = State(initialValue: draft.source.text)
        _loadedAt = State(initialValue: draft.source.modifiedAt)
        _jumpToLine = State(initialValue: draft.line)
    }

    private var isReadOnly: Bool { !script.canEditSource }
    private var isDirty: Bool { text != savedText }
    private var language: SyntaxChecker.Language? { SyntaxChecker.language(shebang: script.shebang, filename: script.filename) }

    private var commandClickHandler: ((Int) -> Bool)? {
        guard !isReadOnly else { return nil }
        return { offset in goToDefinition(at: offset) }
    }

    // MARK: - Body

    var body: some View {
        VStack(spacing: 0) {
            if isReadOnly { readOnlyBanner }
            codeArea
            if diskChanged { changedOnDiskBanner }
            if showsRunPanel, let runTab { runPanel(runTab) }
            IssuesPanel(report: report, isChecking: isChecking) { jumpToLine = $0 }
        }
        .frame(minWidth: 640, idealWidth: 820, minHeight: 420, idealHeight: 580)
        .navigationTitle(script.displayName)
        .navigationSubtitle(isReadOnly ? "Built-in \u{00B7} \(script.filename) \u{00B7} Read-only" : script.url.abbreviatedPath)
        .toolbar { toolbar }
        .background {
            Button("Close") { isDirty ? (isAskingToDiscard = true) : closeEditor() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .interactiveDismissDisabled(isDirty)
        .task { if !isReadOnly { runCheck() } }
        .onAppear { runArguments = model.arguments(for: script) }
        .onChange(of: isDirty) { _, edited in host?.markEdited(edited) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in checkDisk() }
        .sheet(isPresented: $isEditingHeader) {
            HeaderFormSheet(header: ScriptHeader.parse(text)) { text = $0.applying(to: text, commentMarker: EditOperations.commentMarker(for: language)) }
        }
        .sheet(isPresented: $isShowingHistory) {
            VersionHistorySheet(script: script, currentText: text) { text = $0 }
        }
        .alert("Go to Line", isPresented: $isAskingForLine) {
            TextField("Line number", text: $lineText)
            Button("Go") {
                if let line = Int(lineText.trimmingCharacters(in: .whitespaces)) { jumpToLine = line }
                lineText = ""
            }
            Button("Cancel", role: .cancel) { lineText = "" }
        }
        .confirmationDialog("Save changes to \u{201C}\(script.filename)\u{201D}?", isPresented: $isAskingToDiscard, titleVisibility: .visible) {
            Button("Save") { save(.close) }
            Button("Discard Changes", role: .destructive) { closeEditor() }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("Your changes will be lost if you discard them.")
        }
        .confirmationDialog("\u{201C}\(script.filename)\u{201D} changed on disk", isPresented: $isAskingToOverwrite, titleVisibility: .visible) {
            Button("Overwrite", role: .destructive) { save(pendingAfterSaving, overwritingChanges: true) }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("It was edited somewhere else after you opened it. Saving replaces those edits with yours.")
        }
        .alert("Couldn\u{2019}t save the script", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
    }

    // MARK: - Subviews

    private var codeArea: some View {
        HStack(spacing: 0) {
            CodeEditorView(text: $text, isEditable: !isReadOnly, fontSize: fontSize,
                           accessibilityLabel: "\(isReadOnly ? "Source" : "Editor") of \(script.displayName)",
                           language: language, issues: report?.issues ?? [], jumpToLine: $jumpToLine,
                           onCommandClick: commandClickHandler, viewport: viewport)
            if showMinimap {
                Divider()
                MinimapView(text: text, language: language, viewport: viewport)
            }
        }
    }

    // MARK: - Actions

    /// An editor window closes itself; a sheet is dismissed.
    private func closeEditor() {
        if let host { host.close() } else { dismiss() }
    }

    private var toolbar: some ToolbarContent {
        EditorToolbar(
            isReadOnly: isReadOnly, isDirty: isDirty, isRunning: runTab.map { !$0.isFinished } ?? false,
            hasArgumentForm: !script.argumentSpecs.isEmpty, report: report, isChecking: isChecking,
            externalEditorName: AppSettings.externalEditor.displayName,
            runArguments: $runArguments, showMinimap: $showMinimap,
            actions: EditorToolbarActions(
                goToLine: { isAskingForLine = true },
                save: { save() },
                run: { save(.run) },
                check: { runCheck() },
                revert: { text = savedText },
                editHeader: { isEditingHeader = true },
                showHistory: { isShowingHistory = true },
                openExternally: { model.openInExternalEditor(path: script.url.path, line: nil) },
                copySource: { SystemActions.copyToClipboard(text) },
                focusEditor: { host?.focusEditor() }
            )
        )
    }

    private var readOnlyBanner: some View {
        HStack(spacing: 10) {
            Label("This is a built-in script, so it can\u{2019}t be changed here.", systemImage: "lock.fill")
                .font(.callout)
            Spacer()
            Button("Copy to Scripts Folder to Edit") {
                closeEditor()
                model.copyToScriptsFolder(script)
            }
            .buttonStyle(.glass)
            .controlSize(.small)
        }
        .editorBanner(tint: .secondary)
    }

    /// Command-click on a function name goes to where it is defined: here, or in a helper file (opened externally,
    /// so nothing in this editor is replaced).
    private func goToDefinition(at offset: Int) -> Bool {
        guard let name = HelperIndex.word(at: offset, in: text), let found = HelperIndex.index(forScriptAt: script.url, text: text)[name] else {
            return false
        }
        if found.path == script.url.path {
            jumpToLine = found.line
        } else {
            model.openInExternalEditor(path: found.path, line: found.line)
        }
        return true
    }

    /// The output of an editor run, under the code. Nothing closes, so fix and run again is one keystroke.
    private func runPanel(_ tab: OutputTab) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Text("Output").font(.subheadline.weight(.semibold))
                Spacer()
                Button { showsRunPanel = false } label: { IconLabel("Hide Output", systemImage: "chevron.down") }
                    .buttonStyle(.borderless)
                    .help("Hide the output (the run keeps going)")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            RunHeaderView(tab: tab)
            Divider()
            OutputBody(tab: tab)
            if tab.acceptsInput { InputBar(tab: tab) }
        }
        .frame(height: 240)
    }

    private func runInPanel() {
        runTab = model.runForEditor(script, arguments: runArguments, reusing: runTab)
        showsRunPanel = runTab != nil
    }

    /// Looks for edits made elsewhere. With nothing unsaved the new text is just loaded; otherwise the person is asked.
    private func checkDisk() {
        guard !isReadOnly, !isShowingHistory else { return }
        let modified = try? script.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        switch ExternalChangePolicy.decide(diskModifiedAt: modified, loadedAt: loadedAt, hasUnsavedEdits: isDirty) {
        case .nothing: break
        case .reload: reloadFromDisk()
        case .conflict: diskChanged = true
        }
    }

    private func reloadFromDisk() {
        guard let source = try? script.loadSource() else { return }
        text = source.text
        savedText = source.text
        loadedAt = source.modifiedAt
        diskChanged = false
        runCheck()
    }

    private var changedOnDiskBanner: some View {
        HStack(spacing: 10) {
            Label("This file was changed in another app.", systemImage: "exclamationmark.triangle.fill").font(.callout)
            Spacer()
            Button("Load Their Version") { reloadFromDisk() }
            Button("Keep Mine") {
                loadedAt = try? script.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                diskChanged = false
            }
            .help("Your next save replaces their changes")
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .editorBanner(tint: Theme.warning)
    }

    /// Checks the text in the editor, saved or not, without blocking the window.
    private func runCheck() {
        guard !isChecking else { return }
        isChecking = true
        let (contents, shebang, filename) = (text, script.shebang, script.filename)
        Task {
            let result = await Task.detached { SyntaxChecker.check(contents: contents, shebang: shebang, filename: filename) }.value
            report = result
            isChecking = false
        }
    }

    private func save(_ after: AfterSaving = .stay, overwritingChanges: Bool = false) {
        do {
            if isDirty {
                let versions = VersionStore.standard
                _ = try? versions.record(savedText, for: script.id)
                loadedAt = try script.saveSource(text, loadedAt: loadedAt, overwritingChanges: overwritingChanges)
                savedText = text
                _ = try? versions.record(text, for: script.id)
                runCheck()
            }
            switch after {
            case .stay: break
            case .close: closeEditor()
            case .run: runInPanel()
            }
        } catch Script.SourceError.changedOnDisk {
            pendingAfterSaving = after
            isAskingToOverwrite = true
        } catch {
            saveError = error.localizedDescription
        }
    }
}
