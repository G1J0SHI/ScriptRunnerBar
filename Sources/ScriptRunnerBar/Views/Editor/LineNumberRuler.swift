import AppKit
import ScriptRunnerBarCore

/// Line numbers down the left edge, with a dot on lines that have a problem.
final class LineNumberRuler: NSRulerView {
    var issues: [Int: SyntaxIssue.Severity] = [:] {
        didSet { needsDisplay = true }
    }

    var lineCount = 1 {
        didSet { if lineCount != oldValue { refreshThickness() } }
    }

    private var font: NSFont { NSFont.monospacedDigitSystemFont(ofSize: max(9, (textView?.font?.pointSize ?? 12) - 2), weight: .regular) }
    private var textView: NSTextView? { clientView as? NSTextView }

    init(textView: NSTextView) {
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 44
        NotificationCenter.default.addObserver(self, selector: #selector(redraw), name: NSText.didChangeNotification, object: textView)
        NotificationCenter.default.addObserver(self, selector: #selector(redraw), name: NSView.boundsDidChangeNotification,
                                               object: textView.enclosingScrollView?.contentView)
        // The first reveal happens before SwiftUI has sized anything (the clip view is 0 wide), so again once it has.
        NotificationCenter.default.addObserver(self, selector: #selector(clipResized), name: NSView.frameDidChangeNotification,
                                               object: textView.enclosingScrollView?.contentView)
        refreshThickness()
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func redraw() { needsDisplay = true }

    /// AppKit sizes the clip view first and gives it the gutter's inset later in the same layout pass, so this waits
    /// for the pass to finish rather than reading a stale inset of 0.
    @objc private func clipResized() {
        DispatchQueue.main.async { [weak self] in self?.revealLineStarts(retile: false) }
    }

    /// Wide enough for the biggest line number, from the width of a digit: `maximumAdvancement` is the font's widest
    /// glyph of any kind, which made the gutter about two and a half times too wide.
    func refreshThickness() {
        let digitWidth = ("0" as NSString).size(withAttributes: [.font: font]).width
        let width = (CGFloat(max(2, String(lineCount).count)) * digitWidth + 24).rounded(.up)
        if abs(ruleThickness - width) > 0.5 {
            ruleThickness = width
            revealLineStarts()
        }
        needsDisplay = true
    }

    /// AppKit leaves the start of long lines hidden under the gutter until you scroll left;
    /// unless you have scrolled sideways, this moves to where the lines really start.
    func revealLineStarts(retile: Bool = true) {
        guard let scrollView else { return }
        // So the clip view's inset matches the gutter now, not at the next layout. Not when called from a resize,
        // which is AppKit's layout already, so it can't loop.
        if retile { scrollView.tile() }
        let clip = scrollView.contentView
        let start = -clip.contentInsets.left
        guard clip.bounds.minX <= 0, abs(clip.bounds.minX - start) > 0.5 else { return }
        clip.scroll(to: NSPoint(x: start, y: clip.bounds.minY))
        scrollView.reflectScrolledClipView(clip)
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView, let layout = textView.layoutManager, let container = textView.textContainer else { return }
        NSColor.textBackgroundColor.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: bounds.maxX - 1, y: bounds.minY, width: 1, height: bounds.height).fill()

        let text = textView.string as NSString
        let visible = textView.visibleRect
        let glyphs = layout.glyphRange(forBoundingRect: visible, in: container)
        let characters = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let caretLine = text.lineRange(for: NSRange(location: min(textView.selectedRange().location, text.length), length: 0)).location

        var number = 1 + (0..<characters.location).reduce(0) { $0 + (text.character(at: $1) == 10 ? 1 : 0) }
        var index = characters.location
        while index <= NSMaxRange(characters), index < text.length {
            let lineRange = text.lineRange(for: NSRange(location: index, length: 0))
            let fragment = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: lineRange.location), effectiveRange: nil)
            draw(number, at: fragment, isCaretLine: lineRange.location == caretLine)
            index = NSMaxRange(lineRange)
            number += 1
        }

        let endsWithNewline = text.length == 0 || text.character(at: text.length - 1) == 10
        if endsWithNewline, NSMaxRange(characters) >= text.length {
            draw(number, at: layout.extraLineFragmentRect, isCaretLine: textView.selectedRange().location == text.length)
        }
    }

    private func draw(_ number: Int, at fragment: NSRect, isCaretLine: Bool) {
        guard let textView else { return }
        let top = convert(NSPoint(x: 0, y: fragment.minY + textView.textContainerOrigin.y), from: textView).y
        let label = String(number) as NSString
        let colour: NSColor = isCaretLine ? .labelColor : .secondaryLabelColor
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: colour]
        let size = label.size(withAttributes: attributes)
        label.draw(at: NSPoint(x: bounds.maxX - size.width - 8, y: top + (fragment.height - size.height) / 2), withAttributes: attributes)

        if let severity = issues[number] {
            NSColor(severity == .error ? Theme.failure : Theme.warning).setFill()
            NSBezierPath(ovalIn: NSRect(x: 6, y: top + (fragment.height - 7) / 2, width: 7, height: 7)).fill()
        }
    }
}
