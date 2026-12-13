// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// Fetches changes from /sync on a fixed interval (spec 3, 7.1, D-010): every 30 seconds while the
/// app is in front and every minute behind. Each round reads every page waiting.
public actor SyncEngine {
    public static let foregroundInterval: Duration = .seconds(30)
    public static let backgroundInterval: Duration = .seconds(60)

    let session: KomadoSession
    let store: any LocalStore
    let isForeground: @Sendable () async -> Bool
    let sleep: @Sendable (Duration) async throws -> Void
    /// Told after each round with its error, if any, whoever started it, so open windows reread
    /// the store after a round asked for by an action too; a signed-out error also stops the loop.
    let onRound: @Sendable ((any Error)?) async -> Void
    private var loop: Task<Void, Never>?
    /// The round under way; a second caller waits for it so two rounds never write the cursor.
    private var round: Task<Void, any Error>?

    public init(
        session: KomadoSession,
        store: any LocalStore,
        isForeground: @escaping @Sendable () async -> Bool,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        onRound: @escaping @Sendable ((any Error)?) async -> Void = { _ in }
    ) {
        self.session = session
        self.store = store
        self.isForeground = isForeground
        self.sleep = sleep
        self.onRound = onRound
    }

    /// One round: every page from the stored cursor on.
    public func syncNow() async throws {
        if let round { return try await round.value }
        let current = Task { try await readPages() }
        round = current
        defer { round = nil }
        do {
            try await current.value
        } catch {
            await onRound(error)
            throw error
        }
        await onRound(nil)
    }

    /// The server refused a cursor again right after the app started over; the next round tries again.
    public struct CursorRefused: Error {}

    private func readPages(startingOver: Bool = false) async throws {
        let client = session.client
        var cursor = await store.cursor()
        if cursor == nil {
            // /sync keeps events only for the retention period, so connections older than that come
            // from the list; the events that follow bring any change made after it (spec 6.4).
            let list = try await client.connectionsList().ok.body.json
            try Task.checkCancellation()
            await store.replaceConnections(list.connections)
        }
        while true {
            let response = try await client.v1Sync(query: .init(cursor: cursor))
            // Stopped while the page was on its way: what it holds belongs to whoever was signed in.
            try Task.checkCancellation()
            if cursor != nil, Self.refusesCursor(response) {
                guard !startingOver else { throw CursorRefused() }
                // Events after the cursor may be deleted, and with them the news of deleted
                // questions, so what is kept is dropped and read again from the start (D-133).
                try await store.forgetSynced()
                return try await readPages(startingOver: true)
            }
            let page = try response.ok.body.json
            // Events of a kind added in a later version are skipped; the cursor still passes them (D-129).
            try await store.apply(page.events.compactMap(\.value1), cursor: page.cursor)
            // A page that claims more without moving the cursor would repeat forever.
            guard page.hasMore, page.cursor != cursor else { break }
            cursor = page.cursor
        }
    }

    static func refusesCursor(_ response: Operations.V1Sync.Output) -> Bool {
        switch response {
        case .gone(let gone): (try? gone.body.applicationProblemJson.code.known) == .cursorExpired
        case .unprocessableContent(let refused): (try? refused.body.applicationProblemJson.code.known) == .invalidCursor
        default: false
        }
    }

    /// Starts the periodic rounds; a failed round is tried again at the next interval.
    public func start() {
        guard loop == nil else { return }
        loop = Task {
            while !Task.isCancelled {
                do {
                    try await syncNow()
                } catch {
                    if KomadoSession.requiresSignIn(error) { break }
                }
                let interval = await isForeground() ? Self.foregroundInterval : Self.backgroundInterval
                do { try await sleep(interval) } catch { break }
            }
        }
    }

    /// Stops the rounds, including one under way, and returns once nothing more will be written.
    public func stop() async {
        loop?.cancel()
        loop = nil
        round?.cancel()
        _ = await round?.result
    }
}
