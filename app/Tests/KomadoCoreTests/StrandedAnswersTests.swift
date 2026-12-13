// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

@Test func announcesAnAnswerItsSessionHasNotTakenOnce() {
    var fromSession = question("q1", from: "me", to: "sato", state: .init(.decided), at: 0)
    fromSession.sessionId = "s1"
    var fresh = question("q2", from: "me", to: "sato", state: .init(.decided), at: 0)
    fresh.sessionId = "s1"
    var delivered = question("q3", from: "me", to: "sato", state: .init(.delivered), at: 0)
    delivered.sessionId = "s1"
    let noSession = question("q4", from: "me", to: "sato", state: .init(.decided), at: 0)
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let decided: [String: Date] = ["q1": now - 600, "q2": now - 60, "q3": now - 600, "q4": now - 600]
    let defaults = freshDefaults()
    let stranded = StrandedAnswers(announced: DefaultsIDSet("strandedAnswers", server: exampleServer, userID: "me", defaults: defaults))
    let all = [fromSession, fresh, delivered, noSession]
    #expect(stranded.due(all, me: "me", decidedAt: { decided[$0] }, now: now).map(\.id) == ["q1"])
    #expect(stranded.due(all, me: "me", decidedAt: { decided[$0] }, now: now).isEmpty)
    #expect(stranded.due(all, me: "me", decidedAt: { decided[$0] }, now: now + 300).map(\.id) == ["q2"])
    // After a restart the answers already announced stay announced.
    let restarted = StrandedAnswers(announced: DefaultsIDSet("strandedAnswers", server: exampleServer, userID: "me", defaults: defaults))
    #expect(restarted.due(all, me: "me", decidedAt: { decided[$0] }, now: now + 300).isEmpty)
}
