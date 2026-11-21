// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

@Test func asksOnceAboutBlockingQuestionsLeftForFourHours() {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    var blocking = question("q1", from: "me", to: "sato", urgency: .blocking, at: 0)
    blocking.updatedAt = start
    var soon = question("q2", from: "me", to: "sato", urgency: .soon, at: 0)
    soon.updatedAt = start
    var decided = question("q3", from: "me", to: "sato", urgency: .blocking, state: .decided, at: 0)
    decided.updatedAt = start
    var theirs = question("q4", from: "sato", to: "me", urgency: .blocking, at: 0)
    theirs.updatedAt = start
    let all = [blocking, soon, decided, theirs]
    let neglected = NeglectedQuestions(announced: DefaultsIDSet("neglected", server: exampleServer, userID: "me", defaults: freshDefaults()))
    #expect(neglected.due(all, me: "me", now: start + 3 * 3600).isEmpty)
    #expect(neglected.due(all, me: "me", now: start + 4 * 3600).map(\.id) == ["q1"])
    #expect(neglected.due(all, me: "me", now: start + 5 * 3600).isEmpty)
    #expect(NeglectedQuestions.isNeglected(blocking, me: "me", now: start + 5 * 3600))
}
