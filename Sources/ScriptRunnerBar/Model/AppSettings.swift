import Foundation
import ScriptRunnerBarCore

/// Preferences the Settings window edits with `@AppStorage`, and the model
/// reads when it needs them: one place for each key and default.
enum AppSettings {
    static let fontSizeKey = "outputFontSize"
    static let externalEditorKey = "externalEditor"
    static let showMinimapKey = "showMinimap"
    static let notificationRuleKey = "notificationRule"
    static let autoCloseMinutesKey = "autoCloseMinutes"
    static let lastTabKey = "lastScriptTab"

    static let defaultFontSize = 12.0
    static let fontSizes = 9.0...24.0
    static let longRun: TimeInterval = 10

    enum NotificationRule: String, CaseIterable, Identifiable {
        case always, smart, never
        var id: Self { self }

        var title: String {
            switch self {
            case .always: "Every run"
            case .smart: "Long runs, or when the window isn\u{2019}t in front"
            case .never: "Never"
            }
        }
    }

    static let autoCloseChoices = [0, 5, 15, 60]

    private static var defaults: UserDefaults { .standard }

    static var notificationRule: NotificationRule {
        defaults.string(forKey: notificationRuleKey).flatMap(NotificationRule.init(rawValue:)) ?? .smart
    }

    static var autoCloseMinutes: Int { defaults.integer(forKey: autoCloseMinutesKey) }

    static var lastTab: ScriptTab {
        get { defaults.string(forKey: lastTabKey).flatMap(ScriptTab.init(rawValue:)) ?? .mine }
        set { defaults.set(newValue.rawValue, forKey: lastTabKey) }
    }

    static var fontSize: Double {
        let stored = defaults.double(forKey: fontSizeKey)
        return stored == 0 ? defaultFontSize : stored
    }

    /// nil resets to the default size.
    static func adjustFontSize(by step: Double?) {
        let size = step.map { (fontSize + $0).clamped(to: fontSizes) } ?? defaultFontSize
        defaults.set(size, forKey: fontSizeKey)
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}

extension AppSettings {
    static var externalEditor: ExternalEditor {
        get { UserDefaults.standard.string(forKey: externalEditorKey).flatMap(ExternalEditor.init(rawValue:)) ?? .system }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: externalEditorKey) }
    }
}
