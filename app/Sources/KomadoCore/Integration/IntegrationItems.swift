// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The parts of the Claude Code integration the user turns on and off one by one (spec 7.7, D-092).
public enum IntegrationItem: String, CaseIterable, Sendable {
    case plugin, guidance

    public var title: String {
        switch self {
        case .plugin: String(localized: "komado plugin")
        case .guidance: String(localized: "Guidance in CLAUDE.md")
        }
    }
}

extension ClaudeIntegration {
    var guidanceFile: URL { claudeDirectory.appending(path: "CLAUDE.md") }

    /// Whether an item is in place. The plugin lives in Claude Code's own configuration, so the
    /// caller says whether Claude Code lists it; the guidance is read from the file, even if an
    /// earlier komado wrote it.
    public func isOn(_ item: IntegrationItem, pluginInstalled: Bool) -> Bool {
        switch item {
        case .plugin: pluginInstalled
        case .guidance: ClaudeGuidance.isPresent(in: read(guidanceFile) ?? "")
        }
    }

    public func states(pluginInstalled: Bool) -> [IntegrationItem: Bool] {
        Dictionary(uniqueKeysWithValues: IntegrationItem.allCases.map { ($0, isOn($0, pluginInstalled: pluginInstalled)) })
    }

    /// Whether the guidance in place is what this komado writes; the plugin is read from the app
    /// itself, so it is always this komado's.
    public func isCurrent(_ item: IntegrationItem) -> Bool {
        switch item {
        case .plugin: true
        case .guidance: ClaudeGuidance.isAdded(in: read(guidanceFile) ?? "")
        }
    }

    private func read(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    /// Where an item is written and what goes there, shown before turning it on or off.
    public func preview(_ item: IntegrationItem, turningOn: Bool) -> (place: String, content: String) {
        switch item {
        case .plugin:
            let commands = Self.display(turningOn ? installCommands : uninstallCommands)
            guard turningOn else { return (String(localized: "Claude Code's user configuration"), commands) }
            return (
                String(localized: "Claude Code's user configuration"),
                commands + "\n\n" + String(localized: "The plugin holds the komado skill, the MCP server and the hooks. Claude Code reads it from \(pluginPath).")
            )
        case .guidance:
            return (
                guidanceFile.path,
                turningOn ? ClaudeGuidance.block : String(localized: "The block between the komado markers is taken out.")
            )
        }
    }

    /// Turns the guidance on or off; the plugin is installed with `installPlugin` and `uninstallPlugin`.
    public func setGuidance(on: Bool) throws {
        try ClaudeGuidance.write(adding: on, in: claudeDirectory)
    }
}
