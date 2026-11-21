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
        case rejected(status: Int)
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
            return Invite(url: URL(string: body.url)!, expiresAt: body.expiresAt)
        case .conflict: throw Failure.needsID
        case .undocumented(let status, _): throw Failure.rejected(status: status)
        default: throw Failure.rejected(status: 0)
        }
    }

    public func connect(with invite: InviteLink) async throws -> Connection {
        try await create(.init(value1: .init(inviteToken: invite.token)))
    }

    public func request(handle: String) async throws -> Connection {
        try await create(.init(value2: .init(handle: handle)))
    }

    public func findUser(handle: String) async throws -> Components.Schemas.UserSummary {
        switch try await client.v1GetUser(path: .init(handle: handle)) {
        case .ok(let ok): return try ok.body.json
        case .notFound: throw Failure.userNotFound
        case .undocumented(let status, _): throw Failure.rejected(status: status)
        default: throw Failure.rejected(status: 0)
        }
    }

    public func accept(_ connectionID: String) async throws -> Connection {
        switch try await client.connectionsAccept(path: .init(id: connectionID)) {
        case .ok(let ok): return try ok.body.json
        case .notFound: throw Failure.connectionNotFound
        case .conflict: throw Failure.notPending
        case .undocumented(let status, _): throw Failure.rejected(status: status)
        default: throw Failure.rejected(status: 0)
        }
    }

    /// Removes a connection, withdraws or declines a request, or with `block` blocks the user.
    public func remove(_ connectionID: String, block: Bool = false) async throws {
        switch try await client.connectionsRemove(path: .init(id: connectionID), query: .init(block: block)) {
        case .noContent: return
        case .notFound: throw Failure.connectionNotFound
        case .undocumented(let status, _): throw Failure.rejected(status: status)
        default: throw Failure.rejected(status: 0)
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
        case .conflict: throw Failure.needsID
        case .unprocessableContent: throw Failure.cannotConnectWithSelf
        case .undocumented(let status, _): throw Failure.rejected(status: status)
        default: throw Failure.rejected(status: 0)
        }
    }
}
