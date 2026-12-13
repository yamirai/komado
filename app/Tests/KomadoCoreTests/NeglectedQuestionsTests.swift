// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

@Test func asksOnceAboutBlockingQuestionsLeftForFourHours() {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    var blocking = question("q1", from: "me", to: "sato", urgency: .init(.blocking), at: 0)
    blocking.updatedAt = start
    var soon = question("q2", from: "me", to: "sato", urgency: .init(.soon), at: 0)
    soon.updatedAt = start
    var decided = question("q3", from: "me", to: "sato", urgency: .init(.blocking), state: .init(.decided), at: 0)
    decided.updatedAt = start
    var theirs = question("q4", from: "sato", to: "me", urgency: .init(.blocking), at: 0)
    theirs.updatedAt = start
    let all = [blocking, soon, decided, theirs]
    let neglected = NeglectedQuestions(announced: DefaultsIDSet("neglected", server: exampleServer, userID: "me", defaults: freshDefaults()))
    #expect(neglected.due(all, me: "me", now: start + 3 * 3600).isEmpty)
    #expect(neglected.due(all, me: "me", now: start + 4 * 3600).map(\.id) == ["q1"])
    #expect(neglected.due(all, me: "me", now: start + 5 * 3600).isEmpty)
    #expect(NeglectedQuestions.isNeglected(blocking, me: "me", now: start + 5 * 3600))
}

@Test func coversClarifyingQuestionsKeepsAnnouncementsAndSkipsGoneRecipients() {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let later = start + 5 * 3600
    var clarifying = question("q1", from: "me", to: "sato", urgency: .init(.blocking), state: .init(.clarifying), at: 0)
    clarifying.updatedAt = start
    var orphaned = question("q2", from: "me", to: "sato", urgency: .init(.blocking), at: 0)
    orphaned.updatedAt = start
    orphaned.recipient = nil
    let defaults = freshDefaults()
    let store = { DefaultsIDSet("neglected", server: exampleServer, userID: "me", defaults: defaults) }
    #expect(NeglectedQuestions(announced: store()).due([clarifying, orphaned], me: "me", now: later).map(\.id) == ["q1"])
    // A new instance, as after a restart, does not announce it again.
    #expect(NeglectedQuestions(announced: store()).due([clarifying], me: "me", now: later).isEmpty)
}

@Test func announcesAFewAtOnce() {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let many = (1...6).map { index -> Question in
        var blocking = question("q\(index)", from: "me", to: "sato", urgency: .init(.blocking), at: 0)
        blocking.updatedAt = start
        return blocking
    }
    let neglected = NeglectedQuestions(announced: DefaultsIDSet("neglected", server: exampleServer, userID: "me", defaults: freshDefaults()))
    #expect(neglected.due(many, me: "me", now: start + 5 * 3600).count == 3)
    #expect(neglected.due(many, me: "me", now: start + 5 * 3600).count == 3)
    #expect(neglected.due(many, me: "me", now: start + 5 * 3600).isEmpty)
}
