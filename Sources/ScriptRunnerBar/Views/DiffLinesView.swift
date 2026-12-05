import ScriptRunnerBarCore
import SwiftUI

/// Two versions of some text, line by line: `+` and `−` as well as colour, so it reads without telling red from green.
struct DiffLinesView: View {
    let lines: [DiffLine]

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text("\(Self.marker(line))\(line.text)")
                        .font(.system(.callout, design: .monospaced))
                        .fixedSize()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Self.background(line))
                        .accessibilityLabel("\(Self.description(line)) \(line.text)")
                }
            }
            .padding(8)
        }
    }

    private static func marker(_ line: DiffLine) -> String {
        switch line.kind {
        case .same: "  "
        case .added: "+ "
        case .removed: "\u{2212} "
        }
    }

    private static func description(_ line: DiffLine) -> String {
        switch line.kind {
        case .same: "Unchanged"
        case .added: "Added"
        case .removed: "Removed"
        }
    }

    private static func background(_ line: DiffLine) -> Color {
        switch line.kind {
        case .same: .clear
        case .added: Theme.success.highlight
        case .removed: Theme.failure.highlight
        }
    }
}
