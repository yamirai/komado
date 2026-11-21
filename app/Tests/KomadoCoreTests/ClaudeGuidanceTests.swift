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
    // Blank lines the user wrote elsewhere stay as they are.
    let spaced = "# A\n\n\n\nB\n\n" + ClaudeGuidance.block + "\n\nC\n"
    #expect(ClaudeGuidance.removing(from: spaced) == "# A\n\n\n\nB\n\nC\n")
}

@Test func leavesAnUnreadableClaudeMdAsItIs() throws {
    let claude = FileManager.default.temporaryDirectory.appending(path: "komado-claudemd-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: claude, withIntermediateDirectories: true)
    let file = claude.appending(path: "CLAUDE.md")
    try Data([0xFF, 0xFE, 0x00]).write(to: file)
    #expect(throws: ClaudeIntegration.Failure.self) { try ClaudeGuidance.write(adding: true, in: claude) }
    #expect(try Data(contentsOf: file) == Data([0xFF, 0xFE, 0x00]))
}

@Test func writesTheGuidanceIntoAClaudeDirectory() throws {
    let claude = FileManager.default.temporaryDirectory.appending(path: "komado-claudemd-\(UUID().uuidString)")
    try ClaudeGuidance.write(adding: true, in: claude)
    let file = claude.appending(path: "CLAUDE.md")
    #expect(ClaudeGuidance.isAdded(in: try String(contentsOf: file, encoding: .utf8)))
    try ClaudeGuidance.write(adding: false, in: claude)
    #expect(try String(contentsOf: file, encoding: .utf8).isEmpty)
}
