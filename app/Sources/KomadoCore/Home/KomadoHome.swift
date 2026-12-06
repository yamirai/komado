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
    public static let defaultServer = URL(string: "https://app.komado.dev")!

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

    /// The config file with `server` set: an existing top-level setting is replaced, otherwise it
    /// goes before the first table header, so every other line the user wrote stays.
    public static func settingServer(_ server: URL, in text: String) -> String {
        let newline = text.contains("\r\n") ? "\r\n" : "\n"
        let line = "server = \"\(server.absoluteString)\""
        var lines = text.components(separatedBy: newline)
        let firstTable = lines.firstIndex { $0.range(of: headerPattern, options: .regularExpression) != nil } ?? lines.count
        if let existing = lines[..<firstTable].firstIndex(where: { $0.range(of: #"^\s*server\s*="#, options: .regularExpression) != nil }) {
            lines[existing] = line
        } else {
            lines.insert(line, at: firstTable == lines.count && lines.last == "" ? lines.count - 1 : firstTable)
        }
        return lines.joined(separator: newline)
    }

    /// The config file with `[html]` set to `network`: its `network` line, and for an allowlist its
    /// `allowlist` array, are replaced where they are or added under the table, and the table is
    /// added at the end when there is none, so every other line the user wrote stays (D-112).
    public static func settingHTMLNetwork(_ network: HTMLNetwork, in text: String) -> String {
        let newline = text.contains("\r\n") ? "\r\n" : "\n"
        var lines = text.components(separatedBy: newline)
        let (value, domains): (String, [String]?) =
            switch network {
            case .any: ("any", nil)
            case .none: ("none", nil)
            case .allowlist(let domains): ("allowlist", domains)
            }
        let networkLine = "network = \"\(value)\""
        let allowlistLine = domains.map { "allowlist = [" + $0.map { "\"\($0)\"" }.joined(separator: ", ") + "]" }
        func isHeader(_ line: String) -> Bool { line.range(of: headerPattern, options: .regularExpression) != nil }
        func isKey(_ key: String) -> (String) -> Bool {
            { $0.range(of: "^\\s*\(key)\\s*=", options: .regularExpression) != nil }
        }
        guard let header = lines.firstIndex(where: { $0.range(of: #"^\s*\[\s*html\s*\]\s*(#.*)?$"#, options: .regularExpression) != nil }) else {
            let trailing = lines.last == ""
            if trailing { lines.removeLast() }
            lines += ["", "[html]", networkLine] + (allowlistLine.map { [$0] } ?? [])
            if trailing { lines.append("") }
            return lines.joined(separator: newline)
        }
        func tableEnd() -> Int { lines[(header + 1)...].firstIndex(where: isHeader) ?? lines.count }
        let networkIndex: Int
        if let existing = lines[(header + 1)..<tableEnd()].firstIndex(where: isKey("network")) {
            lines[existing] = networkLine
            networkIndex = existing
        } else {
            lines.insert(networkLine, at: header + 1)
            networkIndex = header + 1
        }
        guard let allowlistLine else { return lines.joined(separator: newline) }
        if let start = lines[(header + 1)..<tableEnd()].firstIndex(where: isKey("allowlist")) {
            // An array written over several lines ends at the first line holding its "]".
            let end = lines[start...].firstIndex { $0.contains("]") } ?? start
            lines.replaceSubrange(start...end, with: [allowlistLine])
        } else {
            lines.insert(allowlistLine, at: networkIndex + 1)
        }
        return lines.joined(separator: newline)
    }

    /// A table header, not a line of a multi-line array that happens to start with "[".
    private static let headerPattern = #"^\s*\[\[?[A-Za-z0-9_.\-"' ]+\]\]?\s*(#.*)?$"#

    /// The file written on first launch: every setting spelled out with its default and a comment.
    static let template = """
        # komado settings. Edit freely; the Settings window changes only the lines of what you change there.

        # The komado server to connect to (HTTPS only).
        server = "https://app.komado.dev"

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
    /// The encrypted local cache (spec 7.1).
    public var cacheFile: URL { root.appending(path: "cache.db") }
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

    /// Points komado at another server; it connects there when it is opened again (D-082). A file
    /// that exists but cannot be read is left as it is.
    public func setServer(_ server: URL) throws {
        try prepare()
        guard let current = String(data: try Data(contentsOf: configFile), encoding: .utf8) else {
            throw KomadoConfig.Failure.unreadable("not UTF-8 text")
        }
        try Data(KomadoConfig.settingServer(server, in: current).utf8).write(to: configFile, options: .atomic)
    }

    /// Sets how one-pager HTML may reach the network; it applies when komado is opened again.
    public func setHTMLNetwork(_ network: HTMLNetwork) throws {
        try prepare()
        guard let current = String(data: try Data(contentsOf: configFile), encoding: .utf8) else {
            throw KomadoConfig.Failure.unreadable("not UTF-8 text")
        }
        try Data(KomadoConfig.settingHTMLNetwork(network, in: current).utf8).write(to: configFile, options: .atomic)
    }

    public func loadConfig() throws -> KomadoConfig {
        try KomadoConfig.parse(String(contentsOf: configFile, encoding: .utf8))
    }
}
