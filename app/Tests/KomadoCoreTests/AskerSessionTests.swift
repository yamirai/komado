// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import Testing

@Test func asksTheSessionThatAskedToActAsTheAsker() throws {
    for action in [AskerSession.Action.cancel, .reply] {
        try AskerSession.check(action, asker: "me", questionSession: "s1", me: "me", caller: "s1")
        #expect(throws: AskerSession.otherSession) {
            try AskerSession.check(action, asker: "me", questionSession: "s1", me: "me", caller: "s2")
        }
        // A question sent from the app, or a caller without a session, is left to the user.
        #expect(throws: AskerSession.otherSession) {
            try AskerSession.check(action, asker: "me", questionSession: nil, me: "me", caller: "s1")
        }
        #expect(throws: AskerSession.otherSession) {
            try AskerSession.check(action, asker: "me", questionSession: "s1", me: "me", caller: nil)
        }
        #expect(throws: AskerSession.otherSession) {
            try AskerSession.check(action, asker: "me", questionSession: nil, me: "me", caller: nil)
        }
    }
}

@Test func leavesQuestionsSentToTheUserOpenToEverySession() throws {
    // A clarification request on a question someone else asked needs no session.
    try AskerSession.check(.reply, asker: "them", questionSession: "s1", me: "me", caller: "s2")
    try AskerSession.check(.reply, asker: "them", questionSession: nil, me: "me", caller: nil)
    // Cancelling someone else's question is refused as not the user's, before any session check.
    #expect(throws: BridgeError.notYours) {
        try AskerSession.check(.cancel, asker: "them", questionSession: "s1", me: "me", caller: "s1")
    }
}
