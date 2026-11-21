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

    /// Arguments to `claude`; other MCP servers the user set up stay out of the side window.
    public var arguments: [String] {
        ["--bg", "--name", Self.sessionName, "--strict-mcp-config", "--mcp-config", mcpConfig]
    }

    /// Arguments that continue the stopped side window in the background, keeping its conversation.
    public var resumeArguments: [String] {
        ["--bg", "--resume", Self.sessionName, "--strict-mcp-config", "--mcp-config", mcpConfig]
    }

    var mcpConfig: String {
        let config: JSONValue = .object([
            "mcpServers": .object(["komado": .object(["type": .string("stdio"), "command": .string(mcpPath)])]),
        ])
        return String(decoding: (try? JSONEncoder().encode(config)) ?? Data(), as: UTF8.self)
    }

    /// Prepares ~/.komado and its files, then starts the session in it; returns what Claude Code
    /// printed, which names the session.
    /// `resuming` continues the earlier side window instead of starting a new one.
    public func open(
        resuming: Bool = false,
        run: (_ arguments: [String], _ directory: URL) throws -> (status: Int32, output: String)
    ) throws -> String {
        try home.prepare()
        try SideWindowFiles.write(into: home)
        let result = try run(resuming ? resumeArguments : arguments, home.root)
        guard result.status == 0 else {
            throw ClaudeIntegration.Failure(message: String(localized: "The side window did not start (\(result.output))."))
        }
        return result.output
    }
}
