// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

@Test func readsSessionsAndWhichCanBeOpened() throws {
    let output = Data(#"""
        [{"kind":"background","id":"bg_1","sessionId":"s1","name":"komado","cwd":"/tmp/k","state":"blocked","startedAt":1},
         {"kind":"interactive","pid":42,"sessionId":"s2","name":"work","cwd":"/tmp/w","status":"busy","startedAt":2},
         {"kind":"interactive","sessionId":"s3","status":"idle"},
         {"kind":"background","id":"bg_4","sessionId":"s4","state":"compacting"},
         {"kind":"background"}]
        """#.utf8)
    let sessions = try #require(ClaudeSession.parse(output))
    #expect(sessions.map(\.sessionID) == ["s1", "s2", "s3", "s4", nil])
    #expect(sessions.map(\.activity) == [.waitingForConfirmation, .working, .waitingForInput, .other("compacting"), .other("")])
    #expect(sessions.map(\.canOpen) == [true, false, false, true, false])
    #expect(sessions[0].attachID == "bg_1")
    #expect(ClaudeSession.parse(Data("Usage: claude agents".utf8)) == nil)
    // A question from a background session can open it; one from an interactive session cannot.
    #expect(ClaudeSession.openable(for: "s1", in: sessions)?.attachID == "bg_1")
    #expect(ClaudeSession.openable(for: "s2", in: sessions) == nil)
    #expect(ClaudeSession.openable(for: nil, in: sessions) == nil)
}
