import SwiftUI

/// The app's colours, in the 60-30-10 proportion. Anything decorative picks one of the first three; the status
/// colours are separate because they carry meaning (it worked, it failed, take care), and Color.green is not a theme.
enum Theme {
    static let primary = Color(nsColor: .textBackgroundColor)
    static let secondary = Color.indigo
    static let sparkle = Color.accentColor

    static let success = Color.green
    static let failure = Color.red
    static let warning = Color.orange

    static let washOpacity = 0.12
    static let highlightOpacity = 0.18
    static let fieldRadius: CGFloat = 6
}

extension Color {
    /// A quiet tint behind an icon, badge or row.
    var wash: Color { opacity(Theme.washOpacity) }

    /// A stronger tint for what is selected or being dropped on.
    var highlight: Color { opacity(Theme.highlightOpacity) }
}

extension View {
    /// A text field's surface: the primary colour with a hairline, as a native field has.
    func fieldSurface() -> some View {
        background(Theme.primary, in: RoundedRectangle(cornerRadius: Theme.fieldRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.fieldRadius).strokeBorder(.separator))
    }
}
