// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// What komado_status tells Claude about the questions it sent (spec 8.1): their state, and the
/// answers and clarification requests others wrote, each wrapped as data (spec 5).
public enum StatusReport {
    public static func render(_ question: Question, decision: Decision?, replies: [Components.Schemas.Reply]) -> String {
        let to = ServerText.handle(question.recipient?.handle ?? question.card.to)
        var lines = ["\(ServerText.id(question.id)) [\(ServerText.word(question.state.rawValue))] \(ServerText.line(question.card.title)) (to \(to))"]
        for reply in replies {
            lines.append(KomadoMessage.wrap(reply.body, kind: .reply, from: ServerText.handle(reply.author.handle)))
        }
        if let decision {
            // A deleted account leaves the decision without its decider (D-060).
            let from = ServerText.handle(decision.decidedBy?.handle, missing: "(deleted account)")
            lines.append(KomadoMessage.wrap(answerText(decision), kind: .answer, from: from, via: ServerText.word(decision.via.rawValue)))
        }
        return lines.joined(separator: "\n")
    }

    /// Told after a clarification request handed to the asking session, outside the wrapped text.
    public static func clarificationNote(_ questionID: String) -> String {
        "The question waits for a supplement. Agree with the engineer on what to add, then write it"
            + " with komado_reply on \(ServerText.id(questionID))."
    }

    /// How many of a session's questions komado_status reports at once.
    public static let limit = 20

    /// The user's own questions: from this session if it is known, newest first, at most `limit`.
    public static func ownQuestions(_ questions: [Question], me: String, session: String?, limit: Int? = limit) -> [Question] {
        let own = questions
            .filter { $0.asker.userId == me && (session == nil || $0.sessionId == session) }
            .sorted { $0.createdAt > $1.createdAt }
        return limit.map { Array(own.prefix($0)) } ?? own
    }

    /// The decision in one line, "Title → B Label", for a prior decision on a resent card.
    public static func summaryLine(_ decision: Decision) -> String {
        answerText(decision).components(separatedBy: "\n")[0]
    }

    /// "Title → B Label" for a choice, "Title → Done" for a task, then the note on its own line.
    static func answerText(_ decision: Decision) -> String {
        let card = decision.card
        var outcome: String?
        if let optionID = decision.optionId, let options = card.options,
            let index = options.firstIndex(where: { $0.id == optionID })
        {
            outcome = "\(OptionKeys.letter(at: index)) \(options[index].label)"
        } else if decision.done == true {
            outcome = "Done"
        }
        var text = outcome.map { "\(card.title) → \($0)" } ?? card.title
        if let note = decision.note { text += "\nNote: \(note)" }
        return text
    }
}
