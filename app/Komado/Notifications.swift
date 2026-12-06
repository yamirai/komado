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
        let undo = UNNotificationAction(identifier: Self.undoAction, title: String(localized: "Undo"))
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.waitingAnswerCategory, actions: [undo], intentIdentifiers: []),
        ])
    }

    private nonisolated static let undoAction = "undo"
    private static let waitingAnswerCategory = "waitingAnswer"
    /// Takes back an answer waiting to be sent.
    var undoAnswer: (@MainActor (String) async -> Void)?

    /// An answer Claude is sending for the user, with Undo while it waits (spec 8.6).
    func postClaudeAnswer(_ question: Question, label: String) {
        postWaitingAnswer(questionID: question.id, title: String(localized: "Claude is answering \(question.card.title)"), label: label)
    }

    /// An answer left waiting when the app last quit, sent after a new undo window (D-108). This
    /// comes right after sign-in, so it first waits for the permission asked for then; otherwise
    /// the notification, the user's chance to undo outside the inbox, would be dropped.
    func postResumedAnswer(questionID: String, label: String) async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        postWaitingAnswer(questionID: questionID, title: String(localized: "Sending an answer from before komado quit"), label: label)
    }

    private func postWaitingAnswer(questionID: String, title: String, label: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = String(localized: "\(label). It is sent in \(AnswerQueue.undoWindow.components.seconds) seconds.")
        content.categoryIdentifier = Self.waitingAnswerCategory
        // Unique per answer, so taking an earlier one down never removes a newer one's Undo.
        let id = "waiting-answer-\(questionID)-\(UUID().uuidString)"
        add(content, id: id, opening: questionID, in: .toYou)
        Task {
            try? await Task.sleep(for: AnswerQueue.undoWindow)
            center.removeDeliveredNotifications(withIdentifiers: [id])
        }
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

    /// Opens the consult session's settings.
    var openConsultSession: (@MainActor () -> Void)?

    /// A day before the consult session's /loop ends, and when it stops (spec 8.5).
    func postConsultSession(_ notice: ConsultSessionWatch.Notice) {
        let content = UNMutableNotificationContent()
        switch notice {
        case .expiresSoon:
            content.title = String(localized: "The consult session stops within a day")
            content.body = String(localized: "Reopen it to keep watching your questions.")
        case .stopped:
            content.title = String(localized: "The consult session has stopped")
            content.body = String(localized: "Questions sent to you are not being checked. Reopen it.")
        }
        content.userInfo = ["consultSession": true]
        center.add(UNNotificationRequest(identifier: "consult-session-\(notice.rawValue)", content: content, trigger: nil))
    }

    /// Posts at once; opening it shows the question in the inbox.
    private func add(_ content: UNMutableNotificationContent, id: String, opening questionID: String, in section: Inbox.Section) {
        content.userInfo = ["questionID": questionID, "fromYou": section == .fromYou]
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
        if info["consultSession"] as? Bool == true {
            await openConsultSession?()
            return
        }
        guard let id = info["questionID"] as? String else { return }
        if response.actionIdentifier == Self.undoAction {
            await undoAnswer?(id)
            return
        }
        await open(id, info["fromYou"] as? Bool == true ? .fromYou : .toYou)
    }
}
