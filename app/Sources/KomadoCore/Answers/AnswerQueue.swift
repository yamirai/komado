// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import OpenAPIRuntime

/// Answers wait out the undo window on the Mac before they go to the server (spec 7.1, 7.2).
public actor AnswerQueue {
    public static let undoWindow: Duration = .seconds(10)
    static let retryInterval: Duration = .seconds(30)

    public enum Outcome: Equatable, Sendable {
        case decided(Decision)
        /// The server refused the answer, with its problem code and message.
        case refused(code: String?, detail: String?)
    }

    let session: KomadoSession
    let store: any WaitingAnswerStore
    let sleep: @Sendable (Duration) async throws -> Void
    let onOutcome: @Sendable (AnswerDraft, Outcome) async -> Void
    /// Answers that can still be undone.
    private var undoable: [String: (draft: AnswerDraft, task: Task<Void, Never>)] = [:]
    /// Every answer the server has not taken yet, as saved in the store.
    private var unsent: [String: AnswerDraft] = [:]

    public init(
        session: KomadoSession,
        store: any WaitingAnswerStore,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        onOutcome: @escaping @Sendable (AnswerDraft, Outcome) async -> Void
    ) {
        self.session = session
        self.store = store
        self.sleep = sleep
        self.onOutcome = onOutcome
    }

    /// Sends what an earlier run left behind. Its undo window has passed, so it goes now.
    public func resume() {
        for draft in (try? store.load()) ?? [] where unsent[draft.questionID] == nil {
            unsent[draft.questionID] = draft
            Task { await send(draft) }
        }
    }

    /// Sends the answer once the undo window has passed, unless it is undone first.
    public func submit(_ draft: AnswerDraft) {
        undoable[draft.questionID]?.task.cancel()
        unsent[draft.questionID] = draft
        persist()
        let task = Task {
            do { try await sleep(Self.undoWindow) } catch { return }
            await startSending(draft)
        }
        undoable[draft.questionID] = (draft, task)
    }

    /// Takes the answer back if it has not been sent; true when it was still waiting.
    @discardableResult
    public func undo(_ questionID: String) -> Bool {
        guard let entry = undoable.removeValue(forKey: questionID) else { return false }
        entry.task.cancel()
        unsent[questionID] = nil
        persist()
        return true
    }

    public var drafts: [AnswerDraft] { Array(unsent.values) }

    /// Drops every answer not yet sent, for when the user who made them is signed out.
    public func cancelAll() {
        for entry in undoable.values { entry.task.cancel() }
        undoable = [:]
        unsent = [:]
        persist()
    }

    private func persist() {
        try? store.save(unsent.values.sorted { $0.questionID < $1.questionID })
    }

    private func startSending(_ draft: AnswerDraft) async {
        // Once sending starts the answer can no longer be undone.
        guard undoable.removeValue(forKey: draft.questionID) != nil else { return }
        await send(draft)
    }

    private func send(_ draft: AnswerDraft) async {
        while unsent[draft.questionID] == draft {
            do {
                let outcome = try await deliver(draft)
                unsent[draft.questionID] = nil
                persist()
                await onOutcome(draft, outcome)
                return
            } catch where KomadoSession.requiresSignIn(error) {
                // Kept: it is sent once the same user signs in again, or dropped at sign-out.
                return
            } catch {
                // Offline or the server is down: try again later.
                do { try await sleep(Self.retryInterval) } catch { return }
            }
        }
    }

    private func deliver(_ draft: AnswerDraft) async throws -> Outcome {
        let output = try await session.client.questionsAnswer(
            path: .init(id: draft.questionID),
            body: .json(draft.request)
        )
        switch output {
        case .ok(let ok):
            return .decided(try ok.body.json)
        case .conflict(let r):
            let problem = try? r.body.applicationProblemJson
            return .refused(code: problem?.code, detail: problem?.detail)
        case .forbidden(let r):
            let problem = try? r.body.applicationProblemJson
            return .refused(code: problem?.code, detail: problem?.detail)
        case .notFound(let r):
            let problem = try? r.body.applicationProblemJson
            return .refused(code: problem?.code, detail: problem?.detail)
        case .unprocessableContent(let r):
            let problem = try? r.body.applicationProblemJson
            return .refused(code: problem?.code, detail: problem?.detail)
        case .unauthorized:
            throw KomadoSession.Failure.signedOut
        default:
            throw Retry()
        }
    }

    struct Retry: Error {}
}
