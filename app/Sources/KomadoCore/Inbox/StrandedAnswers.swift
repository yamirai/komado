// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Answers that have waited too long for their Claude Code session to take them (spec 8.4). A
/// running session's hooks take an answer within minutes, so one still waiting is likely for a
/// closed session: the user is told once, and the answer arrives when they resume it.
public struct StrandedAnswers: Sendable {
    public static let patience: TimeInterval = 5 * 60
    private var notified: Set<String> = []

    public init() {}

    /// The user's own decided, undelivered questions from a session, waiting past the patience,
    /// that have not been announced yet.
    public mutating func due(_ questions: [Question], me: String, decidedAt: (String) -> Date?, now: Date) -> [Question] {
        let due = questions.filter { question in
            guard question.asker.userId == me, question.state == .decided, question.sessionId != nil,
                !notified.contains(question.id), let decided = decidedAt(question.id)
            else { return false }
            return now.timeIntervalSince(decided) >= Self.patience
        }
        notified.formUnion(due.map(\.id))
        return due
    }
}
