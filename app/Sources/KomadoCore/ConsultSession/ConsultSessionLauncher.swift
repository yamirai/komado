// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Starts the consult session (spec 8.5): a background Claude Code session named komado in ~/.komado,
/// with komado's MCP server as its only one. The fixed /loop 10m is its startup prompt, the only text
/// the app ever passes to a session (D-086, spec 9).
public struct ConsultSessionLauncher: Sendable {
    public static let sessionName = "komado"
    public static let loopCommand = "/loop 10m"

    public let home: KomadoHome
    public let mcpPath: String

    public init(home: KomadoHome = KomadoHome(), mcpPath: String) {
        self.home = home
        self.mcpPath = mcpPath
    }

    /// Arguments to `claude`, starting the consult session or continuing a stopped one with its
    /// conversation; other MCP servers the user set up stay out of it. The prompt follows `--` so it
    /// is never read as an option's value.
    public func arguments(resuming: Bool) -> [String] {
        ["--bg", resuming ? "--resume" : "--name", Self.sessionName, "--strict-mcp-config", "--mcp-config", mcpConfig, "--", Self.loopCommand]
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
    ) throws -> [ConsultSessionFiles.Update] {
        try home.prepare()
        let updates = try ConsultSessionFiles.write(into: home, defaults: defaults)
        let result = try run(arguments(resuming: resuming), home.root)
        guard result.status == 0 else {
            throw ClaudeIntegration.Failure(message: String(localized: "The consult session did not start (\(result.output))."))
        }
        return updates
    }
}
