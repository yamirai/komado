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
            if question.card.urgency == .blocking { content.interruptionLevel = .timeSensitive }
            add(content, id: question.id, opening: question.id)
        }
    }

    func postStranded(_ questions: [Question]) {
        for question in questions {
            let content = UNMutableNotificationContent()
            (content.title, content.body) = StrandedAnswers.message(for: question)
            add(content, id: "stranded-\(question.id)", opening: question.id)
        }
    }

    /// Posts at once; opening it shows the question in the inbox.
    private func add(_ content: UNMutableNotificationContent, id: String, opening questionID: String) {
        content.userInfo = ["questionID": questionID]
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// Shown even while a komado window is in front, since the user may be looking at another question.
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
