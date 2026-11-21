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
    let old = Data(#"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"'/Users/me/Downloads/Komado.app/Contents/MacOS/komado-hook'"}]}]}}"#.utf8)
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
        return (0, "")
    }
    #expect(ran == [
        ["mcp", "remove", "--scope", "user", "komado"],
        ["mcp", "add", "--scope", "user", "komado", "--", "/Applications/Komado.app/Contents/MacOS/komado-mcp"],
    ])
    #expect(try Data(contentsOf: claude.backupFile) == original)
    #expect(claude.isInstalled(in: try Data(contentsOf: claude.settingsFile)))
    #expect(throws: ClaudeIntegration.Failure.self) { try claude.install { _ in (1, "already exists") } }
}

@Test func keepsTheSettingsPrivate() throws {
    let claude = try integration()
    try FileManager.default.createDirectory(at: claude.claudeDirectory, withIntermediateDirectories: true)
    try Data(#"{"env":{"API_KEY":"x"}}"#.utf8).write(to: claude.settingsFile)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: claude.settingsFile.path)
    try claude.install { _ in (0, "") }
    let mode = { (url: URL) in (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue }
    #expect(try mode(claude.settingsFile) == 0o600)
    #expect(try mode(claude.backupFile) == 0o600)

    let fresh = try integration()
    try fresh.install { _ in (0, "") }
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

@Test func keepsTheFirstBackupAndALinkedFile() throws {
    let claude = try integration()
    let dotfiles = FileManager.default.temporaryDirectory.appending(path: "komado-dotfiles-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dotfiles, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: claude.claudeDirectory, withIntermediateDirectories: true)
    let real = dotfiles.appending(path: "settings.json")
    let original = Data(#"{"model":"opus"}"#.utf8)
    try original.write(to: real)
    try FileManager.default.createSymbolicLink(at: claude.settingsFile, withDestinationURL: real)
    try claude.writeSettings()
    try claude.writeSettings()
    #expect(try Data(contentsOf: claude.backupFile) == original)
    #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: claude.settingsFile.path)) == real.path)
    #expect(claude.isInstalled(in: try Data(contentsOf: real)))
}

@Test func leavesAFileItCannotReadAlone() throws {
    let claude = try integration()
    try FileManager.default.createDirectory(at: claude.settingsFile, withIntermediateDirectories: true)
    #expect(throws: ClaudeIntegration.Failure.self) { try claude.writeSettings() }
}

@Test func takesKomadoOutOfSharedEntriesOnly() throws {
    let claude = try integration()
    let shared = Data(#"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"},{"type":"command","command":"'/old/Komado.app/Contents/MacOS/komado-hook'"}]},{"hooks":[{"type":"command","command":"/opt/tools/komado-hook-logger.sh"}]}]}}"#.utf8)
    let stop = try #require(((try json(claude.installing(into: shared)))["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]])
    #expect(stop.count == 3)
    #expect((stop[0]["hooks"] as? [Any])?.count == 1)
    #expect(((stop[1]["hooks"] as? [[String: Any]])?.first?["command"] as? String) == "/opt/tools/komado-hook-logger.sh")
}

@Test func quotesTheHookPathForTheShell() throws {
    let claude = ClaudeIntegration(
        claudeDirectory: FileManager.default.temporaryDirectory,
        hookPath: "/Users/me/Komado(1).app/Contents/MacOS/komado-hook",
        mcpPath: "/x"
    )
    #expect(claude.hookEntry["hooks"]?.arrayValue?.first?["command"]?.stringValue == "'/Users/me/Komado(1).app/Contents/MacOS/komado-hook'")
}

@Test func refusesHooksOfAnUnexpectedShape() throws {
    let claude = try integration()
    #expect(throws: ClaudeIntegration.Failure.self) { try claude.installing(into: Data(#"{"hooks":["x"]}"#.utf8)) }
    #expect(throws: ClaudeIntegration.Failure.self) { try claude.installing(into: Data(#"{"hooks":{"Stop":"x"}}"#.utf8)) }
}

@Test func turnsEachItemOnAndOffAndReportsIt() throws {
    let claude = try integration()
    try FileManager.default.createDirectory(at: claude.claudeDirectory, withIntermediateDirectories: true)
    try Data(#"{"model":"opus"}"#.utf8).write(to: claude.settingsFile)
    for item in [IntegrationItem.skill, .guidance, .hooks] {
        #expect(!claude.isOn(item, mcpRegistered: false))
        try claude.set(item, on: true)
        #expect(claude.isOn(item, mcpRegistered: false), "\(item)")
        try claude.set(item, on: false)
        #expect(!claude.isOn(item, mcpRegistered: false), "\(item)")
    }
    #expect(try json(Data(contentsOf: claude.settingsFile))["model"] as? String == "opus")
    #expect(claude.isOn(.mcp, mcpRegistered: true))
    #expect(claude.preview(.mcp, turningOn: false).content == "claude mcp remove --scope user komado")
    #expect(claude.preview(.skill, turningOn: true).content == KomadoSkill.text)
}

@Test func reportsWhatBrokeInTheIntegration() throws {
    let claude = try integration()
    try FileManager.default.createDirectory(at: claude.claudeDirectory, withIntermediateDirectories: true)
    // Hooks from a copy of the app that has since moved.
    try Data(#"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"'/Users/me/Downloads/Komado.app/Contents/MacOS/komado-hook'"}]}]}}"#.utf8)
        .write(to: claude.settingsFile)
    func problems(_ wanted: Set<IntegrationItem>, version: String?) -> [IntegrationHealth.Problem] {
        IntegrationHealth.problems(
            wanted: wanted, states: claude.states(mcpRegistered: false), integration: claude, claudeVersionOutput: version
        )
    }
    #expect(problems([.hooks, .skill], version: "1.0.9 (Claude Code)") == [.missing(.skill), .hooksPointElsewhere, .claudeTooOld("1.0.9")])
    #expect(problems([.skill], version: nil).contains(.claudeNotFound))
    try claude.set(.skill, on: true)
    #expect(problems([.skill], version: "2.1.280 (Claude Code)").isEmpty)
    #expect(problems([], version: nil).isEmpty)
    // A skill written by an earlier komado is still on, and reported as needing an update.
    try Data("---\nname: komado\ndescription: old\n---\n".utf8).write(to: claude.claudeDirectory.appending(path: "skills/komado/SKILL.md"))
    #expect(problems([.skill], version: "2.1.280 (Claude Code)") == [.outdated(.skill)])
    try claude.set(.skill, on: false)
    #expect(!FileManager.default.fileExists(atPath: claude.claudeDirectory.appending(path: "skills/komado").path))
}

@Test func findsClaudeThroughTheLoginShell() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "komado-shell-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    // A login shell whose startup prints a greeting before the answer.
    let shell = folder.appending(path: "shell")
    try Data("#!/bin/sh\necho 'Welcome back'\necho /bin/ls\n".utf8).write(to: shell)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: shell.path)
    #expect(ClaudeIntegration.findClaude(shell: shell.path)?.path == "/bin/ls")
    let silent = folder.appending(path: "silent")
    try Data("#!/bin/sh\necho 'claude not found'\nexit 1\n".utf8).write(to: silent)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: silent.path)
    #expect(ClaudeIntegration.findClaude(shell: silent.path) == nil)
}

@Test func noticesHooksThatAreInPlaceButNeverRun() throws {
    let defaults = try #require(UserDefaults(suiteName: "komado-signals-\(UUID().uuidString)"))
    let installed = Date(timeIntervalSince1970: 1_000_000)
    IntegrationSignals.recordHooks(on: true, at: installed, in: defaults)
    #expect(!IntegrationSignals.hooksNotRunning(in: defaults))
    // A session opened before the hooks uses komado's tools: not yet a sign.
    IntegrationSignals.recordCall(method: "ask", at: installed + 3600, in: defaults)
    #expect(!IntegrationSignals.hooksNotRunning(in: defaults))
    // A day later the tools are still used and no hook has run.
    IntegrationSignals.recordCall(method: "ask", at: installed + 25 * 3600, in: defaults)
    #expect(IntegrationSignals.hooksNotRunning(in: defaults))
    IntegrationSignals.recordCall(method: "undelivered", at: installed + 26 * 3600, in: defaults)
    #expect(!IntegrationSignals.hooksNotRunning(in: defaults))
    // Turned on again: the hooks have to show they run once more.
    IntegrationSignals.recordHooks(on: true, at: installed + 7200, in: defaults)
    IntegrationSignals.recordCall(method: "status", at: installed + 7200 + 60, in: defaults)
    #expect(!IntegrationSignals.hooksNotRunning(in: defaults))
}
