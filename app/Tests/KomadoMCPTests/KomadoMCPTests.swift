// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import KomadoMCP
import MCP
import Testing

private struct Allow: BridgePeerVerifier {
    func allows(_ peer: BridgePeer) -> Bool { true }
}

private func socketURL() -> URL {
    URL(fileURLWithPath: "/tmp/komado-mcp-\(UUID().uuidString.prefix(8)).sock")
}

private func ping(_ request: BridgeRequest) async -> BridgeResponse {
    BridgeResponse(id: request.id, result: .object(["version": .string("1.0")]))
}

private final class Count: @unchecked Sendable {
    var value = 0
}

@Test func startsTheAppWhenItIsNotRunningAndConnects() throws {
    let url = socketURL()
    let server = BridgeServer(socket: url, verifier: Allow(), handler: ping)
    defer { server.stop() }
    let launches = Count()
    let connection = AppConnection(
        connect: { try BridgeClient(socket: url) },
        launch: {
            launches.value += 1
            try server.start()
        },
        pause: { _ in }
    )
    #expect(try connection.call("ping") == .object(["version": .string("1.0")]))
    #expect(try connection.call("ping") == .object(["version": .string("1.0")]))
    #expect(launches.value == 1)
}

@Test func givesUpWhenTheAppNeverOpensItsSocket() {
    let pauses = Count()
    let connection = AppConnection(
        connect: { throw AppConnection.NotRunning() },
        launch: {},
        pause: { _ in pauses.value += 1 },
        attempts: 3
    )
    #expect(throws: AppConnection.NotRunning.self) { try connection.call("ping") }
    #expect(pauses.value == 3)
}

@Test func reconnectsOnceWhenTheAppRestarted() throws {
    let url = socketURL()
    let first = BridgeServer(socket: url, verifier: Allow(), handler: ping)
    try first.start()
    let connection = AppConnection(connect: { try BridgeClient(socket: url) }, launch: {}, pause: { _ in })
    _ = try connection.call("ping")
    first.stop()
    let second = BridgeServer(socket: url, verifier: Allow(), handler: ping)
    try second.start()
    defer { second.stop() }
    #expect(try connection.call("ping") == .object(["version": .string("1.0")]))
}

@Test func speaksMCPOverStdioTransports() async throws {
    let connection = AppConnection(connect: { throw AppConnection.NotRunning() }, launch: {}, pause: { _ in }, attempts: 0)
    let server = await KomadoMCPServer.make(connection: connection, version: "1.0")
    let (clientTransport, serverTransport) = await InMemoryTransport.createConnectedPair()
    try await server.start(transport: serverTransport)
    let client = Client(name: "test", version: "1.0")
    let initialized = try await client.connect(transport: clientTransport)
    #expect(initialized.serverInfo.name == "komado")
    #expect(try await client.listTools().tools.isEmpty)
    let result = try await client.callTool(name: "komado_unknown")
    #expect(result.isError == true)
    await server.stop()
}
