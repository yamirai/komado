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
    #expect(card.kind.known == .choice)
    #expect(card.options?.count == 2)
    #expect(card.urgency.known == .blocking)
}

// A later version of v1 may add values; an app that does not know them still reads the card (D-129).
@Test func readsACardWithValuesAddedInALaterVersion() throws {
    let json = """
    {
      "kind": "poll",
      "thread": { "title": "Save button" },
      "title": "Where should the save button go?",
      "summary": "Two layouts are possible.",
      "explainer": { "id": "ast_01J0000000000000000000000A", "kind": "pdf" },
      "evidence": [{
        "title": "Mock-up",
        "body": "Both layouts",
        "image": {
          "id": "ast_01J0000000000000000000000B", "kind": "image", "mediaType": "image/avif",
          "size": 1, "sha256": "\(String(repeating: "a", count: 64))"
        }
      }],
      "links": [{ "url": "https://example.com/board", "kind": "miro", "title": "Board" }],
      "to": "@tanaka",
      "urgency": "someday"
    }
    """
    let card = try JSONDecoder().decode(Components.Schemas.QuestionCard.self, from: Data(json.utf8))
    #expect(card.kind.known == nil)
    #expect(card.kind.rawValue == "poll")
    #expect(card.urgency.known == nil)
    #expect(card.links?.first?.kind.rawValue == "miro")
    #expect(card.explainer?.value1 == nil && card.explainer?.value2 == nil)
    #expect(card.explainer?.value3?.kind == "pdf")
    #expect(card.evidence?.first?.image?.value1?.mediaType.rawValue == "image/avif")
}

@Test func aKnownValueEqualsTheDecodedOne() throws {
    let decoded = try JSONDecoder().decode(Components.Schemas.QuestionState.self, from: Data(#""decided""#.utf8))
    #expect(decoded == .init(.decided))
}

@Test func readsAnErrorWithACodeAddedInALaterVersion() throws {
    let json = #"{"type":"about:blank","title":"Slow down","status":429,"code":"too_many_threads"}"#
    let problem = try JSONDecoder().decode(Components.Schemas.Problem.self, from: Data(json.utf8))
    #expect(problem.code.known == nil && problem.code.rawValue == "too_many_threads")
    #expect(problem.status == 429)
}
