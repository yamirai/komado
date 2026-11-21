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

    /// Whether an item is in place, read from the files; MCP registration lives in Claude Code's own
    /// configuration, so the caller says whether it registered it.
    public func isOn(_ item: IntegrationItem, mcpRegistered: Bool) -> Bool {
        switch item {
        case .mcp: mcpRegistered
        case .skill: (try? String(contentsOf: skillFile, encoding: .utf8)) == KomadoSkill.text
        case .guidance: ClaudeGuidance.isAdded(in: (try? String(contentsOf: guidanceFile, encoding: .utf8)) ?? "")
        case .hooks: isInstalled(in: try? Data(contentsOf: settingsFile))
        }
    }

    /// Where an item is written and what goes there, shown before turning it on or off.
    public func preview(_ item: IntegrationItem, turningOn: Bool) -> (place: String, content: String) {
        switch item {
        case .mcp:
            let arguments = turningOn ? mcpArguments : mcpRemoveArguments
            return ("Claude Code's user configuration", (["claude"] + arguments).joined(separator: " "))
        case .skill:
            return (skillFile.path, turningOn ? KomadoSkill.text : "The file is deleted.")
        case .guidance:
            return (guidanceFile.path, turningOn ? ClaudeGuidance.block : "The block between the komado markers is taken out.")
        case .hooks:
            return (settingsFile.path, turningOn ? hookEntryText : "komado's entries under Stop and UserPromptSubmit are taken out.")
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
            }
        case .guidance:
            try ClaudeGuidance.write(adding: on, in: claudeDirectory)
        case .hooks:
            if on { try writeSettings() } else { try removeHooks() }
        }
    }

    /// Takes komado's hook entries out of the settings, keeping everything else.
    public func removeHooks() throws {
        guard FileManager.default.fileExists(atPath: target.path) else { return }
        guard let current = try? Data(contentsOf: target) else {
            throw Failure(message: String(localized: "\(settingsFile.path) could not be read, so it was left as it is."))
        }
        let mode = (try? FileManager.default.attributesOfItem(atPath: target.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0o600
        try Self.write(try removing(from: current), to: target, mode: mode & 0o644)
    }

    public func unregisterMCP(run: (_ arguments: [String]) throws -> (status: Int32, output: String)) throws {
        let result = try run(mcpRemoveArguments)
        guard result.status == 0 else {
            throw Failure(message: String(localized: "claude mcp remove did not finish (\(result.output))."))
        }
    }
}
