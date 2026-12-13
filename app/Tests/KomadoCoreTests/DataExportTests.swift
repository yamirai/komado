// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore
import Testing

@Test func exportsTheQuestionsTheUserIsAPartyToWithTheirDecisions() async throws {
    let store = MemoryLocalStore()
    await store.remember(question("q2", from: "me", to: "sato", state: .init(.open), version: 1, at: 20))
    await store.remember(question("q1", from: "sato", to: "me", state: .init(.open), version: 1, at: 10))
    await store.remember(question("q3", from: "sato", to: "suzuki", state: .init(.open), version: 1, at: 30))
    let export = await DataExport.make(
        from: store, server: URL(string: "https://komado.example.com")!, me: "me", now: Date(timeIntervalSince1970: 0)
    )
    #expect(export.questions.map(\.question.id) == ["q1", "q2"])
    let json = try JSONSerialization.jsonObject(with: export.encoded()) as? [String: Any]
    #expect(json?["format"] as? String == "komado-export/1")
    #expect(json?["userId"] as? String == "me")
    #expect((json?["questions"] as? [[String: Any]])?.first?["question"] != nil)
}

/// A store holding one decided question with a reply.
private actor DecidedStore: LocalStore {
    let asked = question("q1", from: "sato", to: "me", state: .init(.decided), version: 2, at: 10)
    func cursor() -> String? { nil }
    func apply(_ events: [Components.Schemas.V1_SyncEvent], cursor: String) {}
    func questions() -> [Question] { [asked] }
    func decision(for questionID: String) -> Decision? {
        questionID == "q1"
            ? Decision(id: "dcs_1", questionId: "q1", card: asked.card, note: "Go", via: .init(.app), decidedBy: person("me"), decidedAt: Date(timeIntervalSince1970: 1.5))
            : nil
    }
    func decisions() -> [Decision] { [decision(for: "q1")].compactMap { $0 } }
    func remember(_ question: Question) {}
    func remember(_ decision: Decision) {}
    func connections() -> [Connection] { [] }
    func replaceConnections(_ connections: [Connection]) {}
    func forgetSynced() {}
    func replies(for questionID: String) -> [Components.Schemas.Reply] {
        [.init(id: "rpl_1", questionId: questionID, kind: .init(.clarification), author: person("me"), body: "Which screen?", createdAt: Date(timeIntervalSince1970: 1))]
    }
}

@Test func exportsEachQuestionWithItsRepliesAndDecision() async throws {
    let export = await DataExport.make(from: DecidedStore(), server: URL(string: "https://komado.example.com")!, me: "me", now: Date(timeIntervalSince1970: 0))
    let json = try JSONSerialization.jsonObject(with: export.encoded()) as? [String: Any]
    let entry = try #require((json?["questions"] as? [[String: Any]])?.first)
    #expect((entry["replies"] as? [[String: Any]])?.first?["body"] as? String == "Which screen?")
    let decision = try #require(entry["decision"] as? [String: Any])
    #expect(decision["note"] as? String == "Go")
    // Times keep their milliseconds.
    #expect(decision["decidedAt"] as? String == "1970-01-01T00:00:01.500Z")
}
