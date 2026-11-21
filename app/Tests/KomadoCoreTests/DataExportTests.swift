// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore
import Testing

@Test func exportsTheQuestionsTheUserIsAPartyToWithTheirDecisions() async throws {
    let store = MemoryLocalStore()
    await store.remember(question("q2", from: "me", to: "sato", state: .open, version: 1, at: 20))
    await store.remember(question("q1", from: "sato", to: "me", state: .open, version: 1, at: 10))
    await store.remember(question("q3", from: "sato", to: "suzuki", state: .open, version: 1, at: 30))
    let export = await DataExport.make(
        from: store, server: URL(string: "https://komado.example.com")!, me: "me", now: Date(timeIntervalSince1970: 0)
    )
    #expect(export.questions.map(\.question.id) == ["q1", "q2"])
    let json = try JSONSerialization.jsonObject(with: export.encoded()) as? [String: Any]
    #expect(json?["format"] as? String == "komado-export/1")
    #expect(json?["userId"] as? String == "me")
    #expect((json?["questions"] as? [[String: Any]])?.first?["question"] != nil)
}
