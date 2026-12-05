import AppKit

/// What the editor currently shows, so the minimap can draw the visible part and scroll the editor. Only the minimap
/// reads it, so scrolling redraws the minimap and nothing else.
@MainActor @Observable
final class EditorViewport {
    var firstLine = 1
    var visibleLines = 40
    var lineCount = 1
    @ObservationIgnored var scrollTo: ((Int) -> Void)?
    @ObservationIgnored var scrollWheel: ((NSEvent) -> Void)?
}
