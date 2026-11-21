// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The parts of the Claude Code integration the user turns on and off one by one (spec 7.7).
public enum IntegrationItem: String, CaseIterable, Sendable {
    case mcp, skill, guidance, hooks

    public var title: String {
        switch self {
        case .mcp: String(localized: "MCP server")
        case .skill: String(localized: "komado skill")
        case .guidance: String(localized: "Guidance in CLAUDE.md")
        case .hooks: String(localized: "Hooks")
        }
    }
}

extension ClaudeIntegration {
    var skillFile: URL { claudeDirectory.appending(path: KomadoSkill.relativePath) }
    var guidanceFile: URL { claudeDirectory.appending(path: "CLAUDE.md") }

    /// Whether an item is in place, read from the files, even if an earlier komado wrote it; MCP
    /// registration lives in Claude Code's own configuration, so the caller says whether it is there.
    public func isOn(_ item: IntegrationItem, mcpRegistered: Bool) -> Bool {
        switch item {
        case .mcp: mcpRegistered
        case .skill: KomadoSkill.isKomadoSkill(read(skillFile) ?? "")
        case .guidance: ClaudeGuidance.isPresent(in: read(guidanceFile) ?? "")
        case .hooks: isInstalled(in: try? Data(contentsOf: settingsFile))
        }
    }

    public func states(mcpRegistered: Bool) -> [IntegrationItem: Bool] {
        Dictionary(uniqueKeysWithValues: IntegrationItem.allCases.map { ($0, isOn($0, mcpRegistered: mcpRegistered)) })
    }

    /// Whether an item in place is what this komado writes; hooks and MCP are checked by `isOn`.
    public func isCurrent(_ item: IntegrationItem) -> Bool {
        switch item {
        case .skill: read(skillFile) == KomadoSkill.text
        case .guidance: ClaudeGuidance.isAdded(in: read(guidanceFile) ?? "")
        case .mcp, .hooks: true
        }
    }

    private func read(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    /// Where an item is written and what goes there, shown before turning it on or off.
    public func preview(_ item: IntegrationItem, turningOn: Bool) -> (place: String, content: String) {
        switch item {
        case .mcp:
            let arguments = turningOn ? mcpArguments : mcpRemoveArguments
            return (String(localized: "Claude Code's user configuration"), (["claude"] + arguments).joined(separator: " "))
        case .skill:
            return (skillFile.path, turningOn ? KomadoSkill.text : String(localized: "The file is deleted."))
        case .guidance:
            return (
                guidanceFile.path,
                turningOn ? ClaudeGuidance.block : String(localized: "The block between the komado markers is taken out.")
            )
        case .hooks:
            return (
                settingsFile.path,
                turningOn ? hookEntryText : String(localized: "komado's entries under Stop and UserPromptSubmit are taken out.")
            )
        }
    }

    /// Turns a file-backed item on or off; MCP is registered with `registerMCP` and `unregisterMCP`.
    public func set(_ item: IntegrationItem, on: Bool) throws {
        switch item {
        case .mcp:
            return
        case .skill:
            if on {
                try KomadoSkill.write(into: claudeDirectory)
            } else if FileManager.default.fileExists(atPath: skillFile.path) {
                try FileManager.default.removeItem(at: skillFile)
                // The skill's folder goes too unless the user put something else in it.
                let folder = skillFile.deletingLastPathComponent()
                if (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.isEmpty == true {
                    try? FileManager.default.removeItem(at: folder)
                }
            }
        case .guidance:
            try ClaudeGuidance.write(adding: on, in: claudeDirectory)
        case .hooks:
            if on { try writeSettings() } else { try removeHooks() }
        }
    }

    /// Takes komado's hook entries out of the settings, keeping everything else.
    public func removeHooks() throws {
        guard let current = try Self.readExisting(target, shownAs: settingsFile) else { return }
        try Self.replace(target, with: try removing(from: current), newMode: 0o600)
    }

    /// Asks Claude Code whether komado's MCP server is registered.
    public var mcpGetArguments: [String] { ["mcp", "get", "komado"] }

    public func unregisterMCP(run: (_ arguments: [String]) throws -> (status: Int32, output: String)) throws {
        let result = try run(mcpRemoveArguments)
        // A server already removed, for example by hand, is what the user asked for.
        let absent = result.output.localizedCaseInsensitiveContains("not found")
            || result.output.localizedCaseInsensitiveContains("no mcp server")
        guard result.status == 0 || absent else {
            throw Failure(message: String(localized: "claude mcp remove did not finish (\(result.output))."))
        }
    }
}
