// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

@Test func readsOnlyHTTPSInviteLinks() throws {
    let link = try #require(InviteLink("komado://invite?token=inv_abc&server=https%3A%2F%2Fkomado.example.com"))
    #expect(link.token == "inv_abc")
    #expect(link.server == URL(string: "https://komado.example.com")!)
    #expect(InviteLink("komado://invite?token=inv_abc&server=http%3A%2F%2Fkomado.example.com") == nil)
    #expect(InviteLink("https://komado.example.com/invite?token=inv_abc") == nil)
    #expect(InviteLink("komado://invite?server=https%3A%2F%2Fkomado.example.com") == nil)
}

@Test func drawsAQRCodeThatReadsBackAsTheLink() throws {
    let text = "komado://invite?token=inv_abc&server=https%3A%2F%2Fkomado.example.com"
    let image = try #require(QRCode.image(for: text))
    #expect(try QRCode.read(from: image) == [text])
}

@Test func keepsFavoritesOnThisMac() {
    let name = "FavoritesTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    let favorites = Favorites(defaults: defaults)
    favorites.set("usr_b", favorite: true)
    favorites.set("usr_a", favorite: true)
    favorites.set("usr_b", favorite: false)
    #expect(favorites.userIDs == ["usr_a"])
    #expect(Favorites(defaults: defaults).contains("usr_a"))
}

private func service(status: Int, json: String) async -> (ConnectionsService, MockTransport) {
    let transport = MockTransport { _, _ in (status, json) }
    let session = KomadoSession(
        serverURL: URL(string: "https://komado.example.com")!,
        transport: transport,
        store: MemoryTokenStore(StoredTokens(accessToken: "a", refreshToken: "r", accessExpiresAt: .distantFuture))
    )
    return (ConnectionsService(client: await session.client), transport)
}

private func problem(_ status: Int, _ code: String) -> String {
    #"{"type":"about:blank","title":"x","status":\#(status),"code":"\#(code)"}"#
}

@Test func connectsThroughAnInviteAndSendsItsToken() async throws {
    let connection = #"{"id":"con_1","user":{"userId":"usr_b","handle":"@b_user","displayName":"B","away":false},"state":"connected","createdAt":"2026-11-21T00:00:00Z"}"#
    let (connections, transport) = await service(status: 201, json: connection)
    let link = try #require(InviteLink("komado://invite?token=inv_abc&server=https%3A%2F%2Fkomado.example.com"))
    let created = try await connections.connect(with: link)
    #expect(created.state == .connected)
    let body = String(decoding: try #require(transport.sent.first?.body), as: UTF8.self)
    #expect(body.contains("inv_abc"))
}

@Test func reportsTheServersRefusalsAsCases() async throws {
    let link = try #require(InviteLink("komado://invite?token=inv_x&server=https%3A%2F%2Fkomado.example.com"))
    let cases: [(Int, String, ConnectionsService.Failure, @Sendable (ConnectionsService) async throws -> Void)] = [
        (404, "invite_not_found", .inviteNotFound, { _ = try await $0.connect(with: link) }),
        (404, "user_not_found", .userNotFound, { _ = try await $0.request(handle: "@nobody") }),
        (403, "blocked", .blocked, { _ = try await $0.request(handle: "@b_user") }),
        (409, "handle_required", .needsID, { _ = try await $0.createInvite() }),
        (409, "not_pending", .notPending, { _ = try await $0.accept("con_1") }),
        (404, "connection_not_found", .connectionNotFound, { try await $0.remove("con_1") }),
    ]
    for (status, code, failure, call) in cases {
        let (connections, _) = await service(status: status, json: problem(status, code))
        await #expect(throws: failure) { try await call(connections) }
    }
}
