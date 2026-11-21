// SPDX-License-Identifier: Apache-2.0
import Foundation
import TOMLKit

/// How the one-pager HTML may reach the network (spec 7.4).
public enum HTMLNetwork: Equatable, Sendable {
    case any
    case allowlist([String])
    case none
}

/// The settings in `~/.komado/config.toml` (spec 7.8). Secrets never go here; they are in the Keychain.
public struct KomadoConfig: Equatable, Sendable {
    public static let defaultServer = URL(string: "https://komado.dev")!

    /// komado.dev is a free sample service rather than one to rely on, which the app says wherever
    /// the server is shown.
    public static func isSampleServer(_ server: URL) -> Bool {
        server.sameOrigin(as: defaultServer)
    }

    public var server: URL = Self.defaultServer
    public var htmlNetwork: HTMLNetwork = .any

    public init(server: URL = Self.defaultServer, htmlNetwork: HTMLNetwork = .any) {
        self.server = server
        self.htmlNetwork = htmlNetwork
    }

    public enum Failure: Error, Equatable {
        case unreadable(String)
        case serverNotHTTPS(String)
        case unknownHTMLNetwork(String)
        case invalidAllowlistDomain(String)
    }

    /// Reads the file; settings it leaves out take their defaults.
    public static func parse(_ text: String) throws -> KomadoConfig {
        let table: TOMLTable
        do {
            table = try TOMLTable(string: text)
        } catch {
            throw Failure.unreadable(String(describing: error))
        }
        var config = KomadoConfig()
        if let server = table["server"]?.string {
            // The connected server is HTTPS only (spec 7.8).
            guard let url = URL(string: server), url.scheme == "https", url.host != nil else {
                throw Failure.serverNotHTTPS(server)
            }
            config.server = url
        }
        if let html = table["html"]?.table, let network = html["network"]?.string {
            switch network {
            case "any": config.htmlNetwork = .any
            case "none": config.htmlNetwork = .none
            case "allowlist":
                let domains = html["allowlist"]?.array?.compactMap { $0.string?.lowercased() } ?? []
                if let invalid = domains.first(where: { !HTMLNetworkRules.isValidDomain($0) }) {
                    throw Failure.invalidAllowlistDomain(invalid)
                }
                config.htmlNetwork = .allowlist(domains)
            default: throw Failure.unknownHTMLNetwork(network)
            }
        }
        return config
    }

    /// The file written on first launch: every setting spelled out with its default and a comment.
    static let template = """
        # komado settings. Edit freely; the app never overwrites this file.

        # The komado server to connect to (HTTPS only).
        server = "https://komado.dev"

        [html]
        # What one-pager HTML may reach on the network: "any", "allowlist" or "none".
        network = "any"
        # Domains allowed when network = "allowlist".
        allowlist = []

        """
}

/// `~/.komado` (spec 7.8): created on first launch, private to the user, never overwritten.
public struct KomadoHome: Sendable {
    public let root: URL

    public init(root: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".komado")) {
        self.root = root
    }

    public var configFile: URL { root.appending(path: "config.toml") }
    public var runDirectory: URL { root.appending(path: "run") }
    /// Where komado-mcp and komado-hook reach the app (spec 8.1).
    public var socket: URL { runDirectory.appending(path: "komado.sock") }

    /// Creates the folders (owner only) and a default config.toml when they do not exist yet.
    public func prepare() throws {
        let files = FileManager.default
        for directory in [root, runDirectory] {
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            // The socket in run/ answers only the user's own processes (spec 8.1).
            try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        }
        if !files.fileExists(atPath: configFile.path) {
            try Data(KomadoConfig.template.utf8).write(to: configFile, options: .withoutOverwriting)
        }
    }

    public func loadConfig() throws -> KomadoConfig {
        try KomadoConfig.parse(String(contentsOf: configFile, encoding: .utf8))
    }
}
