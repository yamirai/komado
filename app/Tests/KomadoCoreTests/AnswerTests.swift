// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore
import Testing

private let choice = Components.Schemas.QuestionCard(
    kind: .choice,
    thread: .init(title: "T"),
    title: "Q",
    summary: "s",
    options: [.init(id: "db", label: "SQLite", tradeoff: "t"), .init(id: "files", label: "Files", tradeoff: "t")],
    to: "@x",
    urgency: .soon
)

@Test func composesTheAnswerForEachKind() throws {
    let decided = try #require(AnswerSubmission(questionID: "q", version: 3, card: choice, optionID: "files", note: "  later  "))
    #expect(decided.optionID == "files")
    #expect(decided.note == "later")
    #expect(AnswerSubmission(questionID: "q", version: 3, card: choice, optionID: nil, note: "") == nil)
    #expect(AnswerSubmission(questionID: "q", version: 3, card: choice, optionID: "other", note: "") == nil)

    let task = card(title: "Do it")
    var taskCard = task
    taskCard.kind = .task
    #expect(AnswerSubmission(questionID: "q", version: 1, card: taskCard, optionID: nil, note: "")?.done == true)

    #expect(AnswerSubmission(questionID: "q", version: 1, card: card(), optionID: nil, note: " ") == nil)
    #expect(AnswerSubmission(questionID: "q", version: 1, card: card(), optionID: nil, note: "Use Postgres")?.note == "Use Postgres")

    #expect(AnswerSubmission.buttonLabel(card: choice, optionID: "files") == "Decide on B: Files")
    #expect(AnswerSubmission.buttonLabel(card: taskCard, optionID: nil) == "Done")
    #expect(AnswerSubmission.buttonLabel(card: card(), optionID: nil) == "Answer")
}

private let decision = #"{"id":"dcs_1","questionId":"q","card":{"kind":"open","thread":{"title":"T"},"title":"Q","summary":"s","to":"@x","urgency":"soon"},"via":"app","decidedAt":"2026-11-21T00:00:00Z"}"#

private func answer(via: Components.Schemas.AnswerRoute = .app) -> AnswerSubmission {
    AnswerSubmission(questionID: "q", version: 2, card: card(), optionID: nil, note: "Go", via: via)!
}

@Test func sendsAtOnceWithTheVersion() async throws {
    let transport = MockTransport { _, _ in (200, decision) }
    let outcome = await AnswerSender.send(answer(), session: signedInSession(transport))
    guard case .decided(let decided) = outcome else { Issue.record("not decided"); return }
    #expect(decided.id == "dcs_1")
    let sent = try #require(transport.sent.first?.body)
    let body = try #require(JSONSerialization.jsonObject(with: sent) as? [String: Any])
    #expect(body["version"] as? Int == 2)
    #expect(body["via"] as? String == "app")
    #expect(body["note"] as? String == "Go")
}

@Test func recordsThatClaudeSentTheAnswer() async throws {
    let transport = MockTransport { _, _ in (200, decision) }
    _ = await AnswerSender.send(answer(via: .claudeSession), session: signedInSession(transport))
    let sent = try #require(transport.sent.first?.body)
    let body = try #require(JSONSerialization.jsonObject(with: sent) as? [String: Any])
    #expect(body["via"] as? String == "claude_session")
}

@Test func reportsWhatTheServerDidNotTakeWithoutTryingAgain() async throws {
    let cases: [(Int, String, AnswerRefusal)] = [
        (409, #"{"type":"about:blank","title":"x","status":409,"code":"already_decided","detail":"@sato has already decided"}"#, .alreadyDecided(by: "@sato")),
        (400, problem(400, "invalid_json"), .other),
        (500, problem(500, "internal"), .notSent),
    ]
    for (status, body, refusal) in cases {
        let calls = Locked(0)
        let transport = MockTransport { _, _ in
            calls.withLock { $0 += 1 }
            return (status, body)
        }
        #expect(await AnswerSender.send(answer(), session: signedInSession(transport)) == .refused(refusal))
        #expect(calls.value == 1)
    }
}

@Test func explainsWhyAnAnswerWasRefused() {
    let first = AnswerRefusal(code: "already_decided", detail: "@sato has already decided")
    #expect(first == .alreadyDecided(by: "@sato"))
    #expect(first.message == "@sato has already decided this question.")
    #expect(AnswerRefusal(code: "already_decided", detail: "Already decided") == .alreadyDecided(by: nil))
    #expect(AnswerRefusal(code: "version_conflict", detail: nil) == .changed)
    #expect(AnswerRefusal(code: "cancelled", detail: nil) == .cancelled)
    #expect(AnswerRefusal(code: nil, detail: nil) == .other)
    #expect(AnswerRefusal.notSent.message == "Your answer could not be sent. Check the connection and decide again.")
}
