// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore
import Testing

private let wire = #"{"id":"q1","threadId":"thr_1","card":{"kind":"open","thread":{"title":"t"},"title":"Q","summary":"s","to":"@sato","urgency":"soon"},"state":"%@","version":2,"asker":{"userId":"me","handle":"@me","displayName":"Me","away":false},"recipient":{"userId":"sato","handle":"@sato","displayName":"Sato","away":false},"forwardedFrom":[],"createdAt":"2026-11-21T00:00:00Z","updatedAt":"2026-11-21T00:00:00Z"}"#

private func wireQuestion(_ state: String) -> String { wire.replacingOccurrences(of: "%@", with: state) }

private func decided() -> Decision {
    Decision(
        id: "dcs_1", questionId: "q1", card: card(title: "Q"), note: "Go with SQLite", via: .app,
        decidedBy: person("sato"), decidedAt: Date(timeIntervalSince1970: 1_800_000_000)
    )
}

@Test func handsOverAnAnswerOnceTheServerRecordsIt() async throws {
    let transport = MockTransport { operation, _ in
        operation == "Questions_delivered" ? (200, wireQuestion("delivered")) : (500, "")
    }
    let deliveries = Deliveries(client: signedInSession(transport).client, delivered: DefaultsDeliveredReplies(server: exampleServer, userID: "me", defaults: freshDefaults()))
    let text = await deliveries.take(from: [question("q1", from: "me", to: "sato", state: .decided, at: 0)]) { _ in decided() }
    #expect(text.contains(#"<komado-message kind="answer" from="@sato""#))
    #expect(text.contains("Note: Go with SQLite"))
    #expect(transport.sent.map(\.operationID) == ["Questions_delivered"])
}

@Test func leavesAnAnswerAlreadyHandedOverElsewhere() async throws {
    let transport = MockTransport { _, _ in
        (409, #"{"type":"about:blank","title":"x","status":409,"code":"already_delivered"}"#)
    }
    let deliveries = Deliveries(client: signedInSession(transport).client, delivered: DefaultsDeliveredReplies(server: exampleServer, userID: "me", defaults: freshDefaults()))
    let text = await deliveries.take(from: [question("q1", from: "me", to: "sato", state: .decided, at: 0)]) { _ in decided() }
    #expect(text.isEmpty)
}

@Test func handsOverEachClarificationRequestOnce() async throws {
    let detail = #"{"question":\#(wireQuestion("clarifying")),"thread":{"id":"thr_1","title":"t"},"replies":[{"id":"rpl_1","questionId":"q1","kind":"clarification","author":{"userId":"sato","handle":"@sato","displayName":"Sato","away":false},"body":"Which screen?","createdAt":"2026-11-21T00:01:00Z"}]}"#
    let transport = MockTransport { _, _ in (200, detail) }
    let deliveries = Deliveries(client: signedInSession(transport).client, delivered: DefaultsDeliveredReplies(server: exampleServer, userID: "me", defaults: freshDefaults()))
    let waiting = [question("q1", from: "me", to: "sato", state: .clarifying, at: 0)]
    let first = await deliveries.take(from: waiting) { _ in nil }
    #expect(first.contains(#"<komado-message kind="reply" from="@sato""#))
    #expect(first.contains("Which screen?"))
    #expect(await deliveries.take(from: waiting) { _ in nil }.isEmpty)
}
