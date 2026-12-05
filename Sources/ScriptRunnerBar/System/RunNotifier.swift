import Foundation
import ScriptRunnerBarCore
import UserNotifications

/// Posts "finished" notifications; clicking one opens that run's tab.
@MainActor
final class RunNotifier: NSObject, UNUserNotificationCenterDelegate {
    nonisolated private static let tabKey = "tabID"

    private var isAvailable = false
    var onOpen: ((UUID) -> Void)?

    private var hasAsked = false

    /// At launch: handles clicks and learns whether notifications are already
    /// allowed. Doesn't ask: a prompt before anything has run has no context.
    func start() {
        // The framework throws outside an app bundle (e.g. `swift run`).
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        Task { isAvailable = await Self.status(of: center).isAllowed }
    }

    /// Asks once, when the first run starts: that's when "tell me when it's
    /// done" makes sense. Does nothing if you've already answered.
    func askPermissionIfNeeded() {
        guard !hasAsked, Bundle.main.bundleIdentifier != nil else { return }
        hasAsked = true
        let center = UNUserNotificationCenter.current()
        Task {
            let status = await Self.status(of: center)
            guard status == .notDetermined else { return }
            isAvailable = await (try? center.requestAuthorization(options: [.alert, .sound])) ?? false
        }
    }

    private static func status(of center: UNUserNotificationCenter) async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    /// A `# @notify` rule matched the script's output.
    func notifyMatch(scriptName: String, text: String, tabID: UUID) {
        guard isAvailable else { return }
        let content = UNMutableNotificationContent()
        content.title = scriptName
        content.body = "Output contains \u{201C}\(text)\u{201D}"
        content.sound = .default
        content.userInfo = [Self.tabKey: tabID.uuidString]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    func notifyChain(name: String, succeeded: Bool, stoppedAt step: String?) {
        guard isAvailable else { return }
        let content = UNMutableNotificationContent()
        content.title = name
        content.body = succeeded ? "Chain finished" : "Chain stopped at \(step ?? "a step")"
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    func notifyFinished(scriptName: String, outcome: RunOutcome, tabID: UUID) {
        let body: String
        switch outcome {
        case .success: body = "Finished successfully"
        case .failure(let code): body = "Failed with exit code \(code)"
        case .killed: return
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

    /// Called off the main actor; `open(tabID:)` hops back to it.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let tabID = response.notification.request.content.userInfo[Self.tabKey] as? String
        guard let id = tabID.flatMap(UUID.init(uuidString:)) else { return }
        await open(tabID: id)
    }

    private func open(tabID: UUID) {
        onOpen?(tabID)
    }
}

private extension UNAuthorizationStatus {
    var isAllowed: Bool { self == .authorized || self == .provisional }
}
