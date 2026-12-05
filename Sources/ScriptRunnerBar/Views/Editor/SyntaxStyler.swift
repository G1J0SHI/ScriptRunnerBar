import AppKit
import ScriptRunnerBarCore

extension SyntaxPalette.Appearance {
    /// Dark or light, and the stronger set when Increase Contrast is on in System Settings.
    static func current(for appearance: NSAppearance) -> Self {
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        switch (isDark, highContrast) {
        case (true, true): return .darkHighContrast
        case (true, false): return .dark
        case (false, true): return .lightHighContrast
        case (false, false): return .light
        }
    }
}

extension RGB {
    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
}

/// Keeps a text view's colours in step with its text, recolouring only the lines an edit touched.
@MainActor
final class SyntaxStyler {
    private(set) var document: HighlightedDocument
    private var appearance = SyntaxPalette.Appearance.light

    init(language: SyntaxChecker.Language?) {
        document = HighlightedDocument(text: "", language: language)
    }

    var language: SyntaxChecker.Language? { document.language }

    /// Starts over with new text: the file was opened, reverted or restored.
    func reset(text: String, language: SyntaxChecker.Language?) {
        document = HighlightedDocument(text: text, language: language)
    }

    /// Folds in an edit by replacing only the lines between the unchanged top and bottom, and says which lines to recolour.
    func update(to text: String) -> Range<Int> {
        let old = document.lines, new = text.components(separatedBy: "\n")
        var lead = 0
        while lead < min(old.count, new.count), old[lead] == new[lead] { lead += 1 }
        var trail = 0
        while trail < min(old.count, new.count) - lead, old[old.count - 1 - trail] == new[new.count - 1 - trail] { trail += 1 }
        return document.replaceLines(lead..<(old.count - trail), with: Array(new[lead..<(new.count - trail)]))
    }

    /// Colours `lines` of `storage`; with `nil`, every line, which is what opening a file does.
    func apply(to storage: NSTextStorage, lines: Range<Int>? = nil, font: NSFont, appearance: NSAppearance) {
        self.appearance = SyntaxPalette.Appearance.current(for: appearance)
        let range = lines ?? 0..<document.lineCount
        guard !range.isEmpty, range.upperBound <= document.lineCount else { return }

        var offset = document.lines[..<range.lowerBound].reduce(0) { $0 + $1.utf16.count + 1 }
        let plain: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: SyntaxPalette.plainText(self.appearance).nsColor]
        let colours = Dictionary(uniqueKeysWithValues: TokenKind.allCases.map { ($0, SyntaxPalette.color($0, self.appearance).nsColor) })

        storage.beginEditing()
        for index in range {
            let length = document.lines[index].utf16.count
            guard offset + length <= storage.length else { break }
            storage.setAttributes(plain, range: NSRange(location: offset, length: length))
            for token in document.tokens(inLine: index) {
                storage.addAttribute(.foregroundColor, value: colours[token.kind] ?? NSColor.textColor,
                                     range: NSRange(location: offset + token.start, length: token.length))
            }
            offset += length + 1
        }
        storage.endEditing()
    }
}
