// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore
import Testing

private func at(_ minute: Double) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + minute * 60) }

private func myQuestion(state: Components.Schemas.QuestionState) -> Question {
    var mine = question("q", from: "me", to: "sato", state: state, version: 4, at: 0)
    mine.updatedAt = at(9)
    return mine
}

@Test func listsWhatHappenedInOrder() {
    let detail = Components.Schemas.QuestionDetail(
        question: myQuestion(state: .delivered),
        thread: .init(id: "thr_1", title: "Thread"),
        replies: [
            .init(id: "rpl_2", questionId: "q", kind: .supplement, author: person("me"), body: "More context", createdAt: at(3)),
            .init(id: "rpl_1", questionId: "q", kind: .clarification, author: person("sato"), body: "Which DB?", createdAt: at(2)),
        ],
        decision: .init(id: "dcs_1", questionId: "q", card: card(), via: .app, decidedBy: person("sato"), decidedAt: at(5))
    )
    let steps = QuestionHistory.entries(of: detail).map(\.step)
    #expect(steps == [.sent, .clarification("Which DB?"), .supplement("More context"), .decided, .delivered])
    #expect(QuestionHistory.entries(of: detail).last?.at == at(9))
}

@Test func cancelsOnlyUndecidedQuestionsWithTheirVersion() async throws {
    #expect(QuestionHistory.canCancel(myQuestion(state: .open)))
    #expect(QuestionHistory.canCancel(myQuestion(state: .clarifying)))
    #expect(!QuestionHistory.canCancel(myQuestion(state: .decided)))

    let transport = MockTransport { _, _ in
        (409, #"{"type":"about:blank","title":"x","status":409,"code":"already_decided","detail":"@sato has already decided"}"#)
    }
    let service = QuestionsService(client: signedInSession(transport).client)
    await #expect(throws: QuestionsService.Failure.refused(.alreadyDecided(by: "@sato"))) {
        try await service.cancel(myQuestion(state: .open))
    }
    let sent = try #require(transport.sent.first?.body)
    let body = try #require(JSONSerialization.jsonObject(with: sent) as? [String: Any])
    #expect(body["version"] as? Int == 4)
}

@Test func keepsTheOrderOfEntriesAtTheSameTime() {
    var question = myQuestion(state: .decided)
    question.updatedAt = at(0)
    let detail = Components.Schemas.QuestionDetail(
        question: question,
        thread: .init(id: "thr_1", title: "Thread"),
        replies: [],
        decision: .init(id: "dcs_1", questionId: "q", card: card(), via: .app, decidedAt: at(0))
    )
    #expect(QuestionHistory.entries(of: detail).map(\.step) == [.sent, .decided])
}

@Test func sendsAReplyWithTheQuestionsVersion() async throws {
    let transport = MockTransport { _, _ in
        (201, #"{"id":"rep_1","questionId":"q","kind":"clarification","author":{"userId":"sato","handle":"@sato","displayName":"Sato","away":false},"body":"Which screen?","createdAt":"2026-11-21T00:00:00Z"}"#)
    }
    let service = QuestionsService(client: signedInSession(transport).client)
    let reply = try await service.reply(to: myQuestion(state: .open), body: "  Which screen?  ")
    #expect(reply.kind == .clarification)
    let sent = try #require(transport.sent.first?.body)
    let body = try #require(JSONSerialization.jsonObject(with: sent) as? [String: Any])
    #expect(body["version"] as? Int == 4)
    #expect(body["body"] as? String == "Which screen?")

    let refused = MockTransport { _, _ in
        (409, #"{"type":"about:blank","title":"x","status":409,"code":"already_decided","detail":"@sato has already decided"}"#)
    }
    await #expect(throws: QuestionsService.Failure.refused(.alreadyDecided(by: "@sato"))) {
        _ = try await QuestionsService(client: signedInSession(refused).client).reply(to: myQuestion(state: .open), body: "x")
    }
}

@Test func forwardsWithTheVersionAndReportsWhoCannotTakeIt() async throws {
    var received = question("q", from: "asker", to: "me", version: 3, at: 0)
    received.state = .open
    let ok = MockTransport { _, _ in (200, #"{"id":"q","threadId":"thr_1","card":{"kind":"open","thread":{"title":"t"},"title":"Q","summary":"s","to":"@x","urgency":"soon"},"state":"open","version":4,"asker":{"userId":"asker","handle":"@asker","displayName":"A","away":false},"forwardedFrom":[],"createdAt":"2026-11-21T00:00:00Z","updatedAt":"2026-11-21T00:00:00Z"}"#) }
    try await QuestionsService(client: signedInSession(ok).client).forward(received, to: "@colleague")
    let sent = try #require(ok.sent.first?.body)
    let body = try #require(JSONSerialization.jsonObject(with: sent) as? [String: Any])
    #expect(body["version"] as? Int == 3)
    #expect(body["to"] as? String == "@colleague")

    let refused = MockTransport { _, _ in (422, problem(422, "recipient_not_connected")) }
    await #expect(throws: QuestionsService.Failure.recipientRefused) {
        try await QuestionsService(client: signedInSession(refused).client).forward(received, to: "@stranger")
    }
}

@Test func resendsTheCardInItsThreadWithTheEarlierDecision() {
    var original = question("q", from: "me", to: "sato", state: .decided, version: 2, at: 0)
    original.card.kind = .choice
    original.card.title = "Save button"
    original.card.options = [.init(id: "top", label: "Top", tradeoff: "t"), .init(id: "bottom", label: "Bottom", tradeoff: "t")]
    let decision = Decision(id: "d", questionId: "q", card: original.card, optionId: "bottom", note: "Keep it", via: .app, decidedAt: Date())
    let card = Resend.card(from: original, decision: decision, to: "@suzuki")
    #expect(card.to == "@suzuki")
    #expect(card.thread.id == "thr_1")
    #expect(card.priorDecisions == ["Save button → B Bottom"])
    #expect(Resend.card(from: original, decision: nil, to: "@suzuki").priorDecisions == nil)
}

@Test func resendCancelsAWaitingOriginalAndSaysSoIfSendingFails() async throws {
    let waiting = question("q", from: "me", to: "sato", state: .open, version: 2, at: 0)
    let calls = Locked<[String]>([])
    let transport = MockTransport { operation, _ in
        calls.withLock { $0.append(operation) }
        return operation == "Questions_cancel"
            ? (200, #"{"id":"q","threadId":"thr_1","card":{"kind":"open","thread":{"title":"t"},"title":"Q","summary":"s","to":"@sato","urgency":"soon"},"state":"cancelled","version":3,"asker":{"userId":"me","handle":"@me","displayName":"Me","away":false},"forwardedFrom":[],"createdAt":"2026-11-21T00:00:00Z","updatedAt":"2026-11-21T00:00:00Z"}"#)
            : (500, "")
    }
    await #expect(throws: QuestionsService.Failure.cancelledNotResent) {
        _ = try await QuestionsService(client: signedInSession(transport).client).resend(waiting, decision: nil, to: "@suzuki")
    }
    #expect(calls.value == ["Questions_cancel", "Questions_create"])
}

@Test func listsConnectedPeopleOtherThanThoseExcluded() {
    func connection(_ id: String, _ state: Components.Schemas.ConnectionState) -> Connection {
        .init(id: "con_\(id)", user: person(id), state: state, createdAt: Date())
    }
    let people = Inbox.connectedPeople(
        [connection("sato", .connected), connection("asker", .connected), connection("ito", .incoming), connection("abe", .connected)],
        excluding: ["asker"]
    )
    #expect(people.map(\.userId) == ["abe", "sato"])
}

@Test func flagsAWaitingQuestionWhoseRecipientIsGone() {
    var orphaned = myQuestion(state: .open)
    orphaned.recipient = nil
    #expect(QuestionHistory.hasInvalidRecipient(orphaned))
    orphaned.state = .decided
    #expect(!QuestionHistory.hasInvalidRecipient(orphaned))
    #expect(!QuestionHistory.hasInvalidRecipient(myQuestion(state: .open)))
}
