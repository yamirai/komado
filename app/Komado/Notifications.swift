// SPDX-License-Identifier: Apache-2.0
import KomadoCore
@preconcurrency import UserNotifications

/// macOS notifications for questions that arrive for the user (spec 7.1). Opening one shows the
/// question in the inbox.
@MainActor
final class Notifications: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private let open: @MainActor (String) -> Void

    init(open: @escaping @MainActor (String) -> Void) {
        self.open = open
        super.init()
        center.delegate = self
    }

    func requestPermission() {
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func post(_ questions: [Question]) {
        for question in questions {
            let content = UNMutableNotificationContent()
            content.title = question.card.title
            content.subtitle = question.asker.displayName
            content.body = question.card.summary
            content.threadIdentifier = question.threadId
            content.userInfo = ["questionID": question.id]
            if question.card.urgency == .blocking { content.interruptionLevel = .timeSensitive }
            center.add(UNNotificationRequest(identifier: question.id, content: content, trigger: nil))
        }
    }

    /// Shown even while a komado window is in front, since the user may be looking at another question.
    func postStranded(_ questions: [Question]) {
        for question in questions {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "An answer is waiting for its Claude Code session")
            content.body = String(localized: "“\(question.card.title)” was decided. Resume the session with claude --resume \(question.sessionId ?? "") to hand it over.")
            content.userInfo = ["questionID": question.id]
            center.add(UNNotificationRequest(identifier: "stranded-\(question.id)", content: content, trigger: nil))
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard let id = response.notification.request.content.userInfo["questionID"] as? String else { return }
        await open(id)
    }
}
