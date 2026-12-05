import AppKit
import ScriptRunnerBarCore
import SwiftUI

/// What an editor window gives its content: a way to close the window and to say there are unsaved edits. A class,
/// so SwiftUI compares it by identity instead of guessing whether two closures are alike.
@MainActor
final class EditorHost {
    let close: () -> Void
    let markEdited: (Bool) -> Void
    let focusEditor: () -> Void

    init(close: @escaping () -> Void, markEdited: @escaping (Bool) -> Void, focusEditor: @escaping () -> Void) {
        self.close = close
        self.markEdited = markEdited
        self.focusEditor = focusEditor
    }
}

extension EnvironmentValues {
    @Entry var editorHost: EditorHost?
}

/// Each script opens in a window of its own, so several can be open and the main window stays usable.
@MainActor
final class EditorWindows: NSObject, NSWindowDelegate {
    private var windows: [String: NSWindow] = [:]
    private var focused: Set<ObjectIdentifier> = []

    func open(_ draft: ScriptEditorDraft, model: AppModel) {
        let id = draft.script.id
        if let existing = windows[id] {
            existing.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 880, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false
        )
        window.title = draft.script.displayName
        window.representedURL = draft.script.canEditSource ? draft.script.url : nil
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setFrameAutosaveName("Editor")
        let host = EditorHost(
            close: { [weak self, weak window] in
                guard let window else { return }
                window.isDocumentEdited = false
                window.close()
                self?.windows.removeValue(forKey: id)
            },
            markEdited: { [weak window] in window?.isDocumentEdited = $0 },
            focusEditor: { [weak window] in window.map(Self.focusEditor(in:)) }
        )
        let content = ScriptEditorSheet(draft: draft).environment(model).environment(\.editorHost, host)
        let controller = NSHostingController(rootView: content)
        controller.sceneBridgingOptions = [.title, .toolbars]
        window.contentViewController = controller
        window.toolbarStyle = .unified
        window.setContentSize(NSSize(width: 880, height: 700))
        window.center()
        windows[id] = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// The code is what you opened the window for, but the toolbar's Arguments field comes first in line for focus.
    func windowDidBecomeKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, focused.insert(ObjectIdentifier(window)).inserted else { return }
        DispatchQueue.main.async { Self.focusEditor(in: window) }
    }

    private static func focusEditor(in window: NSWindow) {
        guard let editor = window.contentView?.firstDescendant(of: EditorTextView.self) else { return }
        window.makeFirstResponder(editor)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender.isDocumentEdited else { return true }
        return SystemActions.confirm(
            title: "Discard changes to \u{201C}\(sender.title)\u{201D}?",
            message: "Your unsaved edits will be lost. Cancel, then press \u{2318}S to keep them.",
            button: "Discard"
        )
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        windows = windows.filter { $0.value !== window }
        focused.remove(ObjectIdentifier(window))
    }
}

private extension NSView {
    func firstDescendant<T: NSView>(of type: T.Type) -> T? {
        for view in subviews {
            if let match = view as? T ?? view.firstDescendant(of: type) { return match }
        }
        return nil
    }
}
