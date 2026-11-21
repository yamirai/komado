// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Answers Claude saved as drafts for the user to confirm in the app (spec 8.6), one per question
/// and kept on this Mac only (spec 7.1).
public final class ClaudeDrafts: @unchecked Sendable {
    private let store: any WaitingAnswerStore
    private let lock = NSLock()

    public init(store: any WaitingAnswerStore) {
        self.store = store
    }

    public func all() -> [AnswerDraft] {
        lock.withLock { (try? store.load()) ?? [] }
    }

    public func draft(for questionID: String) -> AnswerDraft? {
        all().first { $0.questionID == questionID }
    }

    /// Keeps the draft in place of an earlier one for the same question.
    public func save(_ draft: AnswerDraft) throws {
        try lock.withLock {
            let others = ((try? store.load()) ?? []).filter { $0.questionID != draft.questionID }
            try store.save(others + [draft])
        }
    }

    public func remove(_ questionID: String) throws {
        try lock.withLock {
            let current = (try? store.load()) ?? []
            let kept = current.filter { $0.questionID != questionID }
            if kept.count != current.count { try store.save(kept) }
        }
    }

    /// Drops every draft, for when the account they belong to is gone.
    public func removeAll() throws {
        try lock.withLock { try store.save([]) }
    }
}
