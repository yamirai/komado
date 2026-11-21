// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// Resending one of the user's questions to another recipient (spec 4, 7.2, D-078).
public enum Resend {
    /// The same card for the new recipient, in the same thread; a decision the original got becomes
    /// one line of the prior decisions.
    public static func card(from question: Question, decision: Decision?, to handle: String) -> Components.Schemas.QuestionCard {
        var card = question.card
        card.to = handle
        card.thread.id = question.threadId
        if let decision {
            let line = StatusReport.answerText(decision).split(separator: "\n").first.map(String.init) ?? card.title
            card.priorDecisions = (card.priorDecisions ?? []) + [line]
        }
        return card
    }
}
