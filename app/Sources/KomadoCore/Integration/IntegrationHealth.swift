// SPDX-License-Identifier: Apache-2.0
import Foundation

/// What is wrong with the Claude Code integration the user turned on (spec 7.7): a part that went
/// missing, a plugin turned off or installed from another copy of the app, hooks that never run,
/// or a Claude Code too old for komado.
public enum IntegrationHealth {
    /// The oldest Claude Code whose plugin commands komado uses are documented (`plugin install`
    /// with JSON output came in 2.1.268).
    public static let minimumClaudeVersion = [2, 1, 268]

    public enum Problem: Equatable, Sendable {
        case missing(IntegrationItem)
        /// In place but written by an earlier komado.
        case outdated(IntegrationItem)
        case pluginDisabled
        case pluginElsewhere
        /// In place, but Claude Code does not run them.
        case hooksNotRunning
        case claudeNotFound
        case claudeTooOld(String)
    }

    /// `pluginState` is nil when Claude Code could not be asked; the plugin is then not judged.
    public static func problems(
        wanted: Set<IntegrationItem>,
        states: [IntegrationItem: Bool],
        pluginState: ClaudeIntegration.PluginState?,
        integration: ClaudeIntegration,
        claudeVersionOutput: String?,
        hooksNotRunning: Bool = false
    ) -> [Problem] {
        var problems: [Problem] = []
        if wanted.contains(.plugin) {
            switch pluginState {
            case .installed?: if hooksNotRunning { problems.append(.hooksNotRunning) }
            case .disabled?: problems.append(.pluginDisabled)
            case .elsewhere?: problems.append(.pluginElsewhere)
            case .absent?: problems.append(.missing(.plugin))
            case nil: break
            }
        }
        if wanted.contains(.guidance) {
            if states[.guidance] != true {
                problems.append(.missing(.guidance))
            } else if !integration.isCurrent(.guidance) {
                problems.append(.outdated(.guidance))
            }
        }
        if !wanted.isEmpty {
            switch claudeVersionOutput.flatMap(version(in:)) {
            case nil: problems.append(.claudeNotFound)
            case let parsed? where parsed.lexicographicallyPrecedes(minimumClaudeVersion):
                problems.append(.claudeTooOld(parsed.map(String.init).joined(separator: ".")))
            default: break
            }
        }
        return problems
    }

    /// The version in `claude --version` output such as "2.1.280 (Claude Code)".
    static func version(in output: String) -> [Int]? {
        guard let match = output.firstMatch(of: /(\d+)\.(\d+)\.(\d+)/) else { return nil }
        return [Int(match.1), Int(match.2), Int(match.3)].compactMap { $0 }
    }

    public static func describe(_ problem: Problem) -> String {
        switch problem {
        case .missing(let item): String(localized: "\(item.title) was turned on but is no longer in place.")
        case .outdated(let item): String(localized: "\(item.title) is from an earlier komado. Turn it off and on again to update it.")
        case .pluginDisabled: String(localized: "The komado plugin is turned off in Claude Code. Turn it on with /plugin or turn it off and on again here.")
        case .pluginElsewhere: String(localized: "The komado plugin is installed from another copy of komado. Turn the plugin off and on again.")
        case .hooksNotRunning:
            String(localized: "Claude Code uses komado's tools but does not run its hooks, so answers do not reach sessions by themselves. Check whether Claude Code's managed settings turn hooks off.")
        case .claudeNotFound: String(localized: "Claude Code was not found.")
        case .claudeTooOld(let version): String(localized: "Claude Code \(version) is older than komado supports. Update Claude Code.")
        }
    }
}
