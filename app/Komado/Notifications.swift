// SPDX-License-Identifier: Apache-2.0
import KomadoCore
@preconcurrency import UserNotifications

/// macOS notifications for questions that arrive for the user (spec 7.1). Opening one shows the
/// question in the inbox.
@MainActor
final class Notifications: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private let open: @MainActor (String, Inbox.Section) -> Void

    init(open: @escaping @MainActor (String, Inbox.Section) -> Void) {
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
            if question.card.urgency.known == .blocking { content.interruptionLevel = .timeSensitive }
            add(content, id: question.id, opening: question.id, in: .toYou)
        }
    }

    func postStranded(_ questions: [Question]) {
        for question in questions {
            let content = UNMutableNotificationContent()
            (content.title, content.body) = StrandedAnswers.message(for: question)
            // The user's own question, under "Sent".
            add(content, id: "stranded-\(question.id)", opening: question.id, in: .fromYou)
        }
    }

    func postNeglected(_ questions: [Question]) {
        for question in questions {
            let content = UNMutableNotificationContent()
            (content.title, content.body) = NeglectedQuestions.message(for: question)
            add(content, id: "neglected-\(question.id)", opening: question.id, in: .fromYou)
        }
    }

    /// Posts at once; opening it shows the question in the inbox.
    private func add(_ content: UNMutableNotificationContent, id: String, opening questionID: String, in section: Inbox.Section) {
        content.userInfo = ["questionID": questionID, "section": section.rawValue]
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
        let info = response.notification.request.content.userInfo
        guard let id = info["questionID"] as? String else { return }
        await open(id, (info["section"] as? String).flatMap(Inbox.Section.init(rawValue:)) ?? .toYou)
    }
}
