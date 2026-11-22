// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

private let marketplace = "/Applications/Komado.app/Contents/Resources/ClaudePlugins"

/// A stand-in for ~/.claude; tests never touch the real one.
private func integration() -> ClaudeIntegration {
    ClaudeIntegration(
        claudeDirectory: FileManager.default.temporaryDirectory.appending(path: "komado-claude-\(UUID().uuidString)"),
        marketplacePath: marketplace
    )
}

private func listed(enabled: Bool = true, folder: String = marketplace + "/plugins/komado") -> String {
    #"[{"id":"other@market","enabled":true},{"id":"komado@komado","enabled":\#(enabled),"readFromFolder":"\#(folder)"}]"#
}

/// Records each `claude` call and answers `plugin list` with `list`.
private final class FakeClaude: @unchecked Sendable {
    var calls: [[String]] = []
    var list: String
    var status: Int32 = 0

    init(list: String) { self.list = list }

    func run(_ arguments: [String]) -> (status: Int32, output: String) {
        calls.append(arguments)
        return arguments == ClaudeIntegration.listArguments ? (0, list) : (status, "done")
    }
}

@Test func installsThePluginFromThisCopyOfTheApp() throws {
    let claude = integration()
    let fake = FakeClaude(list: listed())
    try claude.installPlugin(run: fake.run)
    #expect(fake.calls == [
        ["plugin", "marketplace", "remove", "komado"],
        ["plugin", "marketplace", "add", "--scope", "user", marketplace],
        ["plugin", "install", "--scope", "user", "komado@komado"],
        ["plugin", "list", "--json"],
    ])
    // Claude Code exiting with an error, or not listing the plugin afterwards, is a failure.
    fake.status = 1
    #expect(throws: ClaudeIntegration.Failure.self) { try claude.installPlugin(run: fake.run) }
    let unlisted = FakeClaude(list: "[]")
    #expect(throws: ClaudeIntegration.Failure.self) { try claude.installPlugin(run: unlisted.run) }
}

@Test func removesThePluginAndItsMarketplace() throws {
    let claude = integration()
    let fake = FakeClaude(list: "[]")
    // A part already removed by hand makes its command fail; only what is still listed counts.
    fake.status = 1
    try claude.uninstallPlugin(run: fake.run)
    #expect(fake.calls == [
        ["plugin", "uninstall", "--scope", "user", "komado@komado"],
        ["plugin", "marketplace", "remove", "komado"],
        ["plugin", "list", "--json"],
    ])
    #expect(throws: ClaudeIntegration.Failure.self) { try claude.uninstallPlugin(run: FakeClaude(list: listed()).run) }
}

@Test func readsThePluginFromClaudeCodesList() {
    let claude = integration()
    #expect(claude.pluginState(inList: listed()) == .installed)
    #expect(claude.pluginState(inList: "Checking plugins…\n" + listed()) == .installed)
    #expect(claude.pluginState(inList: listed(enabled: false)) == .disabled)
    #expect(claude.pluginState(inList: listed(folder: "/Users/me/Downloads/Komado.app/Contents/Resources/ClaudePlugins/plugins/komado")) == .elsewhere)
    #expect(claude.pluginState(inList: #"[{"id":"other@market"}]"#) == .absent)
    #expect(claude.pluginState(inList: "not json") == nil)
}

@Test func turnsTheGuidanceOnAndOffAndShowsThePluginCommands() throws {
    let claude = integration()
    #expect(!claude.isOn(.guidance, pluginInstalled: false))
    try claude.setGuidance(on: true)
    #expect(claude.isOn(.guidance, pluginInstalled: false))
    try claude.setGuidance(on: false)
    #expect(!claude.isOn(.guidance, pluginInstalled: false))
    #expect(claude.isOn(.plugin, pluginInstalled: true))
    #expect(claude.preview(.plugin, turningOn: true).content.hasPrefix(
        "claude plugin marketplace add --scope user \(marketplace)\nclaude plugin install --scope user komado@komado"
    ))
    #expect(claude.preview(.plugin, turningOn: false).content
        == "claude plugin uninstall --scope user komado@komado\nclaude plugin marketplace remove komado")
    #expect(ClaudeIntegration.display([["plugin", "marketplace", "add", "/Applications/My komado.app"]])
        == "claude plugin marketplace add '/Applications/My komado.app'")
}

@Test func reportsWhatBrokeInTheIntegration() throws {
    let claude = integration()
    func problems(_ wanted: Set<IntegrationItem>, _ state: ClaudeIntegration.PluginState?, version: String? = "2.1.330 (Claude Code)", hooksNotRunning: Bool = false) -> [IntegrationHealth.Problem] {
        IntegrationHealth.problems(
            wanted: wanted, states: claude.states(pluginInstalled: state == .installed), pluginState: state,
            integration: claude, claudeVersionOutput: version, hooksNotRunning: hooksNotRunning
        )
    }
    #expect(problems([.plugin, .guidance], .absent, version: "2.0.9 (Claude Code)") == [.missing(.plugin), .missing(.guidance), .claudeTooOld("2.0.9")])
    #expect(problems([.plugin], .disabled) == [.pluginDisabled])
    #expect(problems([.plugin], .elsewhere) == [.pluginElsewhere])
    #expect(problems([.plugin], .installed, hooksNotRunning: true) == [.hooksNotRunning])
    #expect(problems([.plugin], nil, version: nil) == [.claudeNotFound])
    #expect(problems([.plugin], .installed).isEmpty)
    #expect(problems([], nil, version: nil).isEmpty)
    // Guidance written by an earlier komado is still on, and reported as needing an update.
    try FileManager.default.createDirectory(at: claude.claudeDirectory, withIntermediateDirectories: true)
    try Data("<!-- komado:begin -->\nold\n<!-- komado:end -->\n".utf8).write(to: claude.claudeDirectory.appending(path: "CLAUDE.md"))
    #expect(problems([.guidance], nil) == [.outdated(.guidance)])
}

@Test func findsClaudeCodeInItsUsualPlaces() throws {
    let home = FileManager.default.temporaryDirectory.appending(path: "komado-home-\(UUID().uuidString)")
    let bin = home.appending(path: ".local/bin")
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    let claude = bin.appending(path: "claude")
    FileManager.default.createFile(atPath: claude.path, contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
    #expect(ClaudeIntegration.claudeExecutable(home: home) == claude)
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
