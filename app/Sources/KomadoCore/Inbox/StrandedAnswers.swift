// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Answers that have waited too long for their Claude Code session to take them (spec 8.4). A
/// running session's hooks take an answer within minutes, so one still waiting is likely for a
/// closed session: the user is told once, and the answer arrives when they resume it.
public struct StrandedAnswers: Sendable {
    public static let patience: TimeInterval = 5 * 60
    /// Answers already announced, kept across launches so each is announced once.
    let announced: any IDSet

    public init(announced: any IDSet) {
        self.announced = announced
    }

    /// The questions that could be stranded: the user's own, decided, from a session, not announced.
    public func candidates(_ questions: [Question], me: String) -> [Question] {
        let done = announced.ids()
        return questions.filter {
            $0.asker.userId == me && $0.state.known == .decided && $0.sessionId != nil && !done.contains($0.id)
        }
    }

    /// The candidates waiting past the patience, recorded as announced.
    public func due(_ questions: [Question], me: String, decidedAt: (String) -> Date?, now: Date) -> [Question] {
        let due = candidates(questions, me: me).filter { question in
            guard let decided = decidedAt(question.id) else { return false }
            return now.timeIntervalSince(decided) >= Self.patience
        }
        announced.insert(due.map(\.id))
        return due
    }

    /// The notification for one stranded answer: what was decided and how to resume its session.
    public static func message(for question: Question) -> (title: String, body: String) {
        (
            String(localized: "An answer is waiting for its Claude Code session"),
            String(localized: "“\(question.card.title)” was decided. Resume the session with claude --resume \(question.sessionId ?? "") to hand it over.")
        )
    }
}
