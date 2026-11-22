// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// Managing connections (spec 6.3, 7.3) through the server, with its refusals as plain cases.
public struct ConnectionsService: Sendable {
    public enum Failure: Error, Equatable {
        case inviteNotFound
        case userNotFound
        case connectionNotFound
        case blocked
        case needsID
        case notPending
        case cannotConnectWithSelf
        case rejected
    }

    public struct Invite: Equatable, Sendable {
        public let url: URL
        public let expiresAt: Date
    }

    let client: Client

    public init(client: Client) {
        self.client = client
    }

    public func createInvite() async throws -> Invite {
        switch try await client.v1CreateInvite() {
        case .created(let created):
            let body = try created.body.json
            guard let url = URL(string: body.url) else { throw Failure.rejected }
            return Invite(url: url, expiresAt: body.expiresAt)
        case .conflict: throw Failure.needsID
        default: throw Failure.rejected
        }
    }

    /// Turns off every unused invite of the user, such as a QR code shown to too many people (D-107).
    public func revokeInvites() async throws {
        switch try await client.v1RevokeInvites() {
        case .noContent: return
        case .conflict: throw Failure.needsID
        default: throw Failure.rejected
        }
    }

    public func connect(with invite: InviteLink) async throws -> Connection {
        try await create(.init(value1: .init(inviteToken: invite.token)))
    }

    public func request(handle: String) async throws -> Connection {
        try await create(.init(value2: .init(handle: handle)))
    }

    public func accept(_ connectionID: String) async throws -> Connection {
        switch try await client.connectionsAccept(path: .init(id: connectionID)) {
        case .ok(let ok): return try ok.body.json
        case .notFound: throw Failure.connectionNotFound
        case .conflict: throw Failure.notPending
        default: throw Failure.rejected
        }
    }

    /// Removes a connection, withdraws or declines a request, or with `block` blocks the user.
    public func remove(_ connectionID: String, block: Bool = false) async throws {
        switch try await client.connectionsRemove(path: .init(id: connectionID), query: .init(block: block)) {
        case .noContent: return
        case .notFound: throw Failure.connectionNotFound
        default: throw Failure.rejected
        }
    }

    private func create(_ body: Components.Schemas.CreateConnectionRequest) async throws -> Connection {
        let output = try await client.connectionsCreate(body: .json(body))
        switch output {
        case .created(let created): return try created.body.json
        case .notFound(let notFound):
            let code = try? notFound.body.applicationProblemJson.code
            throw code == "invite_not_found" ? Failure.inviteNotFound : Failure.userNotFound
        case .forbidden: throw Failure.blocked
        case .conflict(let conflict) where (try? conflict.body.applicationProblemJson.code) == "handle_required":
            throw Failure.needsID
        case .unprocessableContent(let invalid) where (try? invalid.body.applicationProblemJson.code) == "self_connection":
            throw Failure.cannotConnectWithSelf
        default: throw Failure.rejected
        }
    }
}
