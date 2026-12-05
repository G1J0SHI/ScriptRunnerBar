import AppKit
import SwiftUI

/// SwiftUI views don't scroll on a wheel or trackpad, so this hands those events to `forward`. It claims nothing
/// else: clicks, drags and hovering fall through to the SwiftUI view under it.
struct ScrollWheelForwarder: NSViewRepresentable {
    let forward: (NSEvent) -> Void

    func makeNSView(context: Context) -> ForwardingView { ForwardingView() }

    func updateNSView(_ view: ForwardingView, context: Context) { view.forward = forward }

    final class ForwardingView: NSView {
        var forward: ((NSEvent) -> Void)?

        /// AppKit asks which view is under the pointer for each event; only a scroll gets this one.
        override func hitTest(_ point: NSPoint) -> NSView? {
            NSApp.currentEvent?.type == .scrollWheel ? super.hitTest(point) : nil
        }

        override func scrollWheel(with event: NSEvent) {
            if let forward { forward(event) } else { super.scrollWheel(with: event) }
        }
    }
}
