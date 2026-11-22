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
    let decided = try #require(AnswerDraft(questionID: "q", version: 3, card: choice, optionID: "files", note: "  later  "))
    #expect(decided.optionID == "files")
    #expect(decided.note == "later")
    #expect(AnswerDraft(questionID: "q", version: 3, card: choice, optionID: nil, note: "") == nil)
    #expect(AnswerDraft(questionID: "q", version: 3, card: choice, optionID: "other", note: "") == nil)

    let task = card(title: "Do it")
    var taskCard = task
    taskCard.kind = .task
    #expect(AnswerDraft(questionID: "q", version: 1, card: taskCard, optionID: nil, note: "")?.done == true)

    #expect(AnswerDraft(questionID: "q", version: 1, card: card(), optionID: nil, note: " ") == nil)
    #expect(AnswerDraft(questionID: "q", version: 1, card: card(), optionID: nil, note: "Use Postgres")?.note == "Use Postgres")

    #expect(AnswerDraft.buttonLabel(card: choice, optionID: "files") == "Decide on B: Files")
    #expect(AnswerDraft.buttonLabel(card: taskCard, optionID: nil) == "Done")
    #expect(AnswerDraft.buttonLabel(card: card(), optionID: nil) == "Answer")
}

private let decision = #"{"id":"dcs_1","questionId":"q","card":{"kind":"open","thread":{"title":"T"},"title":"Q","summary":"s","to":"@x","urgency":"soon"},"via":"app","decidedAt":"2026-11-21T00:00:00Z"}"#

private func draft() -> AnswerDraft {
    AnswerDraft(questionID: "q", version: 2, card: card(), optionID: nil, note: "Go")!
}

@Test func sendsAfterTheUndoWindowWithTheVersion() async throws {
    let transport = MockTransport { _, _ in (200, decision) }
    let outcomes = Locked<[AnswerQueue.Outcome]>([])
    let waits = Locked<[Duration]>([])
    let queue = AnswerQueue(
        session: signedInSession(transport),
        store: MemoryWaitingAnswerStore(),
        sleep: { duration in waits.withLock { $0.append(duration) } },
        onOutcome: { _, outcome in outcomes.withLock { $0.append(outcome) } }
    )
    await queue.submit(draft())
    try await waitFor { !outcomes.value.isEmpty }
    #expect(waits.value == [.seconds(10)])
    guard case .decided(let decided) = try #require(outcomes.value.first) else { Issue.record("not decided"); return }
    #expect(decided.id == "dcs_1")
    let sent = try #require(transport.sent.first?.body)
    let body = try #require(JSONSerialization.jsonObject(with: sent) as? [String: Any])
    #expect(body["version"] as? Int == 2)
    #expect(body["via"] as? String == "app")
    #expect(body["note"] as? String == "Go")
}

@Test func undoKeepsTheAnswerFromTheServer() async throws {
    let transport = MockTransport { _, _ in (200, decision) }
    let queue = AnswerQueue(
        session: signedInSession(transport),
        store: MemoryWaitingAnswerStore(),
        sleep: { try await Task.sleep(for: $0) },
        onOutcome: { _, _ in }
    )
    await queue.submit(draft())
    #expect(await queue.undo("q"))
    #expect(await queue.pendingIDs.isEmpty)
    try await Task.sleep(for: .milliseconds(50))
    #expect(transport.sent.isEmpty)
    #expect(await !queue.undo("q"))
}

@Test func retriesWhenTheServerFailsAndReportsRefusals() async throws {
    let calls = Locked(0)
    let transport = MockTransport { _, _ in
        let n = calls.withLock { $0 += 1; return $0 }
        return n == 1 ? (500, problem(500, "internal")) : (409, #"{"type":"about:blank","title":"x","status":409,"code":"already_decided","detail":"@sato has already decided"}"#)
    }
    let outcomes = Locked<[AnswerQueue.Outcome]>([])
    let queue = AnswerQueue(
        session: signedInSession(transport),
        store: MemoryWaitingAnswerStore(),
        sleep: { _ in },
        onOutcome: { _, outcome in outcomes.withLock { $0.append(outcome) } }
    )
    await queue.submit(draft())
    try await waitFor { !outcomes.value.isEmpty }
    #expect(calls.value == 2)
    #expect(outcomes.value == [.refused(.alreadyDecided(by: "@sato"))])
}

@Test func keepsWaitingAnswersAndSendsThemAfterARestart() async throws {
    let store = MemoryWaitingAnswerStore()
    let offline = MockTransport { _, _ in (200, decision) }
    let first = AnswerQueue(
        session: signedInSession(offline),
        store: store,
        sleep: { try await Task.sleep(for: $0) },
        onOutcome: { _, _ in }
    )
    await first.submit(draft())
    #expect(try store.load() == [draft()])
    // The app quits during the undo window: the first queue is still waiting, nothing was sent.
    #expect(offline.sent.isEmpty)

    let transport = MockTransport { _, _ in (200, decision) }
    let outcomes = Locked(0)
    let waits = Locked<[Duration]>([])
    let next = AnswerQueue(
        session: signedInSession(transport),
        store: store,
        sleep: { duration in waits.withLock { $0.append(duration) } },
        onOutcome: { _, _ in outcomes.withLock { $0 += 1 } }
    )
    #expect(await next.resume() == [draft()])
    try await waitFor { outcomes.value == 1 }
    // It waited out a new undo window first, since the user may not have seen the first one.
    #expect(waits.value.first == AnswerQueue.undoWindow)
    #expect(transport.sent.count == 1)
    #expect(try store.load().isEmpty)
}

@Test func anAnswerLeftByAnEarlierRunCanStillBeUndone() async throws {
    let store = MemoryWaitingAnswerStore()
    try store.save([draft()])
    let transport = MockTransport { _, _ in (200, decision) }
    let queue = AnswerQueue(
        session: signedInSession(transport),
        store: store,
        sleep: { try await Task.sleep(for: $0) },
        onOutcome: { _, _ in }
    )
    await queue.resume()
    #expect(await queue.undo("q"))
    #expect(try store.load().isEmpty)
    #expect(transport.sent.isEmpty)
}

@Test func undoForgetsTheSavedAnswer() async throws {
    let store = MemoryWaitingAnswerStore()
    let queue = AnswerQueue(
        session: signedInSession(MockTransport { _, _ in (200, decision) }),
        store: store,
        sleep: { try await Task.sleep(for: $0) },
        onOutcome: { _, _ in }
    )
    await queue.submit(draft())
    await queue.undo("q")
    #expect(try store.load().isEmpty)
}

@Test func explainsWhyAnAnswerWasRefused() {
    let first = AnswerRefusal(code: "already_decided", detail: "@sato has already decided")
    #expect(first == .alreadyDecided(by: "@sato"))
    #expect(first.message == "@sato has already decided this question.")
    #expect(AnswerRefusal(code: "already_decided", detail: "Already decided") == .alreadyDecided(by: nil))
    #expect(AnswerRefusal(code: "version_conflict", detail: nil) == .changed)
    #expect(AnswerRefusal(code: "cancelled", detail: nil) == .cancelled)
    #expect(AnswerRefusal(code: "forwarded", detail: nil) == .forwarded)
    #expect(AnswerRefusal(code: nil, detail: nil) == .other)
}

@Test func keepsAnswersWhenStoppedAndDropsThemWhenCancelled() async throws {
    let store = MemoryWaitingAnswerStore()
    let transport = MockTransport { _, _ in (200, decision) }
    let queue = AnswerQueue(session: signedInSession(transport), store: store, sleep: { try await Task.sleep(for: $0) }, onOutcome: { _, _ in })
    #expect(await queue.submit(draft()))
    await queue.stop()
    #expect(try store.load() == [draft()])
    await queue.cancelAll()
    #expect(try store.load().isEmpty)
}

@Test func reportsARequestTheServerCannotAcceptInsteadOfRetrying() async throws {
    let calls = Locked(0)
    let transport = MockTransport { _, _ in
        calls.withLock { $0 += 1 }
        return (400, problem(400, "invalid_json"))
    }
    let outcomes = Locked<[AnswerQueue.Outcome]>([])
    let queue = AnswerQueue(
        session: signedInSession(transport),
        store: MemoryWaitingAnswerStore(),
        sleep: { _ in },
        onOutcome: { _, outcome in outcomes.withLock { $0.append(outcome) } }
    )
    await queue.submit(draft())
    try await waitFor { !outcomes.value.isEmpty }
    #expect(calls.value == 1)
    #expect(outcomes.value == [.refused(.other)])
}

@Test func recordsThatClaudeSentTheAnswerAndReadsOlderSavedOnesAsFromTheApp() throws {
    let sent = try #require(AnswerDraft(questionID: "q", version: 3, card: choice, optionID: "files", note: "", via: .claudeSession))
    let decoded = try JSONDecoder().decode(AnswerDraft.self, from: JSONEncoder().encode(sent))
    #expect(decoded.via == .claudeSession)
    let older = Data(#"{"questionID":"q","version":3,"optionID":"files"}"#.utf8)
    #expect(try JSONDecoder().decode(AnswerDraft.self, from: older).via == .app)
}

@Test func keepsOneClaudeDraftPerQuestion() throws {
    let drafts = ClaudeDrafts(store: MemoryWaitingAnswerStore())
    let first = try #require(AnswerDraft(questionID: "q", version: 3, card: choice, optionID: "files", note: "", via: .claudeDraft))
    let second = try #require(AnswerDraft(questionID: "q", version: 3, card: choice, optionID: "files", note: "why", via: .claudeDraft))
    try drafts.save(first)
    try drafts.save(second)
    #expect(drafts.all() == [second])
    #expect(drafts.draft(for: "q")?.note == "why")
    try drafts.removeAll { $0.version != 4 }
    #expect(drafts.all().isEmpty)
}
