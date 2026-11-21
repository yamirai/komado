// SPDX-License-Identifier: Apache-2.0
import Foundation

/// What is wrong with the Claude Code integration the user turned on (spec 7.7): a part that went
/// missing, hooks left pointing at an old copy of the app, or a Claude Code too old for komado.
public enum IntegrationHealth {
    /// The oldest Claude Code with the Stop and UserPromptSubmit hooks and stdio MCP servers komado uses.
    public static let minimumClaudeVersion = [2, 0, 0]

    public enum Problem: Equatable, Sendable {
        case missing(IntegrationItem)
        /// In place but written by an earlier komado.
        case outdated(IntegrationItem)
        case hooksPointElsewhere
        /// In place, but Claude Code does not run them.
        case hooksNotRunning
        case claudeNotFound
        case claudeTooOld(String)
    }

    public static func problems(
        wanted: Set<IntegrationItem>,
        states: [IntegrationItem: Bool],
        integration: ClaudeIntegration,
        claudeVersionOutput: String?,
        hooksNotRunning: Bool = false
    ) -> [Problem] {
        var problems: [Problem] = []
        for item in IntegrationItem.allCases where wanted.contains(item) {
            if states[item] == true {
                if !integration.isCurrent(item) { problems.append(.outdated(item)) }
                if item == .hooks, hooksNotRunning { problems.append(.hooksNotRunning) }
            } else if item == .hooks, integration.hasKomadoHooks(in: try? Data(contentsOf: integration.settingsFile)) {
                // Hooks that are there but run another copy of komado need moving, not reinstalling.
                problems.append(.hooksPointElsewhere)
            } else {
                problems.append(.missing(item))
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
        case .hooksPointElsewhere: String(localized: "The hooks run komado from another location. Turn the hooks off and on again.")
        case .hooksNotRunning:
            String(localized: "Claude Code uses komado's tools but does not run its hooks, so answers do not reach sessions by themselves. Check whether Claude Code's managed settings turn hooks off.")
        case .claudeNotFound: String(localized: "Claude Code was not found.")
        case .claudeTooOld(let version): String(localized: "Claude Code \(version) is older than komado supports. Update Claude Code.")
        }
    }
}

extension ClaudeIntegration {
    /// Whether the settings hold komado hook entries at all, wherever the app was.
    func hasKomadoHooks(in data: Data?) -> Bool {
        guard let hooks = (try? Self.object(data))?["hooks"]?.objectValue else { return false }
        return Self.hookEvents.contains { event in
            (hooks[event]?.arrayValue ?? []).contains { entry in
                (entry["hooks"]?.arrayValue ?? []).contains { Self.isKomado(command: $0["command"]?.stringValue) }
            }
        }
    }
}
