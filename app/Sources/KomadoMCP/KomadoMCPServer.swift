// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import MCP

/// The stdio MCP server Claude Code runs as `komado-mcp` (spec 8.1). Each tool forwards to the app
/// over the socket; the tools themselves are added task by task.
public enum KomadoMCPServer {
    public static let name = "komado"

    public static func make(connection: AppConnection, version: String) async -> Server {
        let server = Server(name: name, version: version, capabilities: .init(tools: .init(listChanged: false)))
        await server.withMethodHandler(ListTools.self) { _ in
            .init(tools: tools)
        }
        await server.withMethodHandler(CallTool.self) { params in
            guard let tool = tools.first(where: { $0.name == params.name }) else {
                return .init(content: [.text("Unknown tool: \(params.name)")], isError: true)
            }
            return call(tool, arguments: params.arguments ?? [:], connection: connection)
        }
        return server
    }

    /// The tools offered to Claude Code.
    static let tools: [Tool] = []

    static func call(_ tool: Tool, arguments: [String: Value], connection: AppConnection) -> CallTool.Result {
        .init(content: [.text("Not implemented: \(tool.name)")], isError: true)
    }
}
