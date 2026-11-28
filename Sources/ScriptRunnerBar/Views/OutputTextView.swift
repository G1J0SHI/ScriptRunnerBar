import AppKit
import ScriptRunnerBarCore
import SwiftUI

extension Notification.Name {
    /// Opens the find bar over the visible output.
    static let findInOutput = Notification.Name("ScriptRunnerBar.findInOutput")
}

/// A tab's output in an AppKit text view. New output is appended without
/// laying out what's already there, so long runs stay smooth. It has the
/// standard find bar, and URLs and existing file paths become links.
struct OutputTextView: NSViewRepresentable {
    let tab: OutputTab
    /// Passed in (rather than read from `tab` here) so SwiftUI updates the
    /// view whenever they change.
    let pieceCount: Int
    let generation: Int
    let changedLines: [Int]
    let fontSize: CGFloat
    let scrollToEndRequest: Int
    /// False while you've scrolled up from the newest output.
    @Binding var isAtBottom: Bool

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
        context.coordinator.attach(scrollView: scrollView, textView: textView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.render(tab, fontSize: fontSize, scrollToEndRequest: scrollToEndRequest)
    }

    @MainActor
    final class Coordinator: NSObject {
        private static let changedLineColor = NSColor.systemYellow.withAlphaComponent(0.22)
        private static let links = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        /// Absolute or home-relative paths; only ones that exist become links.
        private static let paths = try? NSRegularExpression(pattern: #"(?<![\w/~.])~?/[\w.@+\-/]*[\w/]"#)

        @Binding private var isAtBottom: Bool
        private weak var scrollView: NSScrollView?
        private weak var textView: NSTextView?
        /// Touched only on the main actor; nonisolated so deinit can remove them.
        nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

        private var tabID: UUID?
        private var generation = -1
        private var fontSize: CGFloat = 0
        private var renderedPieces = 0
        /// Where link detection resumes: the start of the last unfinished line.
        private var unscannedFrom = 0
        private var highlighted: [Int] = []
        private var scrollToEndRequest = 0
        /// Stays at the newest output until you scroll up; scrolling back down
        /// (or Jump to Latest) resumes it.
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

        deinit {
            observers.forEach(NotificationCenter.default.removeObserver)
        }

        func render(_ tab: OutputTab, fontSize: CGFloat, scrollToEndRequest request: Int) {
            guard let textView, let storage = textView.textStorage else { return }
            let redraw = tab.id != tabID || tab.generation != generation || fontSize != self.fontSize
            storage.beginEditing()
            if redraw {
                storage.setAttributedString(omittedNotice(tab, size: fontSize))
                (tabID, generation, self.fontSize) = (tab.id, tab.generation, fontSize)
                (renderedPieces, unscannedFrom, highlighted) = (0, storage.length, [])
            }
            if renderedPieces < tab.pieces.count {
                let appended = NSMutableAttributedString()
                for piece in tab.pieces[renderedPieces...] {
                    appended.append(NSAttributedString(string: piece.text, attributes: ANSIPalette.appKitAttributes(for: piece.style, size: fontSize)))
                }
                storage.append(appended)
                renderedPieces = tab.pieces.count
                addLinks(in: storage, finished: tab.isFinished)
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

        private func omittedNotice(_ tab: OutputTab, size: CGFloat) -> NSAttributedString {
            guard tab.omittedCount > 0 else { return NSAttributedString() }
            var style = ANSIStyle.plain
            style.isDim = true
            return NSAttributedString(
                string: "[ \(tab.omittedCount) earlier characters not shown; Copy Tab Output copies everything ]\n",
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

            Self.links?.enumerateMatches(in: storage.string, range: range) { match, _, _ in
                if let match, let url = match.url { storage.addAttribute(.link, value: url, range: match.range) }
            }
            Self.paths?.enumerateMatches(in: storage.string, range: range) { match, _, _ in
                guard let match, storage.attribute(.link, at: match.range.location, effectiveRange: nil) == nil else { return }
                let path = (text.substring(with: match.range) as NSString).expandingTildeInPath
                if FileManager.default.fileExists(atPath: path) {
                    storage.addAttribute(.link, value: URL(fileURLWithPath: path), range: match.range)
                }
            }
        }

        private func highlight(lines: [Int], in storage: NSTextStorage) {
            highlighted = lines
            let wanted = Set(lines)
            var index = 0
            (storage.string as NSString).enumerateSubstrings(in: NSRange(location: 0, length: storage.length), options: [.byLines, .substringNotRequired]) { _, range, _, _ in
                if wanted.contains(index) { storage.addAttribute(.backgroundColor, value: Self.changedLineColor, range: range) }
                index += 1
            }
        }

        /// Within a line of the end counts: the text view has a bottom inset.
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
