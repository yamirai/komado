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
            && [.open, .clarifying].contains(question.state)
            && now.timeIntervalSince(question.updatedAt) >= patience
    }

    /// The neglected questions not announced yet, recorded as announced.
    public func due(_ questions: [Question], me: String, now: Date) -> [Question] {
        let done = announced.ids()
        let due = questions.filter { Self.isNeglected($0, me: me, now: now) && !done.contains($0.id) }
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
