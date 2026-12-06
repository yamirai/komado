// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import Testing

@Test func asksTheSessionThatAskedToActAsTheAsker() throws {
    try AskerSession.check(questionSession: "s1", caller: "s1")
    #expect(throws: AskerSession.otherSession) { try AskerSession.check(questionSession: "s1", caller: "s2") }
    // A question sent from the app, or a caller without a session, is left to the user.
    #expect(throws: AskerSession.otherSession) { try AskerSession.check(questionSession: nil, caller: "s1") }
    #expect(throws: AskerSession.otherSession) { try AskerSession.check(questionSession: "s1", caller: nil) }
    #expect(throws: AskerSession.otherSession) { try AskerSession.check(questionSession: nil, caller: nil) }
}
