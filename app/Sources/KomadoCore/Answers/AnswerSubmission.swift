// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// What the decision bar sends for one card (spec 7.2): a chosen option for `choice`, "done" for
/// `task`, and a written answer for `open`. A note may go with any of them.
public struct AnswerSubmission: Equatable, Sendable {
    public let questionID: String
    /// The question's version when it was decided; the server refuses the answer if it changed.
    public let version: Int
    public let optionID: String?
    public let done: Bool?
    public let note: String?
    /// Who decided it: the user in the app, or Claude in a session the user told to send it.
    public let via: Components.Schemas.AnswerRoute

    public init?(
        questionID: String,
        version: Int,
        card: Components.Schemas.QuestionCard,
        optionID: String?,
        note: String,
        via: Components.Schemas.AnswerRoute = .init(.app)
    ) {
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        switch card.kind.known {
        case .choice:
            guard let optionID, card.options?.contains(where: { $0.id == optionID }) == true else { return nil }
            self.optionID = optionID
            self.done = nil
        case .task:
            self.optionID = nil
            self.done = true
        case .open:
            guard !note.isEmpty else { return nil }
            self.optionID = nil
            self.done = nil
        case nil:
            // A kind added in a later version: this app cannot tell what an answer to it needs.
            return nil
        }
        self.questionID = questionID
        self.version = version
        self.note = note.isEmpty ? nil : note
        self.via = via
    }

    var request: Components.Schemas.AnswerRequest {
        .init(version: Int32(version), optionId: optionID, done: done, note: note, via: via)
    }

    /// The decision button's label: "Decide on A: label", "Done" or "Answer".
    /// What Claude is told once an answer is recorded. An option is named by its letter, never by its
    /// label, which the asker wrote and which reaches Claude only inside a komado-message.
    public static func recordedForClaude(card: Components.Schemas.QuestionCard, optionID: String?, questionID: String) -> String {
        let id = ServerText.id(questionID)
        switch card.kind.known {
        case .choice:
            guard let index = (card.options ?? []).firstIndex(where: { $0.id == optionID }) else { break }
            return "Recorded option \(OptionKeys.letter(at: index)) as the decision on \(id)."
        case .task:
            return "Recorded \(id) as done."
        case .open, nil:
            break
        }
        return "Recorded the answer on \(id)."
    }

    public static func buttonLabel(card: Components.Schemas.QuestionCard, optionID: String?) -> String {
        switch card.kind.known {
        case .choice:
            let options = card.options ?? []
            guard let index = options.firstIndex(where: { $0.id == optionID }) else {
                return String(localized: "Choose an option")
            }
            return String(localized: "Decide on \(OptionKeys.letter(at: index)): \(options[index].label)")
        case .task:
            return String(localized: "Done")
        case .open:
            return String(localized: "Answer")
        case nil:
            return String(localized: "Update komado to answer")
        }
    }
}
