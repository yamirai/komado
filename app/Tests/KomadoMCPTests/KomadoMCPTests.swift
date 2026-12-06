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

/// A value shared with the app's handler, which runs on the bridge's own thread.
private final class Shared<Value>: @unchecked Sendable {
    private var stored: Value
    private let lock = NSLock()
    init(_ value: Value) { stored = value }
    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

private func ping(_ request: BridgeRequest) async -> BridgeResponse {
    BridgeResponse(id: request.id, result: .object(["version": .string("1.0")]))
}

private let context = KomadoMCPServer.Context(sessionID: "session-9", workingDirectory: URL(fileURLWithPath: "/work/project", isDirectory: true))

/// An MCP client talking to komado-mcp, which talks to a stand-in app answering with `handler`.
private func connectedClient(
    handler: @escaping BridgeServer.Handler
) async throws -> (client: Client, server: Server, app: BridgeServer) {
    let url = socketURL()
    let app = BridgeServer(socket: url, verifier: Allow(), handler: handler)
    try app.start()
    let connection = AppConnection(connect: { try BridgeClient(socket: url) }, launch: {}, pause: { _ in })
    let server = await KomadoMCPServer.make(connection: connection, version: "1.0", context: context)
    let (clientTransport, serverTransport) = await InMemoryTransport.createConnectedPair()
    try await server.start(transport: serverTransport)
    let client = Client(name: "test", version: "1.0")
    _ = try await client.connect(transport: clientTransport)
    return (client, server, app)
}

@Test func startsTheAppWhenItIsNotRunningAndConnects() throws {
    let url = socketURL()
    let server = BridgeServer(socket: url, verifier: Allow(), handler: ping)
    defer { server.stop() }
    let launches = Shared(0)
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

@Test func waitsLongerBetweenChecksAndGivesUp() {
    let pauses = Shared<[TimeInterval]>([])
    let connection = AppConnection(
        connect: { throw AppConnection.NotRunning() },
        launch: {},
        pause: { pauses.value.append($0) },
        patience: 0.5
    )
    #expect(throws: AppConnection.NotRunning.self) { try connection.call("ping") }
    #expect(pauses.value.prefix(5) == [0.025, 0.05, 0.1, 0.2, 0.25])
    #expect(pauses.value.reduce(0, +) >= 0.5)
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

@Test func offersTheToolsAndRejectsUnknownOnes() async throws {
    let (client, server, app) = try await connectedClient(handler: ping)
    defer { app.stop() }
    #expect(try await client.listTools().tools.map(\.name) == ["komado_ask", "komado_status", "komado_cancel", "komado_inbox", "komado_reply", "komado_search", "komado_answer"])
    #expect(try await client.callTool(name: "komado_unknown").isError == true)
    await server.stop()
}

@Test func asksThroughTheAppWithTheDirectoryAndSession() async throws {
    let received = Shared<JSONValue?>(nil)
    let (client, server, app) = try await connectedClient { request in
        received.value = request.params
        return BridgeResponse(id: request.id, result: .object(["questionId": .string("qst_1")]))
    }
    defer { app.stop() }
    let card: Value = .object(["title": .string("Q"), "explainer": .object(["path": .string("docs/page.html")])])
    #expect(try await client.callTool(name: "komado_ask", arguments: ["card": card]).isError == false)
    #expect(received.value == .object([
        "card": .object(["title": .string("Q"), "explainer": .object(["path": .string("docs/page.html")])]),
        "sessionId": .string("session-9"),
        "directory": .string("/work/project"),
    ]))
    #expect(try await client.callTool(name: "komado_ask", arguments: [:]).isError == true)
    await server.stop()
}

@Test func readsStatusForThisSession() async throws {
    let received = Shared<JSONValue?>(nil)
    let (client, server, app) = try await connectedClient { request in
        received.value = request.params
        return BridgeResponse(id: request.id, result: .string("qst_1 [open] Q (to @b)"))
    }
    defer { app.stop() }
    #expect(try await client.callTool(name: "komado_status").isError == false)
    #expect(received.value == .object(["sessionId": .string("session-9")]))
    await server.stop()
}

@Test func passesTheAppsRefusalToClaude() async throws {
    let (client, server, app) = try await connectedClient { request in
        BridgeResponse(id: request.id, error: BridgeError(code: "signed_out", message: "Sign in to the komado app first."))
    }
    defer { app.stop() }
    let result = try await client.callTool(name: "komado_ask", arguments: ["card": .object([:])])
    #expect(result.isError == true)
    guard case .text(let text, _, _) = result.content.first else { Issue.record("no text"); return }
    #expect(text == "Sign in to the komado app first.")
    await server.stop()
}

@Test func cancelsThroughTheApp() async throws {
    let received = Shared<BridgeRequest?>(nil)
    let (client, server, app) = try await connectedClient { request in
        received.value = request
        return BridgeResponse(id: request.id, result: .string("Cancelled qst_1."))
    }
    defer { app.stop() }
    #expect(try await client.callTool(name: "komado_cancel", arguments: ["questionId": .string("qst_1")]).isError == false)
    #expect(received.value?.method == "cancel")
    #expect(received.value?.params == .object(["questionId": .string("qst_1")]))
    #expect(try await client.callTool(name: "komado_cancel").isError == true)
    await server.stop()
}

@Test func readsTheInboxThroughTheApp() async throws {
    let received = Shared<BridgeRequest?>(nil)
    let (client, server, app) = try await connectedClient { request in
        received.value = request
        return BridgeResponse(id: request.id, result: .string("No questions are waiting for you."))
    }
    defer { app.stop() }
    #expect(try await client.callTool(name: "komado_inbox", arguments: ["questionId": .string("q1")]).isError == false)
    #expect(received.value?.method == "inbox")
    // The directory lets the app tell the consult session's calls from others.
    #expect(received.value?.params == .object(["questionId": .string("q1"), "directory": .string("/work/project")]))
    await server.stop()
}

@Test func repliesThroughTheApp() async throws {
    let received = Shared<BridgeRequest?>(nil)
    let (client, server, app) = try await connectedClient { request in
        received.value = request
        return BridgeResponse(id: request.id, result: .string("Added a supplement to q1."))
    }
    defer { app.stop() }
    let result = try await client.callTool(name: "komado_reply", arguments: ["questionId": .string("q1"), "body": .string("The list screen")])
    #expect(result.isError == false)
    #expect(received.value?.method == "reply")
    #expect(received.value?.params == .object(["questionId": .string("q1"), "body": .string("The list screen")]))
    #expect(try await client.callTool(name: "komado_reply", arguments: ["questionId": .string("q1")]).isError == true)
    await server.stop()
}

@Test func searchesThroughTheAppFromTheProjectDirectory() async throws {
    let received = Shared<BridgeRequest?>(nil)
    let (client, server, app) = try await connectedClient { request in
        received.value = request
        return BridgeResponse(id: request.id, result: .string("No past decisions match."))
    }
    defer { app.stop() }
    #expect(try await client.callTool(name: "komado_search", arguments: ["query": .string("cache"), "topic": .string("design")]).isError == false)
    #expect(received.value?.method == "search")
    #expect(received.value?.params == .object([
        "query": .string("cache"), "topic": .string("design"), "directory": .string("/work/project"),
    ]))
    await server.stop()
}

@Test func sendsAnAnswerTheUserToldClaudeToSend() async throws {
    let received = Shared<BridgeRequest?>(nil)
    let (client, server, app) = try await connectedClient { request in
        received.value = request
        return BridgeResponse(id: request.id, result: .string("Sending in 10 seconds."))
    }
    defer { app.stop() }
    let result = try await client.callTool(name: "komado_answer", arguments: ["questionId": .string("q1"), "optionId": .string("B")])
    #expect(result.isError == false)
    #expect(received.value?.method == "answer")
    #expect(received.value?.params == .object(["questionId": .string("q1"), "optionId": .string("B")]))
    _ = try await client.callTool(name: "komado_answer", arguments: ["questionId": .string("q1"), "note": .string("Use B"), "draft": .bool(true)])
    #expect(received.value?.params == .object(["questionId": .string("q1"), "note": .string("Use B"), "draft": .bool(true)]))
    await server.stop()
}
