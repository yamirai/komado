// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import Testing

@Test func decodesAQuestionCardFromTheContract() throws {
    let json = """
    {
      "kind": "choice",
      "thread": { "title": "Save button" },
      "title": "Where should the save button go?",
      "summary": "Two layouts are possible.",
      "options": [
        { "id": "A", "label": "Full width at the bottom", "tradeoff": "Easy to reach", "recommended": true },
        { "id": "B", "label": "Top right", "tradeoff": "Matches other screens" }
      ],
      "to": "@tanaka",
      "urgency": "blocking"
    }
    """
    let card = try JSONDecoder().decode(Components.Schemas.QuestionCard.self, from: Data(json.utf8))
    #expect(card.kind == .choice)
    #expect(card.options?.count == 2)
    #expect(card.urgency == .blocking)
}
