// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The user's blocking questions nobody has acted on for four hours (spec 4): questions are never
/// cancelled on their own, so the asker is asked whether to change the recipient, once each.
public struct NeglectedQuestions: Sendable {
    public static let patience: TimeInterval = 4 * 60 * 60
    /// Questions already asked about, kept across launches.
    let announced: any IDSet

    public init(announced: any IDSet) {
        self.announced = announced
    }

    /// Whether this question has waited too long, whether or not it was announced.
    public static func isNeglected(_ question: Question, me: String, now: Date) -> Bool {
        question.asker.userId == me
            && question.card.urgency == .blocking
            && QuestionHistory.isWaiting(question)
            // One whose recipient is gone is shown as such instead.
            && !QuestionHistory.hasInvalidRecipient(question)
            && now.timeIntervalSince(question.updatedAt) >= patience
    }

    /// At most this many are announced at once, so a first sync on a new Mac is not a burst; the
    /// rest still show in their panel.
    static let burst = 3

    /// The neglected questions not announced yet, recorded as announced; nothing while away, when
    /// komado stays quiet (spec 7.1).
    public func due(_ questions: [Question], me: String, away: Bool, now: Date) -> [Question] {
        guard !away else { return [] }
        let neglected = questions.filter { Self.isNeglected($0, me: me, now: now) }
        guard !neglected.isEmpty else { return [] }
        let done = announced.ids()
        // The rest wait for the next rounds, a few at a time.
        let due = Array(neglected.filter { !done.contains($0.id) }.sorted { $0.updatedAt > $1.updatedAt }.prefix(Self.burst))
        announced.insert(due.map(\.id))
        return due
    }

    public static func message(for question: Question) -> (title: String, body: String) {
        (
            String(localized: "No answer for four hours"),
            String(localized: "“\(question.card.title)” is blocking your work. Change the recipient?")
        )
    }
}
