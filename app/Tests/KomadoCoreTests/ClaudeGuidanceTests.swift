// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

@Test func addsTheGuidanceBetweenMarkersAndUpdatesItInPlace() {
    let mine = "# My rules\n\nUse tabs.\n"
    let added = ClaudeGuidance.adding(to: mine)
    #expect(added == "# My rules\n\nUse tabs.\n\n" + ClaudeGuidance.block + "\n")
    #expect(ClaudeGuidance.isAdded(in: added))
    #expect(ClaudeGuidance.adding(to: added) == added)
    let old = "# My rules\n\n<!-- komado:begin -->\nold text\n<!-- komado:end -->\n\nMore of mine.\n"
    #expect(ClaudeGuidance.adding(to: old) == "# My rules\n\n" + ClaudeGuidance.block + "\n\nMore of mine.\n")
    #expect(ClaudeGuidance.adding(to: "") == ClaudeGuidance.block + "\n")
}

@Test func takesOutOnlyTheMarkedBlock() {
    let mine = "# My rules\n\nUse tabs.\n"
    #expect(ClaudeGuidance.removing(from: ClaudeGuidance.adding(to: mine)) == mine)
    #expect(ClaudeGuidance.removing(from: mine) == mine)
}

@Test func writesTheGuidanceIntoAClaudeDirectory() throws {
    let claude = FileManager.default.temporaryDirectory.appending(path: "komado-claudemd-\(UUID().uuidString)")
    try ClaudeGuidance.write(adding: true, in: claude)
    let file = claude.appending(path: "CLAUDE.md")
    #expect(ClaudeGuidance.isAdded(in: try String(contentsOf: file, encoding: .utf8)))
    try ClaudeGuidance.write(adding: false, in: claude)
    #expect(try String(contentsOf: file, encoding: .utf8).isEmpty)
}
