// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore
import Testing

private func person(_ id: String) -> Components.Schemas.UserSummary {
    .init(userId: id, handle: "@\(id)", displayName: id, away: false)
}

private func question(
    _ id: String,
    from asker: String = "usr_a",
    to recipient: String = "usr_me",
    urgency: Components.Schemas.Urgency = .soon,
    state: Components.Schemas.QuestionState = .open,
    at minute: Double
) -> Question {
    let at = Date(timeIntervalSince1970: 1_800_000_000 + minute * 60)
    return Question(
        id: id,
        threadId: "thr_1",
        card: .init(kind: .open, thread: .init(title: "Thread"), title: "Title \(id)", summary: "s", to: "@x", urgency: urgency),
        state: state,
        version: 1,
        asker: person(asker),
        recipient: person(recipient),
        forwardedFrom: [],
        createdAt: at,
        updatedAt: at
    )
}

@Test func putsBlockingFirstThenTheLongestWaiting() {
    let questions = [
        question("q1", at: 10),
        question("q2", urgency: .blocking, at: 20),
        question("q3", at: 5),
        question("q4", state: .decided, at: 1),
        question("q5", to: "usr_other", at: 0),
    ]
    #expect(Inbox.toYou(questions, me: "usr_me").map(\.id) == ["q2", "q3", "q1"])
}

@Test func putsClarificationRequestsFirstInFromYou() {
    let questions = [
        question("q1", from: "usr_me", to: "usr_b", at: 10),
        question("q2", from: "usr_me", to: "usr_b", state: .clarifying, at: 1),
        question("q3", from: "usr_me", to: "usr_b", at: 20),
        question("q4", at: 30),
    ]
    #expect(Inbox.fromYou(questions, me: "usr_me").map(\.id) == ["q2", "q3", "q1"])
}

@Test func searchesDecisionsByTitleOrThread() {
    func decision(_ id: String, title: String, thread: String, minute: Double) -> Decision {
        Decision(
            id: id,
            questionId: "q_\(id)",
            card: .init(kind: .open, thread: .init(title: thread), title: title, summary: "s", to: "@x", urgency: .soon),
            via: .app,
            decidedAt: Date(timeIntervalSince1970: 1_800_000_000 + minute * 60)
        )
    }
    let all = [
        decision("d1", title: "Database choice", thread: "Storage", minute: 1),
        decision("d2", title: "Logo", thread: "Branding", minute: 2),
        decision("d3", title: "Cache size", thread: "storage tuning", minute: 3),
    ]
    #expect(Inbox.decisions(all).map(\.id) == ["d3", "d2", "d1"])
    #expect(Inbox.decisions(all, matching: "storage").map(\.id) == ["d3", "d1"])
    #expect(Inbox.decisions(all, matching: "logo").map(\.id) == ["d2"])
}
