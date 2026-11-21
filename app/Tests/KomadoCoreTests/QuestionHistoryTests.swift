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
