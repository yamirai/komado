// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// Managing connections (spec 6.3, 7.3) through the server, with its refusals as plain cases.
public struct ConnectionsService: Sendable {
    public enum Failure: Error, Equatable {
        case inviteNotFound
        case connectionNotFound
        case needsID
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

    /// Turns off every unused invite of the user, such as a link shared too widely (D-107).
    public func revokeInvites() async throws {
        switch try await client.v1RevokeInvites() {
        case .noContent: return
        case .conflict: throw Failure.needsID
        default: throw Failure.rejected
        }
    }

    /// Who made an invite, read without using it, so the user sees the person before connecting
    /// (D-125).
    public func inviter(of invite: InviteLink) async throws -> Components.Schemas.UserSummary {
        switch try await client.v1GetInvite(path: .init(token: invite.token)) {
        case .ok(let ok): return try ok.body.json.inviter
        case .notFound: throw Failure.inviteNotFound
        case .conflict(let conflict) where (try? conflict.body.applicationProblemJson.code.known) == .handleRequired:
            throw Failure.needsID
        default: throw Failure.rejected
        }
    }

    public func connect(with invite: InviteLink) async throws -> Connection {
        switch try await client.connectionsCreate(body: .json(.init(inviteToken: invite.token))) {
        case .created(let created): return try created.body.json
        case .notFound: throw Failure.inviteNotFound
        case .conflict(let conflict) where (try? conflict.body.applicationProblemJson.code.known) == .handleRequired:
            throw Failure.needsID
        default: throw Failure.rejected
        }
    }

    public func remove(_ connectionID: String) async throws {
        switch try await client.connectionsRemove(path: .init(id: connectionID)) {
        case .noContent: return
        case .notFound: throw Failure.connectionNotFound
        default: throw Failure.rejected
        }
    }
}
