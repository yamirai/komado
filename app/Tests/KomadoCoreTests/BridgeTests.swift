// SPDX-License-Identifier: Apache-2.0
import Darwin
import Foundation
import KomadoCore
import Testing

private struct Allow: BridgePeerVerifier {
    func allows(_ peer: BridgePeer) -> Bool { peer.uid == getuid() }
}

private struct Deny: BridgePeerVerifier {
    func allows(_ peer: BridgePeer) -> Bool { false }
}

/// A short path: Unix socket paths are limited to about 100 bytes.
private func socketURL() -> URL {
    URL(fileURLWithPath: "/tmp/komado-test-\(UUID().uuidString.prefix(8)).sock")
}

private func echo(_ request: BridgeRequest) async -> BridgeResponse {
    request.method == "echo"
        ? BridgeResponse(id: request.id, result: request.params ?? .null)
        : BridgeResponse(id: request.id, error: .unknownMethod)
}

// Tests that call a server in this process run on the main actor: the client blocks until the
// server answers, and the server answers from the task pool, which blocked test threads can fill.
@Test @MainActor func answersRequestsInOrderOnOneConnection() throws {
    let url = socketURL()
    let server = BridgeServer(socket: url, verifier: Allow(), handler: echo)
    try server.start()
    defer { server.stop() }

    let client = try BridgeClient(socket: url)
    #expect(try client.call("echo", params: .object(["n": .int(1)])) == .object(["n": .int(1)]))
    #expect(try client.call("echo", params: .string("second")) == .string("second"))
    #expect(throws: BridgeError.unknownMethod) { try client.call("missing") }
}

@Test func onlyTheUserCanReachTheSocket() throws {
    let url = socketURL()
    let server = BridgeServer(socket: url, verifier: Allow(), handler: echo)
    try server.start()
    defer { server.stop() }
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
}

@Test @MainActor func closesConnectionsFromProcessesItDoesNotTrust() throws {
    let url = socketURL()
    let server = BridgeServer(socket: url, verifier: Deny(), handler: echo)
    try server.start()
    defer { server.stop() }
    let client = try BridgeClient(socket: url)
    // The app says why before closing; written too late, the request meets a closed pipe instead.
    do {
        _ = try client.call("echo", params: .string("hi"))
        Issue.record("expected the connection to be refused")
    } catch let error as BridgeError {
        #expect(error == .notAllowed)
    } catch {}
}

@Test func encodesAndDecodesTheWireFormat() throws {
    let line = #"{"id":7,"method":"ask","params":{"title":"Q","options":[1,true,null]}}"#
    let request = try JSONDecoder().decode(BridgeRequest.self, from: Data(line.utf8))
    #expect(request.params == .object(["title": .string("Q"), "options": .array([.int(1), .bool(true), .null])]))
    #expect(request.params?["title"]?.stringValue == "Q")
    let half = try JSONDecoder().decode(JSONValue.self, from: Data("[0.5, 12]".utf8))
    #expect(String(decoding: try JSONEncoder().encode(half), as: UTF8.self) == "[0.5,12]")
    let response = try JSONEncoder().encode(BridgeResponse(id: 7, error: .badRequest))
    #expect(String(decoding: response, as: UTF8.self).contains(#""code":"bad_request""#))
}

@Test @MainActor func leavesASocketAnotherAppServesAlone() throws {
    let url = socketURL()
    let first = BridgeServer(socket: url, verifier: Allow(), handler: echo)
    try first.start()
    defer { first.stop() }
    let second = BridgeServer(socket: url, verifier: Allow(), handler: echo)
    #expect(throws: BridgeServer.AlreadyServed.self) { try second.start() }
    #expect(try BridgeClient(socket: url).call("echo", params: .string("still here")) == .string("still here"))
}

@Test @MainActor func aStoppedServerTakesNoConnectionFromTheNextOne() throws {
    for n in Int64(0)..<200 {
        // Stopped at once, the first server frees its descriptor before its thread may have
        // reached accept, and the next server is likely to be given the same descriptor.
        let first = BridgeServer(socket: socketURL(), verifier: Allow(), handler: echo)
        try first.start()
        first.stop()
        let url = socketURL()
        let next = BridgeServer(socket: url, verifier: Allow(), handler: echo)
        try next.start()
        defer { next.stop() }
        #expect(try BridgeClient(socket: url).call("echo", params: .int(n)) == .int(n))
    }
}
