// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Starts the side window (spec 8.5): a background Claude Code session named komado in ~/.komado,
/// with komado's MCP server as its only one. /loop is not passed at startup; the user types it, so
/// nothing is ever typed into a session by the app (spec 9).
public struct SideWindowLauncher: Sendable {
    public static let sessionName = "komado"
    public static let loopCommand = "/loop 10m"
    public static let attachCommand = "claude attach \(sessionName)"

    public let home: KomadoHome
    public let mcpPath: String

    public init(home: KomadoHome = KomadoHome(), mcpPath: String) {
        self.home = home
        self.mcpPath = mcpPath
    }

    /// Arguments to `claude`, starting the side window or continuing a stopped one with its
    /// conversation; other MCP servers the user set up stay out of it.
    public func arguments(resuming: Bool) -> [String] {
        ["--bg", resuming ? "--resume" : "--name", Self.sessionName, "--strict-mcp-config", "--mcp-config", mcpConfig]
    }

    var mcpConfig: String {
        let config: JSONValue = .object([
            "mcpServers": .object(["komado": .object(["type": .string("stdio"), "command": .string(mcpPath)])]),
        ])
        // Strings only, so encoding cannot fail.
        return String(decoding: try! JSONEncoder().encode(config), as: UTF8.self)
    }

    /// Prepares ~/.komado and its files, then starts the session in it, or continues the earlier
    /// one when `resuming`; returns the edited files whose default changed, for the user to decide.
    @discardableResult
    public func open(
        resuming: Bool = false,
        defaults: UserDefaults = .standard,
        run: (_ arguments: [String], _ directory: URL) throws -> (status: Int32, output: String)
    ) throws -> [SideWindowFiles.Update] {
        try home.prepare()
        let updates = try SideWindowFiles.write(into: home, defaults: defaults)
        let result = try run(arguments(resuming: resuming), home.root)
        guard result.status == 0 else {
            throw ClaudeIntegration.Failure(message: String(localized: "The side window did not start (\(result.output))."))
        }
        return updates
    }
}
