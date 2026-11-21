// SPDX-License-Identifier: Apache-2.0
import Foundation

/// What an organization sets for komado with an MDM configuration profile (spec 7.4, D-083).
public struct ManagedSettings: Equatable, Sendable {
    public var server: URL?
    public var htmlNetwork: HTMLNetwork?
    /// The parts of the Claude Code integration connecting turns on.
    public var integration: Set<IntegrationItem>?

    public init(server: URL? = nil, htmlNetwork: HTMLNetwork? = nil, integration: Set<IntegrationItem>? = nil) {
        self.server = server
        self.htmlNetwork = htmlNetwork
        self.integration = integration
    }

    /// The profile's settings as of launch; komado applies them once, when it starts.
    public static let current = read()

    /// The managed values, read only when macOS reports them as set by a profile, so the user's own
    /// defaults never pose as the organization's. A value of the wrong shape is ignored.
    public static func read(_ defaults: UserDefaults = .standard) -> ManagedSettings {
        func forced(_ key: String) -> Any? { defaults.objectIsForced(forKey: key) ? defaults.object(forKey: key) : nil }
        var settings = ManagedSettings()
        if let server = (forced("Server") as? String).flatMap(URL.init(string:)), server.scheme == "https", server.host != nil {
            settings.server = server
        }
        switch forced("HTMLNetwork") as? String {
        case "any": settings.htmlNetwork = .any
        case "none": settings.htmlNetwork = HTMLNetwork.none
        case "allowlist":
            let domains = (forced("HTMLAllowlist") as? [String] ?? []).map { $0.lowercased() }
            settings.htmlNetwork = .allowlist(domains.filter(HTMLNetworkRules.isValidDomain))
        default: break
        }
        if let parts = forced("ClaudeIntegration") as? [String] {
            settings.integration = Set(parts.compactMap(IntegrationItem.init(rawValue:)))
        }
        return settings
    }

    /// The config with the organization's settings applied: its server wins, and the stricter HTML
    /// network rule applies, two allowlists keeping only the domains both allow.
    public func applied(to config: KomadoConfig) -> KomadoConfig {
        var config = config
        if let server { config.server = server }
        if let htmlNetwork { config.htmlNetwork = Self.stricter(config.htmlNetwork, htmlNetwork) }
        return config
    }

    private static func stricter(_ a: HTMLNetwork, _ b: HTMLNetwork) -> HTMLNetwork {
        switch (a, b) {
        case (.none, _), (_, .none): .none
        case (.any, let other), (let other, .any): other
        case (.allowlist(let first), .allowlist(let second)): .allowlist(first.filter(second.contains))
        }
    }
}
