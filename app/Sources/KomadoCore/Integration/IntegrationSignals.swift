// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Signs that what komado wrote for Claude Code takes effect: calls arriving from komado-hook and
/// from komado-mcp. Hooks that are in place but never run while Claude Code uses komado's tools
/// were written but are not in effect, for example ignored by managed settings.
public enum IntegrationSignals {
    static let hooksOnSinceKey = "integrationHooksOnSince"
    static let lastHookCallKey = "integrationLastHookCall"
    static let lastToolCallKey = "integrationLastToolCall"
    /// Bridge methods only komado-hook calls.
    static let hookMethods: Set<String> = ["undelivered", "delivered"]
    /// How long tool use goes on without a hook run before the hooks count as not running; long
    /// enough that sessions opened before the hooks, which never load them, have ended.
    static let grace: TimeInterval = 24 * 3600

    public static func recordCall(method: String, at date: Date, in defaults: UserDefaults = .standard) {
        defaults.set(date, forKey: hookMethods.contains(method) ? lastHookCallKey : lastToolCallKey)
    }

    /// When the hooks were turned on; a fresh start for the check.
    public static func recordHooks(on: Bool, at date: Date, in defaults: UserDefaults = .standard) {
        if on { defaults.set(date, forKey: hooksOnSinceKey) } else { defaults.removeObject(forKey: hooksOnSinceKey) }
    }

    /// Whether komado's tools were used well after the hooks went in while the hooks never ran.
    public static func hooksNotRunning(in defaults: UserDefaults = .standard) -> Bool {
        guard let since = defaults.object(forKey: hooksOnSinceKey) as? Date,
            let toolCall = defaults.object(forKey: lastToolCallKey) as? Date,
            toolCall > since + grace
        else { return false }
        let hookCall = defaults.object(forKey: lastHookCallKey) as? Date ?? .distantPast
        return hookCall < since
    }
}
