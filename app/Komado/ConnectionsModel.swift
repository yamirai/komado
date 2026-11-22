// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import KomadoAPI
import KomadoCore

/// The connections window: the user's invite, adding people by invite or ID, and the list.
@MainActor
@Observable
final class ConnectionsModel {
    private let account: AccountModel
    private(set) var connections: [Connection] = []
    private(set) var invite: ConnectionsService.Invite?
    /// The invite's QR code, drawn once when the invite is made.
    private(set) var inviteImage: CGImage?
    private(set) var favoriteIDs: Set<String> = []
    /// An invite read from a link, QR code or image, waiting for the user to confirm it.
    private(set) var pendingInvite: InviteLink?
    var message: String?
    /// What an action did, when nothing else on screen shows it.
    private(set) var notice: String?

    init(account: AccountModel) {
        self.account = account
    }

    private var favorites: Favorites? {
        account.me.map { Favorites(server: account.serverURL, userID: $0.userId) }
    }

    private var service: ConnectionsService {
        ConnectionsService(client: account.session.client)
    }

    /// Changes after each sync round, so the view rereads the store.
    var syncRevision: Int { account.syncRevision }

    func showStored() async {
        if account.me == nil { (invite, inviteImage) = (nil, nil) }
        favoriteIDs = favorites?.userIDs ?? []
        connections = await account.store.connections().sorted { $0.user.handle < $1.user.handle }
    }

    /// Syncs first, so a change made here shows at once.
    func reload() async {
        try? await account.sync?.syncNow()
        await showStored()
    }

    func createInvite() async {
        await run {
            let invite = try await self.service.createInvite()
            self.invite = invite
            self.inviteImage = QRCode.image(for: invite.url.absoluteString)
        }
    }

    func revokeInvites() async {
        await run {
            try await self.service.revokeInvites()
            (self.invite, self.inviteImage) = (nil, nil)
            self.notice = String(localized: "Your invites no longer work.")
        }
    }

    /// Holds an invite read from a QR code, a pasted link or an opened komado:// URL until the user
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
    }

    func confirmPendingInvite() async {
        guard let link = pendingInvite else { return }
        pendingInvite = nil
        await run { _ = try await self.service.connect(with: link) }
    }

    func dismissPendingInvite() {
        pendingInvite = nil
    }

    func request(handle: String) async {
        await run { _ = try await self.service.request(handle: handle) }
    }

    func accept(_ connection: Connection) async {
        await run { _ = try await self.service.accept(connection.id) }
    }

    func remove(_ connection: Connection, block: Bool = false) async {
        await run { try await self.service.remove(connection.id, block: block) }
    }

    func toggleFavorite(_ connection: Connection) {
        guard let favorites else { return }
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
