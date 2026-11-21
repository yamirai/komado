// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Answers not yet accepted by the server, kept so they are sent after a quit (spec 7.1, D-070).
public protocol WaitingAnswerStore: Sendable {
    func load() throws -> [AnswerDraft]
    func save(_ drafts: [AnswerDraft]) throws
}

/// The waiting answers in one Keychain item per server and user; the note in an answer stays
/// encrypted, and an answer is only ever sent for the user who made it.
public struct KeychainWaitingAnswerStore: WaitingAnswerStore {
    let item: KeychainItem

    public init(server: URL, userID: String, service: String = "dev.komado.app.waiting-answers") {
        item = KeychainItem(service: service, account: "\(server.absoluteString) \(userID)")
    }

    /// Claude's drafts, kept apart from the answers waiting to be sent (spec 8.6).
    public static func drafts(server: URL, userID: String) -> KeychainWaitingAnswerStore {
        KeychainWaitingAnswerStore(server: server, userID: userID, service: "dev.komado.app.claude-drafts")
    }

    public func load() throws -> [AnswerDraft] {
        try item.read().map { try JSONDecoder().decode([AnswerDraft].self, from: $0) } ?? []
    }

    public func save(_ drafts: [AnswerDraft]) throws {
        if drafts.isEmpty { try item.delete() } else { try item.write(JSONEncoder().encode(drafts)) }
    }
}

/// Waiting answers in memory; for tests and previews.
public final class MemoryWaitingAnswerStore: WaitingAnswerStore, @unchecked Sendable {
    private let lock = NSLock()
    private var drafts: [AnswerDraft]

    public init(_ drafts: [AnswerDraft] = []) {
        self.drafts = drafts
    }

    public func load() throws -> [AnswerDraft] { lock.withLock { drafts } }
    public func save(_ drafts: [AnswerDraft]) throws { lock.withLock { self.drafts = drafts } }
}
