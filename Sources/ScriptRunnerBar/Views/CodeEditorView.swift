import AppKit
import ScriptRunnerBarCore
import SwiftUI

/// The script editor: colours, a line-number gutter, editing keys and header completion.
/// No smart quotes or autocorrect: they corrupt scripts. Read-only still lets you select, copy and search.
struct CodeEditorView: NSViewRepresentable {
    @Binding var text: String
    let isEditable: Bool
    let fontSize: CGFloat
    let accessibilityLabel: String
    var language: SyntaxChecker.Language?
    var issues: [SyntaxIssue] = []
    @Binding var jumpToLine: Int?
    var onCommandClick: ((Int) -> Bool)?
    var viewport: EditorViewport?

    init(
        text: Binding<String>, isEditable: Bool, fontSize: CGFloat, accessibilityLabel: String,
        language: SyntaxChecker.Language? = nil, issues: [SyntaxIssue] = [], jumpToLine: Binding<Int?> = .constant(nil),
        onCommandClick: ((Int) -> Bool)? = nil, viewport: EditorViewport? = nil
    ) {
        self.onCommandClick = onCommandClick
        self.viewport = viewport
        _text = text
        self.isEditable = isEditable
        self.fontSize = fontSize
        self.accessibilityLabel = accessibilityLabel
        self.language = language
        self.issues = issues
        _jumpToLine = jumpToLine
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = EditorTextView.make()
        textView.delegate = context.coordinator
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.textContainerInset = NSSize(width: 6, height: 8)
        textView.textColor = .textColor
        textView.backgroundColor = .textBackgroundColor
        // No wrapping: long lines scroll sideways, as in a code editor. A text view made in code may otherwise only
        // grow to the size it first had, which leaves nothing to scroll: the text is laid out but cut off.
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isHorizontallyResizable = true
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = false
        textView.setAccessibilityLabel(accessibilityLabel)

        let scrollView = NSScrollView()
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        let ruler = LineNumberRuler(textView: textView)
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true
        context.coordinator.attach(textView: textView, ruler: ruler)
        context.coordinator.observeScroll(of: scrollView, viewport: viewport)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? EditorTextView else { return }
        let coordinator = context.coordinator
        textView.isEditable = isEditable
        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let fontChanged = textView.font != font
        if fontChanged {
            textView.font = font
            textView.typingAttributes = [.font: font, .foregroundColor: NSColor.textColor]
            coordinator.fontDidChange()
        }
        textView.language = language
        textView.onCommandClick = onCommandClick

        // Only when the text was changed from outside (Revert, Restore, a new file):
        // replacing it while you type would reset the cursor and the undo stack.
        if textView.string != text {
            textView.string = text
            coordinator.restyleEverything(text: text, language: language)
            coordinator.textWasReplaced()
        } else if fontChanged || coordinator.styler.language != language {
            coordinator.restyleEverything(text: text, language: language)
        }

        coordinator.showIssues(issues)
        coordinator.reportLineCount()
        if let line = jumpToLine {
            coordinator.jump(to: line)
            DispatchQueue.main.async { jumpToLine = nil }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        @Binding private var text: String
        let styler = SyntaxStyler(language: nil)
        private weak var textView: EditorTextView?
        private weak var ruler: LineNumberRuler?
        private weak var scrollView: NSScrollView?
        private var viewport: EditorViewport?
        private var lineStarts = LineStarts("")

        init(text: Binding<String>) {
            _text = text
        }

        func attach(textView: EditorTextView, ruler: LineNumberRuler) {
            self.textView = textView
            self.ruler = ruler
            textView.onEffectiveAppearanceChange = { [weak self] in self?.recolour() }
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? EditorTextView else { return }
            text = textView.string
            let changed = styler.update(to: textView.string)
            apply(lines: changed)
            reportLineCount()
        }

        // MARK: - Viewport (for the minimap)

        func observeScroll(of scrollView: NSScrollView, viewport: EditorViewport?) {
            guard let viewport else { return }
            self.scrollView = scrollView
            self.viewport = viewport
            scrollView.contentView.postsBoundsChangedNotifications = true
            scrollView.contentView.postsFrameChangedNotifications = true
            // Scrolling moves the bounds; resizing the window changes the frame, and with it how many lines fit.
            // The observers end with the scroll view they watch.
            for name in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] {
                NotificationCenter.default.addObserver(forName: name, object: scrollView.contentView, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.reportViewport() }
                }
            }
            viewport.scrollTo = { [weak self] line in self?.scroll(toFirstLine: line) }
            viewport.scrollWheel = { [weak scrollView] event in scrollView?.scrollWheel(with: event) }
        }

        private var lineHeight: CGFloat {
            let font = textView?.font ?? NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
            return max(textView?.layoutManager?.defaultLineHeight(for: font) ?? 14, 1)
        }

        func reportViewport() {
            guard let viewport, let scrollView, let textView else { return }
            let clip = scrollView.contentView
            let top = clip.bounds.minY + scrollView.contentInsets.top
            let shown = clip.bounds.height - scrollView.contentInsets.top - scrollView.contentInsets.bottom
            let first = line(atY: top - textView.textContainerOrigin.y, in: textView)
            let visible = max(1, Int(shown / lineHeight))
            if viewport.firstLine != first { viewport.firstLine = first }
            if viewport.visibleLines != visible { viewport.visibleLines = visible }
        }

        func reportLineCount() {
            guard let textView else { return }
            lineStarts = LineStarts(textView.string)
            ruler?.lineCount = lineStarts.lineCount
            guard let viewport else { return }
            if viewport.lineCount != lineStarts.lineCount { viewport.lineCount = lineStarts.lineCount }
            reportViewport()
        }

        /// The line under a height in the text container, from where the lines were actually laid out.
        private func line(atY offset: CGFloat, in textView: NSTextView) -> Int {
            guard let layout = textView.layoutManager, let container = textView.textContainer, !textView.string.isEmpty,
                  offset > 0 else { return 1 }
            if offset >= layout.usedRect(for: container).maxY { return lineStarts.lineCount }
            let glyph = layout.glyphIndex(for: NSPoint(x: 0, y: offset), in: container)
            return lineStarts.line(containing: layout.characterIndexForGlyph(at: glyph))
        }

        /// The top of a line in the text container, where it was actually laid out.
        private func top(ofLine line: Int, in textView: NSTextView) -> CGFloat {
            guard let layout = textView.layoutManager, line > 1 else { return 0 }
            let offset = lineStarts.offset(ofLine: line)
            // The empty line after a final newline has no glyphs; it is the extra line fragment.
            if offset >= (textView.string as NSString).length { return layout.extraLineFragmentRect.minY }
            return layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: offset), effectiveRange: nil).minY
        }

        /// Makes the line the first one shown, without touching the caret or the focus. The clip view clamps it, insets
        /// included, so the top and the very last line are both reachable.
        func scroll(toFirstLine line: Int) {
            guard let scrollView, let textView else { return }
            let clip = scrollView.contentView
            var bounds = clip.bounds
            bounds.origin.y = line <= 1
                ? -scrollView.contentInsets.top
                : top(ofLine: line, in: textView) + textView.textContainerOrigin.y - scrollView.contentInsets.top
            clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
            scrollView.reflectScrolledClipView(clip)
        }

        /// The gutter's digits are sized from the editor's font.
        func fontDidChange() { ruler?.refreshThickness() }

        /// New text may have lines wider than the view, which AppKit would start under the gutter.
        func textWasReplaced() { ruler?.revealLineStarts() }

        func textViewDidChangeSelection(_ notification: Notification) {
            ruler?.needsDisplay = true
        }

        func restyleEverything(text: String, language: SyntaxChecker.Language?) {
            styler.reset(text: text, language: language)
            recolour()
        }

        func showIssues(_ issues: [SyntaxIssue]) {
            var byLine: [Int: SyntaxIssue.Severity] = [:]
            for issue in issues {
                guard let line = issue.line else { continue }
                if byLine[line] != .error { byLine[line] = issue.severity }
            }
            if ruler?.issues != byLine { ruler?.issues = byLine }
        }

        func jump(to line: Int) {
            guard let textView else { return }
            let offset = EditOperations.offset(ofLine: line, in: textView.string)
            let range = (textView.string as NSString).lineRange(for: NSRange(location: offset, length: 0))
            textView.setSelectedRange(NSRange(location: range.location, length: 0))
            textView.scrollRangeToVisible(range)
            textView.window?.makeFirstResponder(textView)
        }

        private func recolour() { apply(lines: nil) }

        private func apply(lines: Range<Int>?) {
            guard let textView, let storage = textView.textStorage else { return }
            let font = textView.font ?? NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
            styler.apply(to: storage, lines: lines, font: font, appearance: textView.effectiveAppearance)
        }
    }
}
