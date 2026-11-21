// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// What the decision bar sends for one card (spec 7.2): a chosen option for `choice`, "done" for
/// `task`, and a written answer for `open`. A note may go with any of them.
public struct AnswerDraft: Codable, Equatable, Sendable {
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
        via: Components.Schemas.AnswerRoute = .app
    ) {
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        switch card.kind {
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
        }
        self.questionID = questionID
        self.version = version
        self.note = note.isEmpty ? nil : note
        self.via = via
    }

    private enum CodingKeys: String, CodingKey {
        case questionID, version, optionID, done, note, via
    }

    /// Answers saved before the route was recorded were all decided in the app.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        questionID = try container.decode(String.self, forKey: .questionID)
        version = try container.decode(Int.self, forKey: .version)
        optionID = try container.decodeIfPresent(String.self, forKey: .optionID)
        done = try container.decodeIfPresent(Bool.self, forKey: .done)
        note = try container.decodeIfPresent(String.self, forKey: .note)
        via = try container.decodeIfPresent(Components.Schemas.AnswerRoute.self, forKey: .via) ?? .app
    }

    var request: Components.Schemas.AnswerRequest {
        .init(version: Int32(version), optionId: optionID, done: done, note: note, via: via)
    }

    /// The decision button's label: "Decide on A: label", "Done" or "Answer".
    public static func buttonLabel(card: Components.Schemas.QuestionCard, optionID: String?) -> String {
        switch card.kind {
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
        }
    }
}
