import AppKit
import ScriptRunnerBarCore

/// The script editor's text view: editing keys, directive completion and a highlighted current line.
/// It uses TextKit 1 so the line-number gutter can read line positions directly.
final class EditorTextView: NSTextView {
    var language: SyntaxChecker.Language?
    var onEffectiveAppearanceChange: (() -> Void)?
    var onCommandClick: ((Int) -> Bool)?

    static func make() -> EditorTextView {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        layout.addTextContainer(container)
        return EditorTextView(frame: .zero, textContainer: container)
    }

    private var indentUnit: String { EditOperations.indentUnit(for: string) }

    // MARK: - Keys

    override func insertTab(_ sender: Any?) {
        guard isEditable else { return }
        apply(EditOperations.indent(string, selection: selection, unit: indentUnit))
    }

    override func insertBacktab(_ sender: Any?) {
        guard isEditable else { return }
        apply(EditOperations.outdent(string, selection: selection, unit: indentUnit))
    }

    override func insertNewline(_ sender: Any?) {
        guard isEditable, selectedRange().length == 0 else { return super.insertNewline(sender) }
        insertText(EditOperations.newlineInsertion(string, caret: selectedRange().location, unit: indentUnit), replacementRange: selectedRange())
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags == .command else { return super.performKeyEquivalent(with: event) }
        switch event.charactersIgnoringModifiers {
        case "f":
            let action = NSMenuItem()
            action.tag = NSTextFinder.Action.showFindInterface.rawValue
            performTextFinderAction(action)
            return true
        case "/" where isEditable:
            apply(EditOperations.toggleComment(string, selection: selection, marker: EditOperations.commentMarker(for: language)))
            return true
        default:
            return super.performKeyEquivalent(with: event)
        }
    }

    private var selection: Range<Int> {
        let range = selectedRange()
        return range.location..<(range.location + range.length)
    }

    /// Changes only the stretch of text that differs, so undo, the scroll position and colours elsewhere are left alone.
    private func apply(_ edit: TextEdit) {
        let old = string as NSString, new = edit.text as NSString
        var lead = 0
        while lead < min(old.length, new.length), old.character(at: lead) == new.character(at: lead) { lead += 1 }
        var trail = 0
        while trail < min(old.length, new.length) - lead, old.character(at: old.length - 1 - trail) == new.character(at: new.length - 1 - trail) { trail += 1 }

        let range = NSRange(location: lead, length: old.length - lead - trail)
        let replacement = new.substring(with: NSRange(location: lead, length: new.length - lead - trail))
        if range.length > 0 || !replacement.isEmpty, shouldChangeText(in: range, replacementString: replacement) {
            replaceCharacters(in: range, with: replacement)
            didChangeText()
        }
        setSelectedRange(NSRange(location: edit.selection.lowerBound, length: edit.selection.count))
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command), let onCommandClick {
            let index = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
            if onCommandClick(index) { return }
        }
        super.mouseDown(with: event)
    }

    // MARK: - Header completion

    private var directiveSuggestion: (range: NSRange, names: [String])? {
        let text = string as NSString
        let caret = selectedRange().location
        let line = text.lineRange(for: NSRange(location: caret, length: 0))
        let column = caret - line.location
        let lineText = text.substring(with: line).trimmingCharacters(in: .newlines)
        guard let suggestion = DirectiveCompletion.suggestions(forLine: lineText, caret: column) else { return nil }
        return (NSRange(location: line.location + suggestion.replacing.lowerBound, length: suggestion.replacing.count), suggestion.items.map(\.name))
    }

    override var rangeForUserCompletion: NSRange {
        directiveSuggestion?.range ?? super.rangeForUserCompletion
    }

    override func completions(forPartialWordRange charRange: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>) -> [String]? {
        guard let suggestion = directiveSuggestion else { return super.completions(forPartialWordRange: charRange, indexOfSelectedItem: index) }
        index.pointee = 0
        return suggestion.names
    }

    /// Typing `@` in a header comment opens the list; the arrow keys and Return choose from it.
    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        super.insertText(insertString, replacementRange: replacementRange)
        if insertString as? String == "@", directiveSuggestion != nil {
            DispatchQueue.main.async { [weak self] in self?.complete(nil) }
        }
    }

    // MARK: - Appearance and current line

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onEffectiveAppearanceChange?()
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting stillSelectingFlag: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelectingFlag)
        needsDisplay = true
        enclosingScrollView?.verticalRulerView?.needsDisplay = true
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard isEditable, selectedRange().length == 0, let layout = layoutManager else { return }
        let text = string as NSString
        let location = min(selectedRange().location, text.length)
        var line = layout.extraLineFragmentRect
        if location < text.length || text.length == 0 || text.character(at: text.length - 1) != 10 {
            let glyph = layout.glyphIndexForCharacter(at: min(location, max(0, text.length - 1)))
            line = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        }
        guard !line.isEmpty else { return }
        NSColor.unemphasizedSelectedContentBackgroundColor.withAlphaComponent(0.3).setFill()
        NSRect(x: 0, y: line.minY + textContainerOrigin.y, width: bounds.width, height: line.height).fill()
    }
}
