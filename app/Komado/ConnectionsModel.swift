// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore

/// The connections window: the user's invite, adding people by invite or ID, and the list.
@MainActor
@Observable
final class ConnectionsModel {
    private let account: AccountModel
    private let favorites = Favorites()
    private(set) var connections: [Connection] = []
    private(set) var invite: ConnectionsService.Invite?
    private(set) var favoriteIDs: Set<String> = []
    /// An invite read from a link, QR code or image, waiting for the user to confirm it.
    private(set) var pendingInvite: InviteLink?
    var message: String?

    init(account: AccountModel) {
        self.account = account
        favoriteIDs = favorites.userIDs
    }

    private func service() async -> ConnectionsService {
        ConnectionsService(client: await account.session.client)
    }

    /// Reloads the list after syncing, so a change made here shows at once.
    func reload() async {
        try? await account.sync?.syncNow()
        connections = await account.store.connections().sorted { $0.user.handle < $1.user.handle }
    }

    func createInvite() async {
        await run { self.invite = try await self.service().createInvite() }
    }

    /// Holds an invite read from a QR code, a pasted link or an opened komado:// URL until the user
    /// confirms it, so a link opened by another app or page cannot connect on its own.
    func review(inviteText: String) {
        message = nil
        guard let link = InviteLink(inviteText) else {
            message = String(localized: "This is not a komado invite.")
            return
        }
        guard link.server.host == account.serverURL.host else {
            message = String(localized: "This invite is for another komado server (\(link.server.host ?? "")).")
            return
        }
        pendingInvite = link
    }

    func confirmPendingInvite() async {
        guard let link = pendingInvite else { return }
        pendingInvite = nil
        await run { _ = try await self.service().connect(with: link) }
    }

    func dismissPendingInvite() {
        pendingInvite = nil
    }

    func request(handle: String) async {
        await run { _ = try await self.service().request(handle: handle) }
    }

    func accept(_ connection: Connection) async {
        await run { _ = try await self.service().accept(connection.id) }
    }

    func remove(_ connection: Connection, block: Bool = false) async {
        await run { try await self.service().remove(connection.id, block: block) }
    }

    func toggleFavorite(_ connection: Connection) {
        let userID = connection.user.userId
        favorites.set(userID, favorite: !favoriteIDs.contains(userID))
        favoriteIDs = favorites.userIDs
    }

    private func run(_ action: @escaping () async throws -> Void) async {
        message = nil
        do {
            try await action()
            await reload()
        } catch let failure as ConnectionsService.Failure {
            message = Self.describe(failure)
        } catch {
            message = String(localized: "The server could not be reached. Try again.")
        }
    }

    private static func describe(_ failure: ConnectionsService.Failure) -> String {
        switch failure {
        case .inviteNotFound: String(localized: "The invite is invalid, expired or already used.")
        case .userNotFound: String(localized: "No user with this ID can be found.")
        case .connectionNotFound: String(localized: "This connection no longer exists.")
        case .blocked: String(localized: "You cannot connect with this user.")
        case .needsID: String(localized: "Choose your ID first.")
        case .notPending: String(localized: "This request is no longer waiting for an answer.")
        case .cannotConnectWithSelf: String(localized: "This is your own invite.")
        case .rejected: String(localized: "Something went wrong. Try again.")
        }
    }
}
