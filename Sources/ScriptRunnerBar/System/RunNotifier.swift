import Foundation
import ScriptRunnerBarCore
import UserNotifications

/// Posts "finished" notifications; clicking one opens that run's tab.
@MainActor
final class RunNotifier: NSObject, UNUserNotificationCenterDelegate {
    nonisolated private static let tabKey = "tabID"

    private var isAvailable = false
    /// Called with the tab's id when a notification is clicked.
    var onOpen: ((UUID) -> Void)?

    func requestAuthorization() {
        // The framework throws outside an app bundle (e.g. `swift run`).
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            Task { @MainActor in self?.isAvailable = granted }
        }
    }

    func notifyFinished(scriptName: String, outcome: RunOutcome, tabID: UUID) {
        let body: String
        switch outcome {
        case .success: body = "Finished successfully"
        case .failure(let code): body = "Failed with exit code \(code)"
        case .killed: return  // the user stopped it; no need to tell them
        }
        guard isAvailable else { return }

        let content = UNMutableNotificationContent()
        content.title = scriptName
        content.body = body
        content.sound = .default
        content.userInfo = [Self.tabKey: tabID.uuidString]
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        )
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// The settings decide whether to notify at all, so show it even while
    /// the app is in front.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = (response.notification.request.content.userInfo[Self.tabKey] as? String).flatMap(UUID.init(uuidString:)) else { return }
        await MainActor.run { onOpen?(id) }
    }
}
