import Foundation

public struct RGB: Equatable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(_ hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    public var luminance: Double {
        func channel(_ value: Double) -> Double { value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
    }

    /// WCAG contrast ratio, from 1 (none) to 21 (black on white).
    public static func contrast(_ first: RGB, _ second: RGB) -> Double {
        let (high, low) = (max(first.luminance, second.luminance), min(first.luminance, second.luminance))
        return (high + 0.05) / (low + 0.05)
    }
}

/// Syntax colours for each appearance. A test holds every one to WCAG AA (4.5:1) on its background,
/// and the high contrast sets to AAA (7:1), so a pretty colour can't quietly become unreadable.
public enum SyntaxPalette {
    public enum Appearance: CaseIterable, Sendable {
        case light, dark, lightHighContrast, darkHighContrast

        public var isDark: Bool { self == .dark || self == .darkHighContrast }
        public var isHighContrast: Bool { self == .lightHighContrast || self == .darkHighContrast }
    }

    /// What the editor background is in each appearance (`textBackgroundColor`).
    public static func background(_ appearance: Appearance) -> RGB {
        appearance.isDark ? RGB(0x1E1E1E) : RGB(0xFFFFFF)
    }

    public static func plainText(_ appearance: Appearance) -> RGB {
        appearance.isDark ? RGB(0xF2F2F2) : RGB(0x1F1F1F)
    }

    public static func color(_ kind: TokenKind, _ appearance: Appearance) -> RGB {
        switch (appearance, kind) {
        case (.light, .comment): RGB(0x57606A)
        case (.light, .string): RGB(0xA31515)
        case (.light, .keyword): RGB(0x6F42C1)
        case (.light, .number): RGB(0x0550AE)
        case (.light, .variable): RGB(0x953800)
        case (.light, .directive): RGB(0x116329)
        case (.dark, .comment): RGB(0x8B949E)
        case (.dark, .string): RGB(0xA5D6FF)
        case (.dark, .keyword): RGB(0xFF7B72)
        case (.dark, .number): RGB(0x79C0FF)
        case (.dark, .variable): RGB(0xFFA657)
        case (.dark, .directive): RGB(0x7EE787)
        case (.lightHighContrast, .comment): RGB(0x3D454D)
        case (.lightHighContrast, .string): RGB(0x82071E)
        case (.lightHighContrast, .keyword): RGB(0x512A97)
        case (.lightHighContrast, .number): RGB(0x033D8B)
        case (.lightHighContrast, .variable): RGB(0x702C00)
        case (.lightHighContrast, .directive): RGB(0x0B4F1F)
        case (.darkHighContrast, .comment): RGB(0xC9D1D9)
        case (.darkHighContrast, .string): RGB(0xCAE8FF)
        case (.darkHighContrast, .keyword): RGB(0xFFA198)
        case (.darkHighContrast, .number): RGB(0xA5D6FF)
        case (.darkHighContrast, .variable): RGB(0xFFC680)
        case (.darkHighContrast, .directive): RGB(0xA2F3AB)
        }
    }
}
