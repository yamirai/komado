// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoMCP
import MCP

let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
let server = await KomadoMCPServer.make(connection: .installed(), version: version, context: .current)
try await server.start(transport: StdioTransport())
await server.waitUntilCompleted()
