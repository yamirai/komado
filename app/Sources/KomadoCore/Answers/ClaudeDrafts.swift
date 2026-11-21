// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Answers Claude saved as drafts for the user to confirm in the app (spec 8.6), one per question
/// and kept on this Mac only (spec 7.1). Read from the store once, then kept in memory.
public final class ClaudeDrafts: @unchecked Sendable {
    private let store: any WaitingAnswerStore
    private let lock = NSLock()
    private var cached: [AnswerDraft]?

    public init(store: any WaitingAnswerStore) {
        self.store = store
    }

    public func all() -> [AnswerDraft] {
        lock.withLock { current() }
    }

    public func draft(for questionID: String) -> AnswerDraft? {
        all().first { $0.questionID == questionID }
    }

    /// Keeps the draft in place of an earlier one for the same question.
    public func save(_ draft: AnswerDraft) throws {
        try lock.withLock { try replace(current().filter { $0.questionID != draft.questionID } + [draft]) }
    }

    public func remove(_ questionID: String) throws {
        try removeAll { $0.questionID == questionID }
    }

    /// Drops the drafts that match, for example those of questions no longer waiting as drafted.
    public func removeAll(where shouldRemove: (AnswerDraft) -> Bool = { _ in true }) throws {
        try lock.withLock {
            let drafts = current()
            let kept = drafts.filter { !shouldRemove($0) }
            if kept.count != drafts.count { try replace(kept) }
        }
    }

    private func current() -> [AnswerDraft] {
        if let cached { return cached }
        let loaded = (try? store.load()) ?? []
        cached = loaded
        return loaded
    }

    private func replace(_ drafts: [AnswerDraft]) throws {
        try store.save(drafts)
        cached = drafts
    }
}
