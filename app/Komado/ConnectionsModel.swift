// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore

/// The Connections tab: the user's invite link, reading someone else's, and the list.
@MainActor
@Observable
final class ConnectionsModel {
    private let account: AccountModel
    private(set) var connections: [Connection] = []
    private(set) var invite: ConnectionsService.Invite?
    private(set) var favoriteIDs: Set<String> = []
    /// An invite read from a pasted or opened link, waiting for the user to confirm it.
    private(set) var pendingInvite: InviteLink?
    /// Who made the pending invite, looked up before the user decides (D-125).
    private(set) var pendingInviter: Inviter?

    enum Inviter: Equatable {
        case loading
        case found(Components.Schemas.UserSummary)
        /// The invite cannot be used, and why.
        case unavailable(String)
    }
    var message: String?
    /// What an action did, when nothing else on screen shows it.
    private(set) var notice: String?

    init(account: AccountModel) {
        self.account = account
    }

    private var service: ConnectionsService {
        ConnectionsService(client: account.session.client)
    }

    /// Changes after each sync round, so the view rereads the store.
    var syncRevision: Int { account.syncRevision }

    func showStored() async {
        if account.me == nil { invite = nil }
        favoriteIDs = account.favorites?.userIDs ?? []
        connections = await account.store.connections().sorted { $0.user.handle < $1.user.handle }
    }

    /// Syncs first, so a change made here shows at once.
    func reload() async {
        try? await account.sync?.syncNow()
        await showStored()
    }

    func createInvite() async {
        await run {
            self.invite = try await self.service.createInvite()
        }
    }

    func revokeInvites() async {
        await run {
            try await self.service.revokeInvites()
            self.invite = nil
            self.notice = String(localized: "Your invites no longer work.")
        }
    }

    /// Holds an invite read from a pasted link or an opened komado:// URL until the user
    /// confirms it, so a link opened by another app or page cannot connect on its own.
    func review(inviteText: String) {
        message = nil
        guard let link = InviteLink(inviteText) else {
            message = String(localized: "This is not a komado invite.")
            return
        }
        guard link.isFor(server: account.serverURL) else {
            message = String(localized: "This invite is for another komado server (\(link.server.host ?? "")).")
            return
        }
        pendingInvite = link
        pendingInviter = .loading
        Task { await lookUpInviter(of: link) }
    }

    private func lookUpInviter(of link: InviteLink) async {
        let inviter: Inviter
        do {
            inviter = .found(try await service.inviter(of: link))
        } catch ConnectionsService.Failure.inviteNotFound {
            inviter = .unavailable(String(localized: "This invite cannot be used: it was used, expired or turned off."))
        } catch let failure as ConnectionsService.Failure {
            inviter = .unavailable(Self.describe(failure))
        } catch {
            inviter = .unavailable(String(localized: "The server could not be reached. Try again."))
        }
        // Another invite may have been read, or this one dismissed, meanwhile.
        guard pendingInvite == link else { return }
        pendingInviter = inviter
    }

    func confirmPendingInvite() async {
        guard let link = pendingInvite, case .found = pendingInviter else { return }
        dismissPendingInvite()
        await run { _ = try await self.service.connect(with: link) }
    }

    func dismissPendingInvite() {
        pendingInvite = nil
        pendingInviter = nil
    }

    func remove(_ connection: Connection) async {
        await run { try await self.service.remove(connection.id) }
    }

    func toggleFavorite(_ connection: Connection) {
        guard let favorites = account.favorites else { return }
        favorites.toggle(connection.user.userId)
        favoriteIDs = favorites.userIDs
    }

    private func run(_ action: @escaping () async throws -> Void) async {
        message = nil
        notice = nil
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
        case .connectionNotFound: String(localized: "This connection no longer exists.")
        case .needsID: String(localized: "Choose your ID first.")
        case .rejected: String(localized: "Something went wrong. Try again.")
        }
    }
}
