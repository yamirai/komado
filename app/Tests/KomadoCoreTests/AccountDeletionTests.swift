// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

@Test func asksForTheUsersOwnIDBeforeDeleting() {
    #expect(AccountDeletion.confirms("@tanaka", handle: "@tanaka"))
    #expect(AccountDeletion.confirms(" tanaka ", handle: "@tanaka"))
    #expect(AccountDeletion.confirms("@tanaka\n", handle: "@tanaka"))
    #expect(!AccountDeletion.confirms("@tanak", handle: "@tanaka"))
    #expect(!AccountDeletion.confirms("", handle: "@tanaka"))
}

@Test func deletesTheAccountOnTheServer() async throws {
    let deleted = MockTransport { _, _ in (204, "") }
    try await AccountDeletion.delete(client: signedInSession(deleted).client)
    #expect(deleted.sent.first?.request.method == .delete)

    let failing = MockTransport { _, _ in (500, problem(500, "internal")) }
    await #expect(throws: AccountDeletion.Failure.failed) {
        try await AccountDeletion.delete(client: signedInSession(failing).client)
    }
}
