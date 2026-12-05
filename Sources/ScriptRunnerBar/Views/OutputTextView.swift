import AppKit
import ScriptRunnerBarCore
import SwiftUI

extension Notification.Name {
    static let findInOutput = Notification.Name("ScriptRunnerBar.findInOutput")
}

/// A tab's output in an AppKit text view: appends without re-laying out what's
/// there, with the find bar, and links for URLs and existing file paths.
struct OutputTextView: NSViewRepresentable {
    let tab: OutputTab
    let pieceCount: Int
    let generation: Int
    let changedLines: [Int]
    let fontSize: CGFloat
    let scrollToEndRequest: Int
    @Binding var isAtBottom: Bool
    var workingDirectory: URL?
    var onOpenFile: ((String, Int?) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(isAtBottom: $isAtBottom) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.textContainerInset = NSSize(width: 4, height: 8)
        textView.linkTextAttributes = [
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand,
        ]
        textView.setAccessibilityLabel("Output")
        textView.delegate = context.coordinator
        context.coordinator.attach(scrollView: scrollView, textView: textView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.workingDirectory = workingDirectory
        context.coordinator.onOpenFile = onOpenFile
        context.coordinator.render(tab, fontSize: fontSize, scrollToEndRequest: scrollToEndRequest)
    }

    @MainActor
    final class Coordinator: NSObject {
        private static let changedLineColor = NSColor(Theme.sparkle).withAlphaComponent(0.22)
        private static let links = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

        var workingDirectory: URL?
        var onOpenFile: ((String, Int?) -> Void)?
        @Binding private var isAtBottom: Bool
        private weak var scrollView: NSScrollView?
        private weak var textView: NSTextView?
        private var observers: [NSObjectProtocol] = []

        private var tabID: UUID?
        private var generation = -1
        private var fontSize: CGFloat = 0
        private var renderedPieces = 0
        private var renderedTail = 0
        private var tailVersion = -1
        private var unscannedFrom = 0
        private var highlighted: [Int] = []
        private var scrollToEndRequest = 0
        private var isFollowing = true

        init(isAtBottom: Binding<Bool>) {
            _isAtBottom = isAtBottom
        }

        func attach(scrollView: NSScrollView, textView: NSTextView) {
            self.scrollView = scrollView
            self.textView = textView
            scrollView.contentView.postsBoundsChangedNotifications = true
            textView.postsFrameChangedNotifications = true
            let center = NotificationCenter.default
            observers = [
                center.addObserver(forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.scrolled() }
                },
                // Layout can grow the text after an append; keep the end in view.
                center.addObserver(forName: NSView.frameDidChangeNotification, object: textView, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { if self?.isFollowing == true { self?.scrollToEnd() } }
                },
                center.addObserver(forName: .findInOutput, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.showFindBar() }
                },
            ]
        }

        isolated deinit {
            observers.forEach(NotificationCenter.default.removeObserver)
        }

        func render(_ tab: OutputTab, fontSize: CGFloat, scrollToEndRequest request: Int) {
            guard let textView, let storage = textView.textStorage else { return }
            let redraw = tab.id != tabID || tab.generation != generation || fontSize != self.fontSize
            storage.beginEditing()
            if redraw {
                storage.setAttributedString(omittedNotice(tab, size: fontSize))
                (tabID, generation, self.fontSize) = (tab.id, tab.generation, fontSize)
                (renderedPieces, renderedTail, tailVersion, unscannedFrom, highlighted) = (0, 0, -1, storage.length, [])
            }
            if renderedPieces < tab.pieces.count || tab.tailVersion != tailVersion {
                // The live tail always sits at the very end: take it off before anything committed is added.
                if renderedTail > 0 {
                    storage.deleteCharacters(in: NSRange(location: storage.length - renderedTail, length: renderedTail))
                    renderedTail = 0
                }
                if renderedPieces < tab.pieces.count {
                    storage.append(attributed(tab.pieces[renderedPieces...], size: fontSize))
                    renderedPieces = tab.pieces.count
                    addLinks(in: storage, finished: tab.isFinished)
                }
                let live = attributed(tab.tail[...], size: fontSize)
                if live.length > 0 {
                    let start = storage.length
                    storage.append(live)
                    renderedTail = live.length
                    linkifyCompleteLines(from: start, in: storage)
                }
                tailVersion = tab.tailVersion
            }
            if tab.changedLines != highlighted {
                highlight(lines: tab.changedLines, in: storage)
            }
            storage.endEditing()

            if request != scrollToEndRequest {
                scrollToEndRequest = request
                isFollowing = true
            }
            if redraw { isFollowing = true }
            if isFollowing { scrollToEnd() }
        }

        private func attributed(_ pieces: ArraySlice<OutputTab.Piece>, size: CGFloat) -> NSAttributedString {
            let result = NSMutableAttributedString()
            for piece in pieces {
                result.append(NSAttributedString(string: piece.text, attributes: ANSIPalette.appKitAttributes(for: piece.style, size: size)))
            }
            return result
        }

        private func omittedNotice(_ tab: OutputTab, size: CGFloat) -> NSAttributedString {
            guard tab.omittedCount > 0 else { return NSAttributedString() }
            var style = ANSIStyle.plain
            style.isDim = true
            let kept = tab.discardedCount > 0
                ? "Copy Tab Output copies the newest \(OutputTab.storedLimit.formatted()) characters"
                : "Copy Tab Output copies everything"
            return NSAttributedString(
                string: "[ \(tab.omittedCount) earlier characters not shown; \(kept) ]\n",
                attributes: ANSIPalette.appKitAttributes(for: style, size: size)
            )
        }

        /// Scans whole lines only, so a URL split across two chunks is still found.
        private func addLinks(in storage: NSTextStorage, finished: Bool) {
            let text = storage.string as NSString
            let lastNewline = text.range(of: "\n", options: .backwards).location
            let end = finished ? text.length : (lastNewline == NSNotFound ? unscannedFrom : lastNewline + 1)
            guard end > unscannedFrom else { return }
            let range = NSRange(location: unscannedFrom, length: end - unscannedFrom)
            unscannedFrom = end
            linkify(range, in: storage)
        }

        /// The live tail is replaced on every change, so its links are found again each time, for whole lines only.
        private func linkifyCompleteLines(from start: Int, in storage: NSTextStorage) {
            let whole = NSRange(location: start, length: storage.length - start)
            let lastNewline = (storage.string as NSString).range(of: "\n", options: .backwards, range: whole).location
            guard lastNewline != NSNotFound else { return }
            linkify(NSRange(location: start, length: lastNewline + 1 - start), in: storage)
        }

        private func linkify(_ range: NSRange, in storage: NSTextStorage) {
            Self.links?.enumerateMatches(in: storage.string, range: range) { match, _, _ in
                if let match, let url = match.url { storage.addAttribute(.link, value: url, range: match.range) }
            }
            // Files that exist, with the line when the output gave one, so a click can open the editor there.
            for reference in FileReferenceScanner.references(in: storage.string, range: range) {
                guard storage.attribute(.link, at: reference.range.location, effectiveRange: nil) == nil,
                      let file = reference.resolved(from: workingDirectory),
                      FileManager.default.fileExists(atPath: file.path) else { continue }
                storage.addAttribute(.link, value: reference.linkURL(for: file), range: reference.range)
            }
        }

        private func highlight(lines: [Int], in storage: NSTextStorage) {
            highlighted = lines
            let wanted = Set(lines)
            var index = 0
            let whole = NSRange(location: 0, length: storage.length)
            (storage.string as NSString).enumerateSubstrings(in: whole, options: [.byLines, .substringNotRequired]) { _, range, _, _ in
                if wanted.contains(index) { storage.addAttribute(.backgroundColor, value: Self.changedLineColor, range: range) }
                index += 1
            }
        }

        private var atBottom: Bool {
            guard let scrollView, let textView else { return true }
            return scrollView.contentView.bounds.maxY >= textView.frame.maxY - 20
        }

        /// To the very end, inset included, after laying out what was appended.
        private func scrollToEnd() {
            guard let scrollView, let textView else { return }
            if let container = textView.textContainer { textView.layoutManager?.ensureLayout(for: container) }
            let clip = scrollView.contentView
            let bottom = max(0, textView.frame.height - clip.bounds.height)
            if abs(clip.bounds.origin.y - bottom) > 0.5 {
                clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: bottom))
                scrollView.reflectScrolledClipView(clip)
            }
            report(atBottom: true)
        }

        private func scrolled() {
            isFollowing = atBottom
            report(atBottom: isFollowing)
        }

        /// Deferred: this can run while SwiftUI is updating the view.
        private func report(atBottom: Bool) {
            guard atBottom != isAtBottom else { return }
            DispatchQueue.main.async { [weak self] in self?.isAtBottom = atBottom }
        }

        private func showFindBar() {
            guard let textView else { return }
            textView.window?.makeFirstResponder(textView)
            let action = NSMenuItem()
            action.tag = NSTextFinder.Action.showFindInterface.rawValue
            textView.performTextFinderAction(action)
        }
    }
}

extension OutputTextView.Coordinator: NSTextViewDelegate {
    /// A link to a line of a file opens the external editor there; any other link behaves as usual.
    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard let url = link as? URL, let line = FileReference.line(inLink: url), let onOpenFile else { return false }
        onOpenFile(url.path, line)
        return true
    }
}
