import AppKit
import ScriptRunnerBarCore
import SwiftUI

/// A narrow overview of the script in the tokenizer's colours, scrolling with the editor.
/// Click to centre a line, drag the slider, or scroll over it.
struct MinimapView: View {
    let text: String
    let language: SyntaxChecker.Language?
    let viewport: EditorViewport

    static let width: CGFloat = 84
    private static let columnWidth: CGFloat = 0.6
    @State private var blocks: [[MinimapBlock]] = []
    @State private var dragStartLine: Int?
    @State private var isHovering = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        GeometryReader { geometry in
            // The viewport and state are read inside the canvas on purpose. A Canvas redraws when an observable or
            // @State value read in its closure changes, but not when it's only handed new plain values: it ignores
            // a new closure. (Both checked in a test app, Dec 2026.)
            Canvas { context, size in draw(in: &context, layout: layout(height: size.height)) }
                .id(appearance)
                .contentShape(Rectangle())
                .gesture(drag(height: geometry.size.height))
        }
        .overlay(ScrollWheelForwarder { viewport.scrollWheel?($0) })
        .frame(width: Self.width)
        .background(Color(nsColor: .textBackgroundColor))
        .onHover { isHovering = $0 }
        .accessibilityHidden(true)
        .task(id: text) {
            // A pause, so typing doesn't redraw it on every key.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let (contents, language) = (text, language)
            blocks = await Task.detached { MinimapModel.blocks(for: HighlightedDocument(text: contents, language: language)) }.value
        }
    }

    private var appearance: SyntaxPalette.Appearance {
        switch (colorScheme == .dark, contrast == .increased) {
        case (false, false): .light
        case (true, false): .dark
        case (false, true): .lightHighContrast
        case (true, true): .darkHighContrast
        }
    }

    private func layout(height: CGFloat) -> MinimapLayout {
        MinimapLayout(
            lineCount: max(viewport.lineCount, blocks.count), firstVisibleLine: viewport.firstLine,
            visibleLines: viewport.visibleLines, height: Double(height)
        )
    }

    private func drag(height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let layout = layout(height: height)
                if dragStartLine == nil {
                    // Grabbing the slider keeps it under the pointer; clicking elsewhere centres that line first.
                    dragStartLine = layout.sliderContains(value.startLocation.y)
                        ? layout.firstLine
                        : layout.firstLine(centeringY: value.startLocation.y)
                }
                guard let start = dragStartLine else { return }
                let line = layout.firstLine(draggingFrom: start, by: value.translation.height)
                if line != viewport.firstLine { viewport.scrollTo?(line) }
            }
            .onEnded { _ in dragStartLine = nil }
    }

    private func draw(in context: inout GraphicsContext, layout: MinimapLayout) {
        let rowHeight = CGFloat(layout.rowHeight)
        for index in layout.visibleRows where index < blocks.count {
            let top = CGFloat(layout.y(ofLineIndex: index))
            for block in blocks[index] {
                let rgb = block.kind.map { SyntaxPalette.color($0, appearance) } ?? SyntaxPalette.plainText(appearance)
                let rect = CGRect(
                    x: 6 + CGFloat(block.startColumn) * Self.columnWidth, y: top,
                    width: max(1, CGFloat(block.length) * Self.columnWidth), height: max(1, rowHeight - 0.5)
                )
                context.fill(Path(rect), with: .color(Color(red: rgb.red, green: rgb.green, blue: rgb.blue).opacity(0.8)))
            }
        }
        let slider = CGRect(x: 1, y: layout.sliderTop, width: Self.width - 2, height: max(layout.sliderHeight, 8))
        let shape = Path(roundedRect: slider, cornerRadius: 4)
        let emphasised = isHovering || dragStartLine != nil
        context.fill(shape, with: .color(.primary.opacity(emphasised ? 0.14 : 0.08)))
        context.stroke(shape, with: .color(.primary.opacity(emphasised ? 0.22 : 0.12)), lineWidth: 0.5)
    }
}
