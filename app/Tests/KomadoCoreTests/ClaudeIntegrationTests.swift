// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

/// A stand-in for ~/.claude; tests never touch the real one.
private func integration() throws -> ClaudeIntegration {
    let directory = FileManager.default.temporaryDirectory.appending(path: "komado-claude-\(UUID().uuidString)")
    return ClaudeIntegration(
        claudeDirectory: directory,
        hookPath: "/Applications/Komado.app/Contents/MacOS/komado-hook",
        mcpPath: "/Applications/Komado.app/Contents/MacOS/komado-mcp"
    )
}

private func json(_ data: Data) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

@Test func addsTheHooksAndKeepsEverythingElse() throws {
    let claude = try integration()
    let current = Data(#"{"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}],"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"check"}]}]}}"#.utf8)
    let updated = try claude.installing(into: current)
    let settings = try json(updated)
    #expect(settings["model"] as? String == "opus")
    let hooks = try #require(settings["hooks"] as? [String: Any])
    #expect((hooks["PreToolUse"] as? [Any])?.count == 1)
    #expect((hooks["Stop"] as? [Any])?.count == 2)
    #expect((hooks["UserPromptSubmit"] as? [Any])?.count == 1)
    #expect(claude.isInstalled(in: updated))
    #expect(!claude.isInstalled(in: current))
    // Installing again replaces komado's entries instead of adding more.
    #expect(((try json(claude.installing(into: updated))["hooks"] as? [String: Any])?["Stop"] as? [Any])?.count == 2)
}

@Test func replacesEntriesFromAnEarlierAppLocation() throws {
    let claude = try integration()
    let old = Data(#"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"/Users/me/Downloads/Komado.app/Contents/MacOS/komado-hook"}]}]}}"#.utf8)
    let stop = try #require((try json(claude.installing(into: old))["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]])
    #expect(stop.count == 1)
}

@Test func undoesTheInstall() throws {
    let claude = try integration()
    let current = Data(#"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}]}}"#.utf8)
    let removed = try json(claude.removing(from: claude.installing(into: current)))
    let hooks = try #require(removed["hooks"] as? [String: Any])
    #expect(hooks.keys.sorted() == ["Stop"])
    #expect(try json(claude.removing(from: claude.installing(into: nil))).isEmpty)
}

@Test func refusesToRewriteAFileThatIsNotJSON() throws {
    let claude = try integration()
    #expect(throws: ClaudeIntegration.Failure.self) { try claude.installing(into: Data("{ not json".utf8)) }
}

@Test func writesWithABackupAndRegistersTheMCPServer() throws {
    let claude = try integration()
    try FileManager.default.createDirectory(at: claude.claudeDirectory, withIntermediateDirectories: true)
    let original = Data(#"{"model":"opus"}"#.utf8)
    try original.write(to: claude.settingsFile)
    var ran: [[String]] = []
    try claude.install { arguments in
        ran.append(arguments)
        return 0
    }
    #expect(ran == [["mcp", "add", "--scope", "user", "komado", "--", "/Applications/Komado.app/Contents/MacOS/komado-mcp"]])
    #expect(try Data(contentsOf: claude.backupFile) == original)
    #expect(claude.isInstalled(in: try Data(contentsOf: claude.settingsFile)))
    #expect(throws: ClaudeIntegration.Failure.self) { try claude.install { _ in 1 } }
}

@Test func keepsTheSettingsPrivate() throws {
    let claude = try integration()
    try FileManager.default.createDirectory(at: claude.claudeDirectory, withIntermediateDirectories: true)
    try Data(#"{"env":{"API_KEY":"x"}}"#.utf8).write(to: claude.settingsFile)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: claude.settingsFile.path)
    try claude.install { _ in 0 }
    let mode = { (url: URL) in (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue }
    #expect(try mode(claude.settingsFile) == 0o600)
    #expect(try mode(claude.backupFile) == 0o600)

    let fresh = try integration()
    try fresh.install { _ in 0 }
    #expect(try mode(fresh.settingsFile) == 0o600)
}

@Test func findsClaudeCodeInItsUsualPlaces() throws {
    let home = FileManager.default.temporaryDirectory.appending(path: "komado-home-\(UUID().uuidString)")
    let bin = home.appending(path: ".local/bin")
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    let claude = bin.appending(path: "claude")
    FileManager.default.createFile(atPath: claude.path, contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
    #expect(ClaudeIntegration.claudeExecutable(home: home) == claude)
}

@Test func showsTheEntryAsItIsWritten() throws {
    let claude = try integration()
    let written = try JSONSerialization.jsonObject(with: claude.installing(into: nil)) as? [String: Any]
    let stop = ((written?["hooks"] as? [String: Any])?["Stop"] as? [Any])?.first
    let shown = try JSONSerialization.jsonObject(with: Data(claude.hookEntryText.utf8))
    #expect(NSDictionary(dictionary: shown as? [String: Any] ?? [:]).isEqual(stop as? [String: Any] ?? [:]))
}
