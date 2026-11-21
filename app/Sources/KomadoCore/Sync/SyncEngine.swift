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
    private var loop: Task<Void, Never>?

    public private(set) var lastSyncedAt: Date?

    public init(
        session: KomadoSession,
        store: any LocalStore,
        isForeground: @escaping @Sendable () async -> Bool,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.session = session
        self.store = store
        self.isForeground = isForeground
        self.sleep = sleep
    }

    /// One round: every page from the stored cursor on.
    public func syncNow() async throws {
        let client = await session.client
        var cursor = await store.cursor()
        while true {
            let page = try await client.v1Sync(query: .init(cursor: cursor)).ok.body.json
            try await store.apply(page.events, cursor: page.cursor)
            cursor = page.cursor
            if !page.hasMore { break }
        }
        lastSyncedAt = Date()
    }

    /// Starts the periodic rounds; a failed round is tried again at the next interval.
    public func start() {
        guard loop == nil else { return }
        loop = Task {
            while !Task.isCancelled {
                try? await syncNow()
                let interval = await isForeground() ? Self.foregroundInterval : Self.backgroundInterval
                do { try await sleep(interval) } catch { break }
            }
        }
    }

    public func stop() {
        loop?.cancel()
        loop = nil
    }
}
