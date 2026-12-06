// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

@Test func readsOnlyHTTPSInviteLinks() throws {
    let link = try #require(InviteLink("komado://invite?token=inv_abc&server=https%3A%2F%2Fkomado.example.com"))
    #expect(link.token == "inv_abc")
    #expect(link.server == exampleServer)
    #expect(link.isFor(server: exampleServer))
    #expect(!link.isFor(server: URL(string: "https://komado.example.com:8443")!))
    #expect(link.isFor(server: URL(string: "https://Komado.Example.com:443")!))
    #expect(InviteLink("komado://invite?token=inv_abc&server=http%3A%2F%2Fkomado.example.com") == nil)
    #expect(InviteLink("https://komado.example.com/invite?token=inv_abc") == nil)
    #expect(InviteLink("komado://invite?server=https%3A%2F%2Fkomado.example.com") == nil)
}

@Test func keepsFavoritesOnThisMacForEachUser() {
    let defaults = freshDefaults()
    let favorites = Favorites(server: exampleServer, userID: "usr_me", defaults: defaults)
    favorites.toggle("usr_b")
    favorites.toggle("usr_a")
    favorites.toggle("usr_b")
    #expect(Favorites(server: exampleServer, userID: "usr_me", defaults: defaults).userIDs == ["usr_a"])
    #expect(Favorites(server: exampleServer, userID: "usr_other", defaults: defaults).userIDs.isEmpty)
}

private func service(status: Int, json: String) -> (ConnectionsService, MockTransport) {
    let transport = MockTransport { _, _ in (status, json) }
    return (ConnectionsService(client: signedInSession(transport).client), transport)
}

@Test func connectsThroughAnInviteAndSendsItsToken() async throws {
    let connection = #"{"id":"con_1","user":{"userId":"usr_b","handle":"@b_user","displayName":"B"},"createdAt":"2026-11-21T00:00:00Z"}"#
    let (connections, transport) = service(status: 201, json: connection)
    let link = try #require(InviteLink("komado://invite?token=inv_abc&server=https%3A%2F%2Fkomado.example.com"))
    let created = try await connections.connect(with: link)
    #expect(created.user.handle == "@b_user")
    let body = String(decoding: try #require(transport.sent.first?.body), as: UTF8.self)
    #expect(body.contains("inv_abc"))
}

@Test func namesTheInviterWithoutUsingTheInvite() async throws {
    let (connections, transport) = service(
        status: 200, json: #"{"inviter":{"userId":"usr_b","handle":"@b_user","displayName":"B"}}"#)
    let link = try #require(InviteLink("komado://invite?token=inv_abc&server=https%3A%2F%2Fkomado.example.com"))
    let inviter = try await connections.inviter(of: link)
    #expect(inviter.handle == "@b_user")
    #expect(transport.sent.map(\.operationID) == ["V1_getInvite"])
    #expect(transport.sent.first?.request.method == .get)
}

@Test func revokesTheUsersInvites() async throws {
    let (connections, transport) = service(status: 204, json: "")
    try await connections.revokeInvites()
    #expect(transport.sent.map(\.operationID) == ["V1_revokeInvites"])
    #expect(transport.sent.first?.request.method == .delete)
}

@Test func reportsTheServersRefusalsAsCases() async throws {
    let link = try #require(InviteLink("komado://invite?token=inv_x&server=https%3A%2F%2Fkomado.example.com"))
    let cases: [(Int, String, ConnectionsService.Failure, @Sendable (ConnectionsService) async throws -> Void)] = [
        (404, "invite_not_found", .inviteNotFound, { _ = try await $0.connect(with: link) }),
        (404, "invite_not_found", .inviteNotFound, { _ = try await $0.inviter(of: link) }),
        (409, "handle_required", .needsID, { _ = try await $0.createInvite() }),
        (409, "handle_required", .needsID, { try await $0.revokeInvites() }),
        (409, "handle_required", .needsID, { _ = try await $0.connect(with: link) }),
        (422, "invalid_request", .rejected, { _ = try await $0.connect(with: link) }),
        (404, "connection_not_found", .connectionNotFound, { try await $0.remove("con_1") }),
    ]
    for (status, code, failure, call) in cases {
        let (connections, _) = service(status: status, json: problem(status, code))
        await #expect(throws: failure) { try await call(connections) }
    }
}
